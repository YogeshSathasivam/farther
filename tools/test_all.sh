#!/bin/sh
# Runs every automated test and reports which passed. A script error anywhere counts as a failure.
# Usage: tools/test_all.sh [quick]
cd "$(dirname "$0")/.."
MINUTES=3
[ "$1" = "quick" ] && MINUTES=1
FAILED=0
run() {
	NAME="$1"; shift
	OUT="$(tools/godot_run.sh 900 --headless "$@" 2>&1)"
	if echo "$OUT" | grep -q "PASSED" && ! echo "$OUT" | grep -q "SCRIPT ERROR\|FAILED\|TIMED OUT"; then
		echo "pass  $NAME"
	else
		echo "FAIL  $NAME"
		echo "$OUT" | grep "FAIL\|SCRIPT ERROR\|at: \|TIMED OUT" | head -8 | sed 's/^/        /'
		FAILED=$((FAILED + 1))
	fi
}
run "same world from the same number" -s tests/determinism_test.gd
run "problem report" -s tests/report_test.gd
run "vehicle physics, six vehicles, dry wet snow" --fixed-fps 30 -s tests/physics_test.gd
run "simulated steering wheel" --fixed-fps 30 res://tests/wheel_sim_test.tscn
run "wheel set-up steps" --fixed-fps 30 res://tests/wheel_setup_test.tscn
run "open-road drive, hills" --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=0
run "open-road drive, mountains in rain" --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=2 --wet
run "open-road drive, snow, pickup" --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=5 --snow --vehicle=pickup
run "town drive" --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=6
run "traffic, realistic" --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=$MINUTES --preset=realistic
run "traffic, rush hour in a city" --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=$MINUTES --preset=rush_hour --start=7
run "traffic, roadworks on most roads" --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=$((MINUTES * 2)) --preset=realistic --roadworks=1 --density=0.8
run "autodrive lane keeping and cruise" --fixed-fps 30 res://tests/modes_test.tscn
run "routes, deliveries and time trials" --fixed-fps 30 res://tests/activities_test.tscn -- --minutes=12
run "knock-over signs and skid marks" --fixed-fps 30 res://tests/knock_test.tscn
if [ "$FAILED" -eq 0 ]; then echo "ALL TESTS PASSED"; else echo "$FAILED TEST(S) FAILED"; exit 1; fi
