# Hermes Agent IaC

This directory contains the Infrastructure-as-Code and runbooks for Hermes Agent.

## Current deployment

The NAS is the **single active Hermes host**. Hermes runs as a native source install under the host user's home, managed by a systemd user service:

```text
~/.hermes/
├── hermes-agent/          # git checkout tracked by `hermes update`
├── state.db               # session database (+ state.db-wal, state.db-shm)
├── config.yaml            # profile configuration
├── .env                   # secrets / API keys
├── backups/               # pre-update backups
├── state-snapshots/       # quick snapshots for rollback
└── logs/                  # gateway and action logs
```

Service:

```text
hermes-gateway.service
```

Managed with:

```bash
systemctl --user {start,stop,restart,status} hermes-gateway.service
journalctl --user -u hermes-gateway.service -f
```

This preserves the non-Docker benefits: host filesystem access, host CLIs, systemd supervision, and `hermes update`.

## Future migration

The NAS is a temporary host. The final target is an **Orange Zero 3** (aarch64 ARM SBC). Hermes supports aarch64 Linux — the installer, uv, and managed Python all have ARM64 builds.

See [`docs/host-to-host-migration.md`](docs/host-to-host-migration.md) for the full host-to-host migration runbook. The same scripts work for any source → target pair.

High-level sequence:

1. Install Hermes on the target.
2. Pre-sync with `scripts/prepare-migration.sh --mode pre`.
3. Stop the source gateway and take the final backup with `scripts/prepare-migration.sh --mode final` (or use `scripts/sync-to-target.sh` with `TARGET_HOST`/`TARGET_USER` for a fast LAN rsync).
4. Import and start on the target with `scripts/install-on-target.sh <backup.zip>`.
5. Disable the source service.

After cutover, exactly one gateway polls the Telegram token.

## Files

| File | Purpose |
|------|---------|
| `scripts/prepare-migration.sh` | Create a pre-sync or final `hermes backup` on the source host. |
| `scripts/sync-to-target.sh` | Fast final cutover: stop the source gateway and rsync `~/.hermes` to the target. |
| `scripts/install-on-target.sh` | Install Hermes on the target, import the backup, configure full backups, install/start the service. |
| `update-hermes.sh` | Safe two-stage update wrapper. Use this instead of `hermes update` when updating remotely. |
| `restart-hermes.sh` | Restart the gateway safely from an independent shell. |
| `config.yaml.example` | Example configuration, including `updates.pre_update_backup: full`. |
| `skill/hermes-maintenance/SKILL.md` | Maintenance skill covering updates, recovery, migration, and pitfalls. |
| `docs/remote-update.md` | Why in-gateway updates are dangerous and how the wrapper solves it. |
| `docs/host-to-host-migration.md` | Step-by-step host-to-host migration runbook (any source → any target). |

## Updating Hermes

Always use the wrapper from an independent SSH session:

```bash
/path/to/docker-compose-nas/hermes/update-hermes.sh
```

See `docs/remote-update.md` for the full explanation.

## Monitoring

```bash
hermes gateway status
hermes doctor
hermes sessions list
journalctl --user -u hermes-gateway.service -f
```

## Recovery

If `state.db` is corrupted or replaced underneath a live process:

1. Stop the gateway.
2. Restore the newest backup.
3. Run `hermes sessions recover --source ~/.hermes/state.db --output recovered-state.db`.
4. Promote the recovered file and restart.

Full steps are in `skill/hermes-maintenance/SKILL.md`.
