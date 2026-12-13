#!/usr/bin/env bash
# Safe remote-friendly Hermes updater for the Proxmox NAS host.
#
# Problem: the Telegram bot (and any other gateway child) runs inside the gateway
# process tree. A plain `hermes update` tries to pause/restart the gateway and can
# run in-place state.db repair while the gateway still holds the file. That kills
# the updater mid-run and can corrupt the session database.
#
# Solution: two-stage update.
#   1. `hermes update --no-gateway-restart` updates code and dependencies but
#      leaves the gateway running on the old code.
#   2. A separate, short-delayed restart (systemd-run timer) restarts the gateway
#      once stage 1 has exited and the updater is no longer in the gateway cgroup.
#
# Usage:
#   ./hermes/update-hermes.sh [--now] [extra hermes update args]
#
#   --now    restart the gateway immediately after the update instead of using a
#            30-second deferred timer. Only safe when you run this from an SSH
#            shell that is NOT a child of the gateway process tree.

set -euo pipefail

HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
LOG_DIR="$HERMES_HOME/logs"
LOG_FILE="$LOG_DIR/remote-update.log"
RESTART_DELAY_SEC="${RESTART_DELAY_SEC:-30}"

mkdir -p "$LOG_DIR"

log() {
    printf '[%s] %s\n' "$(date -Iseconds)" "$*" | tee -a "$LOG_FILE"
}

is_inside_gateway_tree() {
    # Walk the parent chain looking for a Hermes gateway process.
    local pid="$$"
    while [[ "$pid" -gt 1 ]]; do
        local cmdline
        cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
        if [[ "$cmdline" == *"hermes"*gateway* ]]; then
            return 0
        fi
        pid="$(cut -f4 -d' ' "/proc/$pid/stat" 2>/dev/null || echo 1)"
    done
    return 1
}

main() {
    local now=false
    local extra_args=()

    for arg in "$@"; do
        case "$arg" in
            --now) now=true ;;
            *) extra_args+=("$arg") ;;
        esac
    done

    log "Starting safe Hermes update (HERMES_HOME=$HERMES_HOME)"

    if is_inside_gateway_tree; then
        log "ERROR: this updater is running inside the gateway process tree."
        log "Run it from an independent SSH shell, or use the deferred restart path."
        log "Aborting to avoid corrupting state.db."
        exit 1
    fi

    # Ensure full backups are enabled once. This is idempotent.
    if [[ "$(hermes config get updates.pre_update_backup 2>/dev/null || echo quick)" != "full" ]]; then
        log "Enabling updates.pre_update_backup=full for this host"
        hermes config set updates.pre_update_backup full || true
    fi

    # Stage 1: update code and dependencies, but do NOT pause/restart the gateway.
    log "Stage 1: hermes update --no-gateway-restart ${extra_args[*]}"
    if ! hermes update --no-gateway-restart --yes "${extra_args[@]}" >>"$LOG_FILE" 2>&1; then
        log "ERROR: hermes update failed. See $LOG_FILE"
        log "Do not restart the gateway until the error is resolved."
        exit 2
    fi

    log "Stage 1 complete. New code is in place; gateway is still running old code."

    # Stage 2: restart the gateway safely, once the updater has exited the cgroup.
    if [[ "$now" == true ]]; then
        log "Stage 2 (immediate): restarting gateway"
        systemctl --user restart hermes-gateway.service
    else
        log "Stage 2 (deferred ${RESTART_DELAY_SEC}s): scheduling gateway restart"
        # systemd-run queues the restart in its own scope, outside the gateway cgroup.
        systemd-run \
            --user \
            --on-active="${RESTART_DELAY_SEC}s" \
            --unit="hermes-post-update-restart" \
            --description="Hermes gateway restart after remote update" \
            --service-type=oneshot \
            --collect \
            systemctl --user restart hermes-gateway.service
    fi

    log "Done. Gateway will be on the new code shortly."
    log "Monitor with: journalctl --user -u hermes-gateway.service -f"
}

main "$@"
