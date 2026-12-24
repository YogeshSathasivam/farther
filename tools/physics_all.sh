#!/bin/sh
# Runs the physics test for every vehicle side by side and prints one table.
cd "$(dirname "$0")/.."
T="$(mktemp -d)"
for v in $(sed -n 's/^const ORDER.*= \[\(.*\)\]/\1/p' game/vehicle/vehicle_specs.gd | tr -d '",'); do
	tools/godot_run.sh 170 --headless --fixed-fps 30 -s tests/physics_test.gd -- --vehicle="$v" > "$T/$v" 2>&1 &
done
wait
cat "$T"/* | grep -v "^WARNING\|^     at:\|^vehicle "
grep -L "PHYSICS TEST PASSED" "$T"/* | sed 's/.*\//did not pass: /'
