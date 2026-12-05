#!/usr/bin/env bash
# Stop the chat UI started by ui/start.sh.
PIDFILE="$(cd "$(dirname "$0")" && pwd)/.ui.pid"
if [ -s "$PIDFILE" ] && kill "$(cat "$PIDFILE")" 2>/dev/null; then
  echo "chat UI stopped"
else
  echo "chat UI was not running"
fi
rm -f "$PIDFILE"
