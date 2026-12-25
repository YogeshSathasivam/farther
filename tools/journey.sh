#!/bin/bash
# A player's whole way through the career, for one trade: menu, job, pay, quit, start again, go on. Every leg is a
# program of its own, and the career's file is in a folder of the test, never the player's.
# Usage: tools/journey.sh <delivery|taxi|truck|lorry|bus> [whole|half] [more options, such as --time=23]
TRADE="$1"; WAY="${2:-whole}"; shift; shift 2>/dev/null
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAVES="$(mktemp -d)"
trap 'command rm -rf "$SAVES"' EXIT
BAD=0
leg() {
	OUT="$("$ROOT/tools/godot_run.sh" "$2" --headless --fixed-fps 30 res://tests/journey_test.tscn -- --quit=900000 --slowly --saves="$SAVES" --trade="$TRADE" --leg="$1" "${@:3}")"
	echo "$OUT"
	# Passed, and left by itself with the career noted down.
	if ! grep -q "^JOURNEY PASSED" <<< "$OUT" || grep -q "^  FAIL\|TIMED OUT\|SCRIPT ERROR" <<< "$OUT" || ! grep -q "left the game with" <<< "$OUT"; then BAD=1; fi
}
if [ "$WAY" = half ]; then
	leg half 330 "$@" && leg on 460 "$@"
else
	leg first "${LIMIT:-460}" "$@" # a lorry's way may be long: LIMIT=560 AGAIN=no, so that it still fits into ten minutes
fi
[ "$AGAIN" = no ] || leg again 110 "$@"
[ "$BAD" = 0 ] && echo "PASSED: $TRADE, $WAY" || echo "FAILED: $TRADE, $WAY"
exit $BAD
