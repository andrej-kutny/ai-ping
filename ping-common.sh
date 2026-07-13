#!/usr/bin/env bash
#
# Shared ping runner. Sourced by claude-ping.sh / codex-ping.sh, which set TOOL
# first. Runs one cheap request inside the tool's container to keep the 5-hour
# usage window warm.
#
# Usage (via wrappers):  ./claude-ping.sh <id> [message]
#                        ./codex-ping.sh  <id> [message]

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SESSIONS_DIR="${BASE_DIR}/.sessions"
LOG_DIR="${BASE_DIR}/logs"

: "${TOOL:?ping-common.sh must be sourced from a wrapper that sets TOOL (claude|codex)}"

# Codex ping model / reasoning effort (overridable via env)
CODEX_PING_MODEL="${CODEX_PING_MODEL:-gpt-5.6-luna}"
CODEX_PING_EFFORT="${CODEX_PING_EFFORT:-low}"

list_ids() {
  echo -n "available ${TOOL} ids: "
  local found=0 d
  for d in "${SESSIONS_DIR}/${TOOL}-"*; do
    [[ -d "$d" ]] || continue
    printf '%s ' "${d##*/${TOOL}-}"
    found=1
  done
  [[ $found -eq 0 ]] && printf '(none — run ./setup.sh)'
  echo
}

ID="${1:-}"
if [[ -z "$ID" ]]; then
  echo "Usage: $0 <id> [message]"
  list_ids
  exit 1
fi

SESSION_DIR="${SESSIONS_DIR}/${TOOL}-${ID}"
if [[ ! -d "$SESSION_DIR" ]]; then
  echo "Session directory not found: $SESSION_DIR"
  list_ids
  exit 1
fi

MESSAGE="${2:-Answer only with random number between 1-100}"

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
LOG_FILE="${LOG_DIR}/${TIMESTAMP}-${TOOL}-${ID}.log"
mkdir -p "$LOG_DIR"

# Cleanup logs older than 2 days (symlinks are type l, so latest-* survives)
find "$LOG_DIR" -maxdepth 1 -name "*.log" -type f -mtime +2 -delete

# Per-tool container config
case "$TOOL" in
  claude)
    IMAGE="claude-ping:latest"
    MOUNT_TARGET="/root/.claude"
    run_opts=(-w "$MOUNT_TARGET")
    ping_cmd=(claude --model haiku -c -p "$MESSAGE")
    ;;
  codex)
    IMAGE="codex-ping:latest"
    # The codex binary itself lives under /root/.codex, so mount the session at a
    # separate path and point CODEX_HOME (where auth.json lives) at it instead.
    MOUNT_TARGET="/session"
    run_opts=(-e CODEX_HOME=/session -w /work)
    ping_cmd=(codex exec --skip-git-repo-check --sandbox read-only
              -m "$CODEX_PING_MODEL"
              -c "model_reasoning_effort=${CODEX_PING_EFFORT}"
              "$MESSAGE")
    ;;
  *)
    echo "Unknown TOOL: $TOOL (expected claude|codex)"
    exit 1
    ;;
esac

docker run --rm \
  -v "${SESSION_DIR}:${MOUNT_TARGET}" \
  "${run_opts[@]}" \
  "$IMAGE" \
  "${ping_cmd[@]}" \
  > "$LOG_FILE" 2>&1

# Point latest-<tool>-<id>.log at this run (relative target stays valid within logs/)
ln -sfn "$(basename "$LOG_FILE")" "${LOG_DIR}/latest-${TOOL}-${ID}.log"

cat "$LOG_FILE"
