#!/bin/sh
# Runs Godot with a time limit and prints its output without the noise.
# Usage: tools/godot_run.sh <seconds> <godot arguments...>
LIMIT="$1"; shift
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$(mktemp)"
"$GODOT" --path "$ROOT" "$@" > "$LOG" 2>&1 &
PID=$!
( sleep "$LIMIT"; kill "$PID" 2>/dev/null && echo "TIMED OUT after ${LIMIT}s" >> "$LOG" ) &
WATCH=$!
wait "$PID"; CODE=$?
kill "$WATCH" 2>/dev/null
grep -v -E "^$|^objc\[|Godot Engine v|Metal 4|^\s*$" "$LOG" | cut -c1-240
rm -f "$LOG"
exit $CODE
