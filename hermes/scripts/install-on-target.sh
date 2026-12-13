#!/usr/bin/env bash
# Run on the TARGET host as the user that will own ~/.hermes.
#
# Usage:
#   ./install-on-target.sh /path/to/hermes-final-YYYYMMDD-HHMMSS.zip
#
# Optional env:
#   HERMES_INSTALL_COMMIT   Pin the source install to a commit/tag
#   HERMES_SKILL_DIR        Directory containing the hermes-maintenance skill
#   NO_START=1              Import/config only; do not start the gateway
#
# The script installs Hermes if needed, imports the source backup, enables
# full pre-update backups, installs the systemd user service, and starts it.

set -euo pipefail

BACKUP="${1:-}"
if [[ -z "$BACKUP" || ! -f "$BACKUP" ]]; then
    echo "Usage: $0 /path/to/hermes-backup.zip" >&2
    exit 2
fi

export PATH="$HOME/.local/bin:$HOME/.hermes/bin:$PATH"

if ! command -v hermes >/dev/null 2>&1; then
    echo "Hermes not found; installing..."
    if [[ -n "${HERMES_INSTALL_COMMIT:-}" ]]; then
        curl -fsSL https://hermes-agent.nousresearch.com/install.sh \
            | bash -s -- --commit "$HERMES_INSTALL_COMMIT"
    else
        curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
    fi
    export PATH="$HOME/.local/bin:$HOME/.hermes/bin:$PATH"
fi

echo "Hermes version before import: $(hermes --version 2>/dev/null || true)"
echo "Importing $BACKUP"
hermes import -f "$BACKUP"

echo "Enabling full pre-update backups"
hermes config set updates.pre_update_backup full

if [[ -n "${HERMES_SKILL_DIR:-}" ]]; then
    current_dirs="$(hermes config get skills.external_dirs 2>/dev/null || true)"
    if [[ -z "$current_dirs" || "$current_dirs" == "[]" ]]; then
        echo "Registering external skill directory: $HERMES_SKILL_DIR"
        hermes config set skills.external_dirs "[\"$HERMES_SKILL_DIR\"]" || true
    else
        echo "WARNING: skills.external_dirs is already set: $current_dirs"
        echo "         Add $HERMES_SKILL_DIR manually to ~/.hermes/config.yaml."
    fi
fi

if [[ "${NO_START:-0}" != "1" ]]; then
    echo "Installing/refreshing the systemd user service"
    HERMES_NONINTERACTIVE=1 hermes gateway install || true
    systemctl --user daemon-reload
    systemctl --user enable --now hermes-gateway.service

    if ! loginctl show-user "$USER" -p Linger 2>/dev/null | grep -q 'Linger=yes'; then
        echo "Enabling systemd user linger so the gateway starts at boot"
        loginctl enable-linger "$USER" 2>/dev/null || \
            echo "WARNING: could not enable linger. Run: sudo loginctl enable-linger $USER"
    fi
fi

echo
echo "Done. Verify with:"
echo "  hermes --version"
echo "  hermes gateway status"
echo "  hermes doctor"
echo "  hermes sessions list"
