#!/usr/bin/env bash
# Run on the SOURCE host as the user that owns the Hermes home.
#
# Usage:
#   ./prepare-migration.sh --mode pre      # backup while the gateway is still running
#   ./prepare-migration.sh --mode final    # stop the gateway first, then take the final backup
#
# Optional env:
#   HERMES_HOME   Hermes home on this host (default: ~/.hermes)
#   OUT_DIR       Where to write the backup zip (default: ~/hermes-migration)
#
# The backup is a standard `hermes backup` zip. It contains config, .env,
# auth.json, state.db, sessions, skills, cron jobs, and other user data.
# It excludes the hermes-agent source checkout and regenerable caches.

set -euo pipefail

export HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
OUT_DIR="${OUT_DIR:-$HOME/hermes-migration}"

MODE="pre"
while [ $# -gt 0 ]; do
    case "$1" in
        --mode)
            [ $# -ge 2 ] || { echo "$0: --mode needs a value (pre|final)" >&2; exit 2; }
            MODE="$2"; shift 2 ;;
        pre|final)  # bare shorthand: ./prepare-migration.sh pre
            MODE="$1"; shift ;;
        *)
            echo "Usage: $0 [--mode pre|final]" >&2
            exit 2
            ;;
    esac
done

case "$MODE" in
    pre|final) ;;
    *)
        echo "Usage: $0 [--mode pre|final]  (got: $MODE)" >&2
        exit 2
        ;;
esac

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$OUT_DIR/hermes-$MODE-$STAMP.zip"

mkdir -p "$OUT_DIR"

if [[ "$MODE" == "final" ]]; then
    echo "Stopping hermes-gateway.service..."
    systemctl --user stop hermes-gateway.service || true
    # Give the gateway a moment to release state.db and checkpoint WAL.
    sleep 2
fi

echo "Creating Hermes backup at $BACKUP (from $HERMES_HOME)"
hermes backup -o "$BACKUP"

# Checksum for the transfer.
sha256sum "$BACKUP" > "$BACKUP.sha256"

echo
echo "Backup ready:"
echo "  $BACKUP"
echo "  $BACKUP.sha256"
echo
echo "Copy both files to the target host, for example:"
echo "  scp \"$BACKUP\" \"$BACKUP.sha256\" <target-user>@<target-host>:~/hermes-migration/"
echo
if [[ "$MODE" == "pre" ]]; then
    echo "The gateway is still running. Use --mode final during the cutover window."
else
    echo "The gateway is stopped. Do not start it again on the source host unless you are rolling back."
fi
