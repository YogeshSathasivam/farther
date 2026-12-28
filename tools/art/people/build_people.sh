#!/bin/bash
# Makes the people and animals from nothing: fetches the CC0 originals, then builds texture sheets, bodies in their
# clothes, things to carry and animals, and packs them into assets/people/ and assets/animals/.
#   tools/art/people/build_people.sh <work folder> [fetch|licences|sheets|cast|props|animals|pack ...]
set -e
cd "$(dirname "$0")/../../.."
WORK="$1"; shift
[ -n "$WORK" ] || { echo "Say where to work: $0 <folder>"; exit 1; }
STEPS="${*:-fetch licences sheets cast props animals pack}"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
PY="$(ls -d /Applications/Blender.app/Contents/Resources/*/python/bin/python3* | head -1)"
for step in $STEPS; do
	case $step in
		fetch) python3 -I tools/art/people/fetch.py ;;
		licences) python3 -I tools/art/people/licences.py ;;
		sheets) python3 -I tools/art/people/textures.py cloth hair skin ;;
		cast) "$BLENDER" -b --factory-startup --python-exit-code 1 --python tools/art/people/build.py -- "$WORK/cast" ;;
		props) "$PY" tools/art/people/props.py "$WORK/props" ;;
		animals) "$BLENDER" -b --factory-startup --python-exit-code 1 --python tools/art/people/animals.py -- "$WORK/animals" ;;
		pack)
			tools/godot_run.sh 600 --headless --import
			tools/godot_run.sh 400 --headless -s tools/art/people/pack.gd -- "$WORK/cast" "$WORK/props"
			tools/godot_run.sh 100 --headless -s tools/art/people/pack_animals.gd -- "$WORK/animals" ;;
	esac
done
