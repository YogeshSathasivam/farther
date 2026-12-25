#!/bin/bash
# Ends the game hard, again and again, while it writes the career, and looks each time at what is left.
# Usage: tools/killed_save.sh [times]
TIMES="${1:-25}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
SAVES="$(mktemp -d)"
trap 'command rm -rf "$SAVES"' EXIT
BAD=0; LEAST=0; CAUGHT=0
for i in $(seq 1 "$TIMES"); do
	command rm -f "$SAVES"/known-*
	"$GODOT" --headless --path "$ROOT" res://tests/killed_save_test.tscn -- --quit=900000 --saves="$SAVES" > "$SAVES/run.log" 2>&1 &
	PID=$!
	SAVED=0
	for w in $(seq 1 600); do [ -s "$SAVES/known-0" ] && { SAVED=1; break; }; sleep 0.05; done
	[ "$SAVED" = 1 ] || { echo "FAIL  it never saved"; cat "$SAVES/run.log"; BAD=1; }
	sleep "0.$(printf %03d $((RANDOM % 700)))"
	kill -9 "$PID"; wait "$PID" 2>/dev/null
	NOW="$(cat "$SAVES"/known-* 2>/dev/null | sort -n | tail -1)"; [ -n "$NOW" ] && LEAST="$NOW"
	[ -e "$SAVES/career.json.new" ] && CAUGHT=$((CAUGHT + 1))
	"$GODOT" --headless --path "$ROOT" res://tests/killed_save_test.tscn -- --quit=900000 --saves="$SAVES" --look --least="$LEAST" 2>/dev/null | grep "^ok\|^FAIL" > "$SAVES/look.log"
	cat "$SAVES/look.log"
	grep -q "^ok" "$SAVES/look.log" || BAD=1
done
echo "in $CAUGHT of $TIMES a file was only half swapped"
[ "$BAD" = 0 ] && echo PASSED || echo FAILED
exit $BAD
