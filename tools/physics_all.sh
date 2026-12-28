#!/bin/sh
# Runs the physics test for every vehicle side by side and prints one table.
cd "$(dirname "$0")/.."
# One import first: what starts side by side must find everything registered already.
tools/import.sh || { echo "did not pass: the import, so no vehicle was tried"; exit 1; }
T="$(mktemp -d)"
for v in $(sed -n 's/^const ORDER.*= \[\(.*\)\]/\1/p' game/vehicle/vehicle_specs.gd | tr -d '",'); do
	tools/godot_run.sh 170 --headless --fixed-fps 30 res://tests/physics_test.tscn -- --vehicle="$v" > "$T/$v" 2>&1 &
done
wait
cat "$T"/* | grep -v "^WARNING\|^     at:\|^vehicle "
grep -L "PHYSICS TEST PASSED" "$T"/* | sed 's/.*\//did not pass: /'
