#!/usr/bin/env bash
# Debug helper: open an interactive bash shell inside a session's container.
# Usage: ./run.sh <claude|codex> <id>
set -e

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

TOOL="${1:-}"
ID="${2:-}"
if [[ "$TOOL" != "claude" && "$TOOL" != "codex" ]] || [[ -z "$ID" ]]; then
  echo "Usage: $0 <claude|codex> <id>"
  exit 1
fi

env_opts=()
case "$TOOL" in
  claude) IMAGE="claude-ping:latest"; MOUNT_TARGET="/root/.claude" ;;
  # codex binary lives under /root/.codex, so mount the session elsewhere and
  # point CODEX_HOME at it (matches how codex-ping.sh runs).
  codex)  IMAGE="codex-ping:latest";  MOUNT_TARGET="/session"; env_opts=(-e CODEX_HOME=/session) ;;
esac

SESSION_DIR="${BASE_DIR}/.sessions/${TOOL}-${ID}"
mkdir -p "$SESSION_DIR"

docker run --rm -it \
  -v "${SESSION_DIR}:${MOUNT_TARGET}" \
  "${env_opts[@]}" \
  -w "$MOUNT_TARGET" \
  "$IMAGE" \
  bash
