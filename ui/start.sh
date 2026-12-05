#!/usr/bin/env bash
# Start the chat UI in the background on http://127.0.0.1:5173 (PORT=... to change) and print
# a first-visit link that carries the Radiance API key.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PORT="${PORT:-5173}"
API="${API:-http://127.0.0.1:8000}"
KEYFILE="$HOME/.config/radiance/api-key"
PIDFILE="$HERE/.ui.pid"

if ss -ltn 2>/dev/null | grep -q ":$PORT "; then
  echo "something already listens on $PORT (the UI?)"
else
  nohup python3 "$HERE/serve.py" "$PORT" > "$HERE/.ui.log" 2>&1 < /dev/null &
  echo $! > "$PIDFILE"
  for _ in $(seq 1 20); do ss -ltn 2>/dev/null | grep -q ":$PORT " && break; sleep 0.25; done
  ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "the UI did not come up; see $HERE/.ui.log" >&2; exit 1; }
fi
echo "chat UI: http://127.0.0.1:$PORT/"
[ -s "$KEYFILE" ] && echo "first visit (stores the key in the browser): http://127.0.0.1:$PORT/?api=$API&key=$(cat "$KEYFILE")"
echo "stop with ui/stop.sh"
