---
name: hermes-maintenance
description: Maintain and update Hermes Agent safely, especially when operating through Telegram or other gateway-hosted interfaces.
version: 1.0.0
author: mperaltad
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [hermes, maintenance, update, gateway, backup]
    related_skills: []
---

# Hermes maintenance

This skill covers safe updates, restarts, backups, recovery, and migration for the Hermes source install. The NAS is the target single active host.

## Layout on the host

- Source checkout: `~/.hermes/hermes-agent`
- Runtime state: `~/.hermes/state.db` (+ `-wal`, `-shm`)
- Backups: `~/.hermes/backups/` and `~/.hermes/state-snapshots/`
- Logs: `~/.hermes/logs/`
- IaC wrapper scripts: `/path/to/this/repo/hermes/`

## Golden rule

**Never run `hermes update`, `hermes sessions recover`, or `hermes doctor --fix` from a Telegram/bot turn, because the bot session runs inside the gateway process tree.** Doing so can kill the updater mid-run and corrupt `state.db`.

Remote updates must be two-stage:
1. Update code and dependencies **without** restarting the gateway.
2. Restart the gateway in a separate step, after the updater has exited.

## Updating Hermes

Use the IaC wrapper script from an **independent SSH shell**:

```bash
/path/to/this/repo/hermes/update-hermes.sh
```

This will:
- Ensure `updates.pre_update_backup: full` is set.
- Run `hermes update --no-gateway-restart --yes`.
- Schedule a 30-second deferred `systemctl --user restart hermes-gateway.service` via `systemd-run`.

To restart immediately instead (only from an independent shell):

```bash
/path/to/this/repo/hermes/update-hermes.sh --now
```

To pass extra flags to `hermes update`:

```bash
/path/to/this/repo/hermes/update-hermes.sh --backup --channel stable
```

## Restarting the gateway

From an independent SSH shell:

```bash
/path/to/this/repo/hermes/restart-hermes.sh
```

Or directly:

```bash
systemctl --user restart hermes-gateway.service
```

From Telegram, use `/restart` only when the gateway is already responsive and you are not in the middle of an update.

## Full backups

The wrapper script enables full pre-update backups automatically. To set it manually:

```bash
hermes config set updates.pre_update_backup full
```

Valid values: `quick` (default, lightweight state snapshot), `full` (zip of `HERMES_HOME`), `off`.

## Recovering from a corrupt state.db

If you see `StateDbReplacedError` or "state database file was replaced underneath this process":

1. Stop the gateway:
   ```bash
   systemctl --user stop hermes-gateway.service
   ```

2. Identify the newest backup:
   ```bash
   ls -lt ~/.hermes/backups/ | head
   ```

3. Restore the intended `state.db` from that backup, then recover to a separate file:
   ```bash
   BACKUP_DIR=~/.hermes/backups/state-YYYYMMDD_HHMMSS_...
   cp -a "$BACKUP_DIR"/state.db* ~/.hermes/
   HERMES_HOME="$HOME/.hermes" hermes sessions recover \
     --source "$HOME/.hermes/state.db" --inspect-only
   # if recoverable:
   HERMES_HOME="$HOME/.hermes" hermes sessions recover \
     --source "$HOME/.hermes/state.db" --output "$HOME/.hermes/state-recovered.db"
   ```

4. Promote the recovered DB and restart:
   ```bash
   mv "$HOME/.hermes/state-recovered.db" "$HOME/.hermes/state.db"
   rm -f "$HOME/.hermes/state.db-wal" "$HOME/.hermes/state.db-shm"
   systemctl --user start hermes-gateway.service
   ```

5. Validate:
   ```bash
   hermes --version
   hermes doctor
   hermes gateway status
   hermes sessions list
   ```

## Diverted messages

When the gateway detects a replaced/corrupt `state.db`, unwritten messages are diverted to:

- `~/.hermes/sessions/<session_id>.jsonl`
- `~/.hermes/pending_messages/pending-*.json`

Most are replayed automatically after the gateway restarts on a clean `state.db`. If a session is stuck as `unknown`, discard it:

```bash
hermes sessions discard <session_id> --yes
```

## Migrating between hosts

Keep exactly one gateway polling the Telegram token.

Runbook: `hermes/docs/host-to-host-migration.md`.

Key points:
- Pre-sync with `hermes/scripts/prepare-migration.sh --mode pre`.
- During cutover, stop the source gateway and run `prepare-migration.sh --mode final`.
- On the target, run `hermes/scripts/install-on-target.sh <final-backup.zip>`.
- For fast LAN migrations, use `hermes/scripts/sync-to-target.sh` with `TARGET_HOST`, `TARGET_USER` and `TARGET_SSH_PORT`.
- Transfer git repos, SSH keys, and `~/.gitconfig` alongside `~/.hermes/` — the backup does not include them.
- Verify Telegram and `hermes doctor`, then disable the source service.
- Telegram queues messages during the cutover window; the bot resumes with the same token and sessions.
- Never run both gateways at once: the same bot token cannot have two `getUpdates` consumers.
- ARM/aarch64 targets (Orange Zero 3, Raspberry Pi) are supported by the Hermes installer.

## Rollback

If the new version is broken, do **not** run an older release on the upgraded `state.db`. Instead:

1. Stop the gateway.
2. Check out the older release in `~/.hermes/hermes-agent`.
3. Restore the newest pre-update snapshot:
   ```bash
   hermes snapshot restore <id>
   ```
   or import a full backup:
   ```bash
   hermes import <backup.zip>
   ```
4. Restart the gateway.

## Pitfalls

- `hermes update --plan` is read-only, but the bot should still not run it from inside the gateway; use the wrapper.
- Do not run `rm -rf` on `.venv`, `state.db`, or `backups` without a confirmed backup.
- Do not run `hermes doctor --fix` while the gateway is running.
- Do not run gateways on both Proxmox and the NAS at the same time. The Telegram token allows one active poller, and `state.db` is single-writer.

## Verification after any maintenance

```bash
hermes --version
hermes gateway status
hermes doctor
hermes sessions list
```
