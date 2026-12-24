#!/bin/sh
# Runs Godot with a time limit and prints its output without the noise.
# Usage: tools/godot_run.sh <seconds> <godot arguments...>
LIMIT="$1"; shift
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$(mktemp)"
# New scripts and assets must be registered before the game can use them.
CACHE="$ROOT/.godot/global_script_class_cache.cfg"
if [ ! -f "$CACHE" ] || [ -n "$(find "$ROOT/game" "$ROOT/tests" "$ROOT/assets" -newer "$CACHE" \( -name '*.gd' -o -name '*.glb' -o -name '*.png' -o -name '*.jpg' -o -name '*.exr' -o -name '*.hdr' -o -name '*.gdshader' -o -name '*.ogg' -o -name '*.wav' \) 2>/dev/null | head -1)" ]; then
	"$GODOT" --headless --path "$ROOT" --import > "$LOG.import" 2>&1
	grep -E "ERROR|SCRIPT ERROR|Parse Error" "$LOG.import" | cut -c1-240 | head -20
	rm -f "$LOG.import"
	touch "$CACHE"
fi
"$GODOT" --path "$ROOT" "$@" > "$LOG" 2>&1 &
PID=$!
T=0
while kill -0 "$PID" 2>/dev/null; do
	sleep 1
	T=$((T + 1))
	# A script that does not load leaves an empty scene running for ever: stop at once.
	if [ "$T" -le 20 ] && grep -q "SCRIPT ERROR: Parse Error\|Failed to load script" "$LOG"; then
		sleep 1
		kill -9 "$PID" 2>/dev/null
		echo "FAILED: a script did not load" >> "$LOG"
		break
	fi
	if [ "$T" -ge "$LIMIT" ]; then
		kill -9 "$PID" 2>/dev/null
		echo "TIMED OUT after ${LIMIT}s" >> "$LOG"
		break
	fi
done
wait "$PID" 2>/dev/null; CODE=$?
grep -v -E "^$|^objc\[|Godot Engine v|Metal 4|^\s*$" "$LOG" | cut -c1-240
rm -f "$LOG"
exit $CODE
