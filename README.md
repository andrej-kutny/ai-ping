# claude-ping / codex-ping

Keeps **Claude** and **ChatGPT Codex** subscription usage windows warm by firing
one cheap request on a schedule. Both providers meter usage in a rolling
**5-hour window**; sending a tiny "ping" at a chosen time starts that window so
your real work later in the day lands inside a fresh allowance. Cron entries are
spaced **5h02m** apart so consecutive windows line up.

Each account is an isolated *session* (its own OAuth credentials) running in a
throwaway Docker container.

```
.sessions/            # per-account credential dirs: claude-1, codex-1, ...  (gitignored)
logs/                 # <timestamp>-<tool>-<id>.log + latest-<tool>-<id>.log  (gitignored)
ping-common.sh        # shared ping logic
claude-ping.sh        # ./claude-ping.sh <id> [msg]   (cron entry point)
codex-ping.sh         # ./codex-ping.sh  <id> [msg]   (cron entry point)
setup.sh              # interactive wizard: tool -> session -> login -> schedule
run.sh                # debug: ./run.sh <tool> <id>  opens a shell in the container
build.sh              # builds both images
Dockerfile.claude     # Claude Code image
Dockerfile.codex      # Codex CLI image
```

## Requirements

- Docker (the current user must be able to run `docker`)
- `crontab` (for scheduling)

## 1. Build the images

```bash
./build.sh
```

Builds `claude-ping:latest` (Claude Code) and `codex-ping:latest` (Codex CLI),
both installed as standalone binaries on `debian-trixie-slim` — no Node.js.

## 2. Set up a session (recommended)

```bash
./setup.sh
```

The wizard walks you through:

1. **Tool** — `claude` or `codex`.
2. **Session** — pick an existing one or create a new id (`1`, `work`, …). The
   credential dir is created at `.sessions/<tool>-<id>`.
3. **Login** — headless, see below.
4. **Schedule** — 1–3 pings/day (or skip). You enter the first time; the rest are
   `+5h02m` each. The wizard prints the times and installs a managed crontab
   block.

### Login flows

Both run in the container with the session dir mounted, so credentials persist to
disk under `.sessions/<tool>-<id>` and survive container restarts.

- **Claude** (auth code): the wizard launches `claude`. Inside it, run `/login`,
  open the printed URL, paste the auth code back, then `/exit`.
- **Codex** (device code): the wizard runs `codex login --device-auth`. Open the
  printed URL on any device and approve the code; it exits automatically once
  authorized.
  > Some ChatGPT **workspaces block device-code auth** — if login fails asking you
  > to contact an admin, a workspace admin has to enable it.

You can re-run `./setup.sh` any time to re-authenticate an existing session.

## 3. Pinging manually

The cron entry points also work by hand:

```bash
./claude-ping.sh 1               # ping claude-1 with the default prompt
./codex-ping.sh  1               # ping codex-1
./claude-ping.sh 1 "reply: ok"   # custom prompt
```

Each run writes `logs/<timestamp>-<tool>-<id>.log`, prints it, and updates the
`logs/latest-<tool>-<id>.log` symlink to point at that run — so
`cat logs/latest-codex-1.log` always shows the most recent result.

**Codex model / effort** default to `gpt-5.6-luna` at `low` reasoning effort.
Override per run with env vars:

```bash
CODEX_PING_MODEL=gpt-5.6-luna CODEX_PING_EFFORT=minimal ./codex-ping.sh 1
```

## Scheduling

The wizard manages one marked block per session in your crontab, e.g.:

```
# >>> ping codex-1 >>>
28 6  * * * /home/andy/claude-ping/codex-ping.sh 1
30 11 * * * /home/andy/claude-ping/codex-ping.sh 1
# <<< ping codex-1 <<<
```

Re-running the wizard **replaces** that block (never duplicates it). To remove a
schedule, run `./setup.sh`, choose the session, and set pings/day to `0` — it
offers to delete the block. Or edit `crontab -e` and delete the marked block by
hand.

Only `crontab` is used — no daemons or extra scheduler dependencies.

## Adding another account

Just run `./setup.sh` again and create a new id, or manually:

```bash
mkdir -p .sessions/claude-3
./run.sh claude 3      # then run /login inside, or use setup.sh
```

## Logs

- `logs/<timestamp>-<tool>-<id>.log` — one file per ping.
- `logs/latest-<tool>-<id>.log` — symlink to the newest run.
- Files older than 2 days are pruned automatically on each ping.
