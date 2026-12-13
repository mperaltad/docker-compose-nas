# Remote Hermes updates on the Proxmox NAS host

## Why a normal `/update` from Telegram is dangerous

The Telegram bot is served by the Hermes gateway. When the bot runs a shell command like `hermes update`, that command executes as a child of the gateway process. `hermes update` normally:

1. Pauses every gateway before changing the checkout.
2. Pulls new code and rebuilds dependencies.
3. Restarts the gateways on the new code.
4. Runs post-update maintenance, including a `state.db` integrity check that can auto-restore from a snapshot.

When the updater is a child of the gateway, step 1 tries to stop the very process that is running the updater, and step 4 can copy a snapshot over the live `state.db` while the gateway still has it open. Both cause `StateDbReplacedError` or outright corruption.

## The safe pattern: two-stage update

Hermes already supports this via `--no-gateway-restart`:

- **Stage 1**: `hermes update --no-gateway-restart` updates code and dependencies but leaves the gateway running on the old code. It does not touch `state.db`.
- **Stage 2**: After stage 1 has exited, restart the gateway separately (`systemctl --user restart hermes-gateway.service` or `hermes gateway restart`).

The wrapper script `hermes/update-hermes.sh` implements exactly this and schedules the restart with `systemd-run`, so the restart happens outside the gateway cgroup.

## How to run an update remotely

The recommended way from an independent SSH shell:

```bash
/path/to/docker-compose-nas/hermes/update-hermes.sh
```

This also enables `updates.pre_update_backup: full` so a full `HERMES_HOME` zip is created before any code change.

## What the bot should do

The Telegram bot (or any other gateway-hosted interface) should **never** invoke `hermes update` directly. Instead, it should:

1. Refuse in-chat `update` requests with a message like:
   > Updates must be run from an independent SSH shell to avoid corrupting the session database. Use `/path/to/docker-compose-nas/hermes/update-hermes.sh`.
2. Offer a `/restart` command that only works when the gateway is healthy and no update is in progress.

The upstream Hermes patch (NousResearch/hermes-agent#147163) adds a fail-safe: if `hermes update` is ever launched from inside a gateway tree, it automatically switches to `--no-gateway-restart` and defers the restart. This makes the updater safe by default, but the wrapper script remains the recommended operational path.

## Emergency recovery

If an update did corrupt `state.db`, see the `hermes-maintenance` skill or `hermes/skill/hermes-maintenance/SKILL.md` for the recovery checklist.
