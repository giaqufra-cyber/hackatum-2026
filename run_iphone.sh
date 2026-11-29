#!/usr/bin/env bash
# Runs the app on a connected iPhone, with the backend on this Mac.
#
#   ./run_iphone.sh             phone and Mac on the same Wi-Fi
#   ./run_iphone.sh --tunnel    any network (a public https URL via cloudflared)
#   ./run_iphone.sh -- --release   anything after -- goes to `flutter run`
#
# Starts Flask on port 5001 for the network (unless it is already reachable
# there), picks the first iPhone `flutter devices` lists (or $IPHONE_ID) and
# runs the app against it with --dart-define=API_URL=…. Ctrl-C (or q in
# flutter) stops everything this script started.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PORT=5001
TUNNEL=false
FLUTTER_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --tunnel) TUNNEL=true ;;
    --) shift; FLUTTER_ARGS=("$@"); break ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 1 ;;
  esac
  shift
done

FLUTTER="$(command -v flutter || echo "$HOME/development/flutter/bin/flutter")"
[[ -x "$FLUTTER" ]] || { echo "flutter not found (put it on PATH)" >&2; exit 1; }
PY="$ROOT/backend/.venv/bin/python"
[[ -x "$PY" ]] || { echo "No backend venv: see 'Run locally' in README.md" >&2; exit 1; }

PIDS=()
cleanup() {
  for pid in "${PIDS[@]:-}"; do
    [[ -n "$pid" ]] && pkill -P "$pid" 2>/dev/null; kill "$pid" 2>/dev/null || true
  done
}
trap cleanup EXIT INT TERM

reachable() { curl -s -o /dev/null --max-time 2 "$1/trees/1"; }

# --- The iPhone ---------------------------------------------------------------
DEVICE="${IPHONE_ID:-$("$FLUTTER" devices --machine 2>/dev/null | "$PY" -c '
import json, sys
phones = [d for d in json.load(sys.stdin)
          if d.get("targetPlatform") == "ios" and not d.get("emulator")]
print(phones[0]["id"] if phones else "")')}"
if [[ -z "$DEVICE" ]]; then
  echo "No iPhone found. Plug it in, unlock it, tap 'Trust' and enable Developer Mode." >&2
  exit 1
fi

# --- Where the phone finds the backend ------------------------------------------
if $TUNNEL; then
  HOST_URL="http://127.0.0.1:$PORT"
else
  IP="$(ipconfig getifaddr en0 || ipconfig getifaddr en1 || true)"
  [[ -n "$IP" ]] || { echo "This Mac has no Wi-Fi address. Join the phone's network or use --tunnel." >&2; exit 1; }
  HOST_URL="http://$IP:$PORT"
fi

# --- Backend ----------------------------------------------------------------------
if reachable "$HOST_URL"; then
  echo "Backend already running at $HOST_URL"
else
  if lsof -nP -iTCP:$PORT -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port $PORT is taken by a backend the phone can't reach (probably 'python app.py'," >&2
    echo "which only listens on localhost). Stop it and run this script again." >&2
    exit 1
  fi
  echo "Starting the backend (log: backend/flask.log)…"
  (cd "$ROOT/backend" && exec "$PY" -m flask --app app run --host 0.0.0.0 --port $PORT --debug \
    >"$ROOT/backend/flask.log" 2>&1) &
  PIDS+=($!)
  for _ in $(seq 40); do reachable "$HOST_URL" && break; sleep 0.5; done
  reachable "$HOST_URL" || { echo "Backend didn't start, see backend/flask.log" >&2; exit 1; }
fi

API_URL="$HOST_URL"
if $TUNNEL; then
  command -v cloudflared >/dev/null || { echo "Install cloudflared: brew install cloudflared" >&2; exit 1; }
  echo "Opening a tunnel…"
  LOG="$(mktemp -t cloudflared)"
  cloudflared tunnel --url "http://127.0.0.1:$PORT" >"$LOG" 2>&1 &
  PIDS+=($!)
  API_URL=""
  for _ in $(seq 60); do
    API_URL="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOG" | head -1 || true)"
    [[ -n "$API_URL" ]] && reachable "$API_URL" && break
    sleep 0.5
  done
  [[ -n "$API_URL" ]] || { echo "No tunnel URL, see $LOG" >&2; exit 1; }
fi

echo "iPhone $DEVICE → backend $API_URL"
[[ $TUNNEL == false ]] && echo "On the phone, allow 'Local Network' access when asked."
cd "$ROOT/frontend"
"$FLUTTER" run -d "$DEVICE" --dart-define=API_URL="$API_URL" "${FLUTTER_ARGS[@]+"${FLUTTER_ARGS[@]}"}"
