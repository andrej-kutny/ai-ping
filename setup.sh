#!/usr/bin/env bash
#
# Interactive setup wizard for claude-ping / codex-ping.
#
#   1. pick tool  (claude | codex)
#   2. pick or create a session
#   3. headless login  (Claude auth code | Codex device code)
#   4. schedule pings via a managed crontab block
#
# Pure bash + docker + crontab. No extra dependencies.

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SESSIONS_DIR="${BASE_DIR}/.sessions"
INTERVAL_MIN=302   # 5h02m between pings

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

die() { echo "error: $*" >&2; exit 1; }

ask_yn() {
  # ask_yn "prompt" [default:y|n]  -> returns 0 for yes, 1 for no
  local prompt="$1" def="${2:-n}" ans hint
  [[ "$def" == "y" ]] && hint="[Y/n]" || hint="[y/N]"
  read -rp "$prompt $hint " ans
  ans="${ans:-$def}"
  [[ "$ans" == [Yy]* ]]
}

image_for() { [[ "$1" == "claude" ]] && echo "claude-ping:latest" || echo "codex-ping:latest"; }
mount_for() { [[ "$1" == "claude" ]] && echo "/root/.claude"     || echo "/session"; }

image_exists() { docker image inspect "$1" >/dev/null 2>&1; }

ensure_image() {
  local tool="$1" img; img="$(image_for "$tool")"
  if ! image_exists "$img"; then
    echo "Image '$img' not found."
    if ask_yn "Build both images now (./build.sh)?" y; then
      "${BASE_DIR}/build.sh" || die "build failed"
    else
      die "cannot continue without the '$img' image"
    fi
  fi
}

# Install/replace a managed crontab block. $1=key, $2=body (empty removes it).
crontab_write_block() {
  local key="$1" body="$2"
  local begin="# >>> ping ${key} >>>"
  local end="# <<< ping ${key} <<<"
  local current new
  current="$(crontab -l 2>/dev/null || true)"
  # drop any existing block for this key, then strip leading blank lines
  new="$(printf '%s\n' "$current" | awk -v b="$begin" -v e="$end" '
    $0==b {skip=1; next} $0==e {skip=0; next} !skip {print}' | sed -e '/./,$!d')"
  if [[ -n "$body" ]]; then
    [[ -n "$new" ]] && new="${new}"$'\n'
    new="${new}${begin}"$'\n'"${body}"$'\n'"${end}"
  fi
  printf '%s\n' "$new" | crontab -
}

# ---------------------------------------------------------------------------
# 1. tool
# ---------------------------------------------------------------------------

command -v docker  >/dev/null 2>&1 || die "docker not found on PATH"
command -v crontab >/dev/null 2>&1 || die "crontab not found on PATH"

echo "=== claude-ping / codex-ping setup ==="
echo
echo "Which tool?"
echo "  1) claude"
echo "  2) codex"
read -rp "Select [1-2]: " tsel
case "$tsel" in
  1) TOOL=claude ;;
  2) TOOL=codex ;;
  *) die "invalid selection" ;;
esac

ensure_image "$TOOL"

# ---------------------------------------------------------------------------
# 2. session
# ---------------------------------------------------------------------------

mkdir -p "$SESSIONS_DIR"
mapfile -t IDS < <(for d in "${SESSIONS_DIR}/${TOOL}-"*; do [[ -d "$d" ]] && echo "${d##*/${TOOL}-}"; done)

