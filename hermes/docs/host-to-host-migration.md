# Hermes host-to-host migration

Generic runbook for moving Hermes from any source host to any target host — same LAN or over Tailscale, x86_64 or aarch64.

## What carries over

`hermes backup` includes:
- `config.yaml`, `.env`, `auth.json`
- `state.db` and session history
- skills, plugins, cron jobs
- memories and persona files
- Telegram bot token and platform settings

It excludes the `hermes-agent` source checkout and regenerable caches/tools.

## The single-poller constraint

A Telegram bot token allows exactly one active `getUpdates` consumer. Never run gateways on both hosts simultaneously. The migration is always:

1. Source gateway running → pre-sync
2. Source gateway stopped → final sync
3. Target gateway started
4. Source gateway disabled

## Prerequisites on the target

- Linux (x86_64 or aarch64), git, curl, and a supported Python toolchain
- SSH access from the source host (or relay via a third machine)
- Enough disk for `~/.hermes` (typically 1–5GB excluding the source checkout)
- Network access to Telegram (`api.telegram.org`)

### ARM / aarch64 targets (Orange Zero 3, Raspberry Pi 5, etc.)

Hermes supports aarch64 Linux:
- The installer detects `arm64|aarch64` and downloads aarch64 builds of `uv`
- Managed Python via `uv python install` works on aarch64
- The Hermes Desktop app has a `linux-arm64-unpacked` build target

No special steps are needed — the standard installer works on ARM.

## Phase 1 — Prepare the target

On the target host:

```bash
export HERMES_INSTALL_COMMIT=v0.22.5   # optional; omit for latest stable
curl -fsSL https://hermes-agent.nousresearch.com/install.sh \
  | bash -s -- --commit "$HERMES_INSTALL_COMMIT"

hermes --version
```

Do **not** start the gateway yet.

Copy the maintenance skill to a stable location and note the path:

```bash
export HERMES_SKILL_DIR="/path/to/hermes/skill"
```

## Phase 2 — Pre-sync

On the source host, while the gateway is still active:

```bash
cd /path/to/docker-compose-nas/hermes/scripts
./prepare-migration.sh --mode pre
```

Copy the resulting zip to the target:

```bash
scp ~/hermes-migration/hermes-pre-*.zip* <target-user>@<target-host>:~/hermes-migration/
```

On the target:

```bash
hermes import -f ~/hermes-migration/hermes-pre-*.zip
```

This gives a warm copy without interrupting the live bot.

## Phase 3 — Cutover

### Option A: Full backup + import (safer, slower)

1. On the source, stop the gateway and take the final backup:

   ```bash
   ./prepare-migration.sh --mode final
   ```

2. Copy the final zip to the target:

   ```bash
   scp ~/hermes-migration/hermes-final-*.zip* <target-user>@<target-host>:~/hermes-migration/
   ```

3. On the target, import and start:

   ```bash
   cd /path/to/docker-compose-nas/hermes/scripts
   HERMES_SKILL_DIR="$HERMES_SKILL_DIR" \
     ./install-on-target.sh ~/hermes-migration/hermes-final-*.zip
   ```

### Option B: Fast rsync (quicker, for LAN migrations)

If both hosts can SSH to each other (or via a relay):

```bash
cd /path/to/docker-compose-nas/hermes/scripts
TARGET_USER="<target-user>" \
TARGET_HOST="<target-host>" \
TARGET_SSH_PORT=<port> \
  ./sync-to-target.sh
```

`TARGET_HOST` may carry a `user@` prefix instead of setting `TARGET_USER`.

This stops the source gateway, rsyncs `~/.hermes` (excluding source code and caches), and leaves the target ready to start.

On the target:

```bash
systemctl --user start hermes-gateway.service
```

### What to transfer alongside `~/.hermes`

The Hermes backup does **not** include things that live outside `~/.hermes/`. Check for and transfer as needed:

| Item | Typical location | How to transfer |
|------|-----------------|----------------|
| Git repos the agent works on | `~/project-name/` | `rsync` or `git clone` on target |
| GitHub SSH keys | `~/.ssh/<key-name>` | `scp` + set permissions to 600 |
| SSH config for GitHub | `~/.ssh/config` | merge, don't overwrite |
| Git identity | `~/.gitconfig` | copy or recreate |
| Handoffs/notes | `~/handoffs/`, `~/references/` | `rsync` |
| Environment profiles | `~/.bashrc`, `~/.profile` | review and merge |

### Fixing absolute paths

If the username differs between hosts, session `cwd` fields may reference the old home. Fix with:

```python
import sqlite3
conn = sqlite3.connect("~/.hermes/state.db")
conn.execute("""
    UPDATE sessions
    SET cwd = REPLACE(cwd, "/home/<old-user>", "/home/<new-user>")
    WHERE cwd LIKE "/home/<old-user>%"
""")
conn.commit()
```

## Phase 4 — Verify

From Telegram:
- Send a normal message; the bot should answer from the target host.
- Check the same session/history continues.
- Run `/resume <session-id>` on a known session.

On the target:

```bash
hermes --version
hermes gateway status
hermes doctor
hermes sessions list
```

## Phase 5 — Decommission the source

Only after the target is verified:

```bash
systemctl --user disable --now hermes-gateway.service
```

Optionally remove or rename the Telegram token in `~/.hermes/.env` on the source to prevent accidental double-polling.

## Rollback

If the target cutover fails:

1. On the target: `systemctl --user stop hermes-gateway.service`
2. On the source: `systemctl --user unmask hermes-gateway.service` (if masked) or `systemctl --user start hermes-gateway.service`
3. Restore the last known-good backup if needed.

## Forensic snapshot

Before wiping or repurposing the source host, take a compressed archive:

```bash
tar czf /tmp/hermes-source-forensics.tar.gz \
  --exclude=".hermes/hermes-agent" \
  --exclude=".hermes/tools" \
  --exclude=".hermes/cache" \
  .hermes/ .gitconfig .ssh/ .bash_history .profile

# Copy it to safe storage on the target or elsewhere
scp /tmp/hermes-source-forensics.tar.gz <target>:forensics/
```

Store it on a volume that survives OS reinstalls (e.g. `/mnt/nas/forensics/`).

## Worked example: Proxmox → NAS (Dec 2026)

| Parameter | Source | Target |
|-----------|--------|--------|
| Host | proxmoxian (<source-ip>) | nas (<target-ip>:<ssh-port>) |
| User | <source-user> | <target-user> |
| Platform | x86_64 | x86_64 |
| Method | pre-sync + full backup + merge | — |
| Sessions | 13 recovered + 37 from Oct backup = 44 | 4,868 messages |
| Result | Disabled | Active, Telegram connected |
