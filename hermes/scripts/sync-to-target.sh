#!/usr/bin/env bash
# Run on the SOURCE host for a fast final cutover.
#
# Required env:
#   TARGET_HOST      Target hostname or IP (e.g. "<target-ip>").
#                    May include a "user@" prefix; otherwise TARGET_USER is used.
#   TARGET_USER      SSH user on the target (default: current user).
#
# Optional env:
#   TARGET_SSH_PORT  SSH port on the target (default: 22)
#   TARGET_HERMES_DIR  Remote Hermes home (default: ~/.hermes)
#   HERMES_HOME      Source Hermes home (default: ~/.hermes)
#   SKIP_STOP=1      Do not stop the local gateway (only use if already stopped)
#
# This stops the source gateway, then rsyncs the Hermes home to the target.
# It excludes the source checkout and regenerable/runtime files so the target
# keeps its own installed `hermes-agent` checkout.

set -euo pipefail

TARGET_HOST="${TARGET_HOST:-}"
TARGET_USER="${TARGET_USER:-$USER}"
TARGET_PORT="${TARGET_SSH_PORT:-22}"
REMOTE_DIR="${TARGET_HERMES_DIR:-~/.hermes}"
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"

if [[ -z "$TARGET_HOST" ]]; then
    echo "Usage: TARGET_HOST=<host> [TARGET_USER=<user>] [TARGET_SSH_PORT=<port>] $0" >&2
    exit 2
fi

# A "user@" prefix on TARGET_HOST wins over TARGET_USER.
case "$TARGET_HOST" in
    *@*) DEST="$TARGET_HOST" ;;
    *)   DEST="$TARGET_USER@$TARGET_HOST" ;;
esac
SSH_CMD="ssh -p $TARGET_PORT"

if [[ "${SKIP_STOP:-0}" != "1" ]]; then
    echo "Stopping hermes-gateway.service..."
    systemctl --user stop hermes-gateway.service || true
    sleep 2
fi

echo "Syncing $HERMES_HOME to $DEST:$REMOTE_DIR"
rsync -av --delete \
    --exclude 'hermes-agent/' \
    --exclude '.venv/' \
    --exclude 'venv/' \
    --exclude 'cache/' \
    --exclude 'models/' \
    --exclude 'runtimes/' \
    --exclude 'node/' \
    --exclude 'tools/' \
    --exclude 'browser-profiles/' \
    --exclude 'browser_profiles/' \
    --exclude 'browser-profile/' \
    --exclude 'checkpoints/' \
    --exclude '*.sock' \
    --exclude '*.pid' \
    --exclude 'gateway_state.json' \
    --exclude 'logs/' \
    -e "$SSH_CMD" \
    "$HERMES_HOME/" "$DEST:$REMOTE_DIR/"

echo
echo "Final sync complete."
echo "On the target host:"
echo "  systemctl --user start hermes-gateway.service"
echo "  hermes gateway status"
echo "  hermes doctor"