echo
echo "Existing ${TOOL} sessions:"
if [[ ${#IDS[@]} -eq 0 ]]; then
  echo "  (none yet)"
else
  for i in "${!IDS[@]}"; do echo "  $((i+1))) ${TOOL}-${IDS[$i]}"; done
fi
echo "  n) create new"
read -rp "Select [1-${#IDS[@]}/n]: " ssel

IS_NEW=0
if [[ "$ssel" == "n" || "$ssel" == "N" ]]; then
  read -rp "New id (e.g. 1, work, personal): " ID
  [[ -n "$ID" ]] || die "id cannot be empty"
  IS_NEW=1
elif [[ "$ssel" =~ ^[0-9]+$ ]] && (( ssel >= 1 && ssel <= ${#IDS[@]} )); then
  ID="${IDS[$((ssel-1))]}"
else
  die "invalid selection"
fi

SESSION_DIR="${SESSIONS_DIR}/${TOOL}-${ID}"
mkdir -p "$SESSION_DIR"
echo "Session: ${TOOL}-${ID}  ->  ${SESSION_DIR}"

# ---------------------------------------------------------------------------
# 3. login
# ---------------------------------------------------------------------------

DO_LOGIN=0
if [[ $IS_NEW -eq 1 ]]; then
  ask_yn "Log in to this new session now?" y && DO_LOGIN=1
else
  ask_yn "Re-authenticate this session now?" n && DO_LOGIN=1
fi

if [[ $DO_LOGIN -eq 1 ]]; then
  IMG="$(image_for "$TOOL")"
  MNT="$(mount_for "$TOOL")"
  echo
  if [[ "$TOOL" == "claude" ]]; then
    echo ">> Claude will start. Inside it: run '/login', open the printed URL,"
    echo ">> paste the auth code back, then type '/exit' when done."
    echo
    docker run --rm -it -v "${SESSION_DIR}:${MNT}" -w "$MNT" "$IMG" claude
  else
    echo ">> Codex device-code login will start. Open the printed URL on any device"
    echo ">> and approve the code. It exits automatically once authorized."
    echo ">> (If your ChatGPT workspace blocks device-code auth, an admin must enable it.)"
    echo
    docker run --rm -it -v "${SESSION_DIR}:${MNT}" -e CODEX_HOME="$MNT" "$IMG" codex login --device-auth
  fi
  echo
fi

# ---------------------------------------------------------------------------
# 4. schedule
# ---------------------------------------------------------------------------

SCRIPT="${BASE_DIR}/${TOOL}-ping.sh"
KEY="${TOOL}-${ID}"

echo
read -rp "Pings per day for ${KEY} [0=skip, 1, 2, 3] (default 0): " PPD
PPD="${PPD:-0}"
[[ "$PPD" =~ ^[0-3]$ ]] || die "expected 0, 1, 2 or 3"

if [[ "$PPD" -eq 0 ]]; then
  if crontab -l 2>/dev/null | grep -qF "# >>> ping ${KEY} >>>"; then
    if ask_yn "Remove the existing crontab schedule for ${KEY}?" n; then
      crontab_write_block "$KEY" ""
      echo "Removed schedule for ${KEY}."
    fi
  fi
  echo "No schedule set. Done."
  exit 0
fi

read -rp "First ping time HH:MM (24h, e.g. 06:28): " FIRST
IFS=: read -r HH MM <<<"$FIRST"
[[ "$HH" =~ ^[0-9]{1,2}$ && "$MM" =~ ^[0-9]{1,2}$ ]] || die "invalid time '$FIRST'"
(( 10#$HH < 24 && 10#$MM < 60 )) || die "time out of range '$FIRST'"

BASE=$(( 10#$HH * 60 + 10#$MM ))
BODY=""
echo
echo "Scheduled ping times (every 5h02m):"
for (( i=0; i<PPD; i++ )); do
  m=$(( BASE + INTERVAL_MIN * i ))
  ch=$(( (m/60) % 24 )); cm=$(( m % 60 ))
  printf '  %02d:%02d\n' "$ch" "$cm"
  line="$(printf '%d %d * * * %s %s' "$cm" "$ch" "$SCRIPT" "$ID")"
  [[ -n "$BODY" ]] && BODY="${BODY}"$'\n'
  BODY="${BODY}${line}"
done
echo

if ask_yn "Install this schedule into your crontab?" y; then
  crontab_write_block "$KEY" "$BODY"
  echo "Installed. Current block:"
  crontab -l 2>/dev/null | awk "/# >>> ping ${KEY} >>>/,/# <<< ping ${KEY} <<</"
else
  echo "Skipped. To install manually, add to 'crontab -e':"
  echo "# >>> ping ${KEY} >>>"
  printf '%s\n' "$BODY"
  echo "# <<< ping ${KEY} <<<"
fi
