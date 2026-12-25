#!/bin/sh
# Registers new scripts, assets and the native library with Godot. Everything that starts the game from
# a script calls this first, because Godot cannot use what it has not imported.
# Usage: tools/import.sh        Ends at once if nothing is new, and with an error if the import failed.
#
# Only one import runs at a time, and nobody goes on before it has finished. Several imports side by side
# write the same files in .godot: a game started in the middle finds the list of native libraries empty,
# and stops because it does not know WheelDevice and the other native classes.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
LIMIT="${IMPORT_LIMIT:-900}" # seconds to wait for an import that another process has begun
CLASSES="$ROOT/.godot/global_script_class_cache.cfg"
LIBRARIES="$ROOT/.godot/extension_list.cfg"
DONE="$ROOT/.godot/import_done" # written only after a whole import without errors
LOCK="$ROOT/.godot/import_lock"

whole() { [ -s "$CLASSES" ] && grep -q "farther_native.gdextension" "$LIBRARIES" 2>/dev/null; }
current() {
	[ -f "$DONE" ] && whole && [ -z "$(find "$ROOT/game" "$ROOT/tests" "$ROOT/assets" "$ROOT/bin" "$ROOT/project.godot" -newer "$DONE" \( -name '*.gd' -o -name '*.glb' -o -name '*.png' -o -name '*.jpg' -o -name '*.webp' -o -name '*.exr' -o -name '*.hdr' -o -name '*.gdshader' -o -name '*.ogg' -o -name '*.wav' -o -name '*.gdextension' -o -name 'project.godot' \) 2>/dev/null | head -1)" ]
}

[ -d "$LOCK" ] || ! current || exit 0
mkdir -p "$ROOT/.godot"
WAITED=0
until mkdir "$LOCK" 2>/dev/null; do
	# Whoever held the lock may have been stopped half way. Its number is written just after the lock is made.
	OWNER="$(cat "$LOCK/pid" 2>/dev/null)"
	if [ -n "$OWNER" ] && ! kill -0 "$OWNER" 2>/dev/null; then
		mv "$LOCK" "$LOCK.$$" 2>/dev/null && rm -rf "$LOCK.$$"
		continue
	fi
	if [ "$WAITED" -ge "$LIMIT" ]; then
		echo "FAILED: another import has not finished after ${LIMIT}s ($LOCK)"
		exit 1
	fi
	sleep 1
	WAITED=$((WAITED + 1))
done
echo $$ > "$LOCK/pid"
LOG="$(mktemp)"
trap 'rm -rf "$LOCK" "$LOG"' EXIT
trap 'exit 1' INT TERM HUP
current && exit 0 # the one we waited for has done it

rm -f "$DONE"
touch "$LOCK/begun" # what changes from now on is for the next import
# In a new copy the first pass only finds the native library, after it has read the scripts that need it.
# Its complaints about them mean nothing, so a second pass has to come out clean.
TRIES=0
while [ "$TRIES" -lt 3 ]; do
	TRIES=$((TRIES + 1))
	KNOWN=no; whole && KNOWN=yes
	"$GODOT" --headless --path "$ROOT" --import > "$LOG" 2>&1; CODE=$?
	[ "$KNOWN" = no ] && whole && [ "$CODE" -eq 0 ] && continue
	if [ "$CODE" -eq 0 ] && whole && ! grep -q "SCRIPT ERROR\|Parse Error" "$LOG"; then
		grep "ERROR" "$LOG" | cut -c1-240 | head -20
		touch -r "$LOCK/begun" "$DONE"
		exit 0
	fi
	break
done
grep "ERROR\|Parse Error" "$LOG" | cut -c1-240 | head -20
echo "FAILED: the import did not work (Godot ended with $CODE)"
exit 1
