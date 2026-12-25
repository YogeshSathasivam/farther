#!/bin/bash
# Ends the game hard, again and again, while it writes the career, and looks each time at what is left.
# Usage: tools/killed_save.sh [times] [fresh] [folder for what went wrong]
#   fresh: every time a career of its own, in an empty folder; otherwise one career goes on from kill to kill.
TIMES="${1:-25}"; HOW="${2:-on}"; KEEP="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
ALL="$(mktemp -d)"
trap 'command rm -rf "$ALL"' EXIT
BAD=0; LEAST=0; CAUGHT=0; SAVES="$ALL/0"; mkdir "$SAVES"
for i in $(seq 1 "$TIMES"); do
	if [ "$HOW" = fresh ]; then SAVES="$ALL/$i"; mkdir "$SAVES"; LEAST=0; fi
	command rm -f "$SAVES"/known-*
	"$GODOT" --headless --path "$ROOT" res://tests/killed_save_test.tscn -- --quit=900000 --saves="$SAVES" > "$SAVES/run.log" 2>&1 &
	PID=$!
	SAVED=0
	for w in $(seq 1 1200); do [ -s "$SAVES/known-0" ] && { SAVED=1; break; }; kill -0 "$PID" 2>/dev/null || break; sleep 0.05; done
	[ "$SAVED" = 1 ] || { echo "FAIL  it never saved"; cat "$SAVES/run.log"; BAD=$((BAD + 1)); }
	sleep "0.$(printf %03d $((RANDOM % 700)))"
	kill -9 "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
	NOW="$(cat "$SAVES"/known-* 2>/dev/null | sort -n | tail -1)"; [ -n "$NOW" ] && LEAST="$NOW"
	[ -e "$SAVES/career.json.new" ] && CAUGHT=$((CAUGHT + 1))
	[ -n "$KEEP" ] && { command rm -rf "$SAVES.as_left"; cp -R "$SAVES" "$SAVES.as_left"; }
	"$GODOT" --headless --path "$ROOT" res://tests/killed_save_test.tscn -- --quit=900000 --saves="$SAVES" --look --least="$LEAST" > "$SAVES/look.all" 2>&1 &
	PID=$!
	for w in $(seq 1 600); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
	kill -9 "$PID" 2>/dev/null # a script that does not load leaves an empty scene running for ever
	wait "$PID" 2>/dev/null
	if grep "^ok" "$SAVES/look.all"; then :; else
		grep "^FAIL" "$SAVES/look.all" || { echo "FAIL  nothing was said:"; cat "$SAVES/look.all"; }
		BAD=$((BAD + 1))
		if [ -n "$KEEP" ]; then mkdir -p "$KEEP"; cp -R "$SAVES.as_left" "$KEEP/$$-$i"; cp "$SAVES/look.all" "$KEEP/$$-$i/"; fi
	fi
done
echo "$TIMES kills, $CAUGHT with a file half swapped, $BAD wrong"
[ "$BAD" = 0 ] && echo PASSED || echo FAILED
[ "$BAD" = 0 ]
