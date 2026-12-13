#!/usr/bin/env bash
# Restart the Hermes gateway safely from an independent SSH shell.
# Do not run this as a child of the gateway process (e.g. from the Telegram bot
# shell) because the restart would kill the process that invoked it.

set -euo pipefail

HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"

is_inside_gateway_tree() {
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

if is_inside_gateway_tree; then
    echo "ERROR: this shell is inside the gateway process tree." >&2
    echo "Run from an independent SSH session, or use /restart from Telegram after the gateway is healthy." >&2
    exit 1
fi

echo "Restarting hermes-gateway.service..."
systemctl --user restart hermes-gateway.service
echo "Done. Check status with: systemctl --user status hermes-gateway.service"
