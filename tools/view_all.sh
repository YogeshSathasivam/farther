#!/bin/sh
# Takes studio pictures of the named vehicles and joins them into sheets.
# Usage: tools/view_all.sh <output folder> <vehicle>...
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$1"; shift
for v in "$@"; do
	"$ROOT/tools/godot_run.sh" 120 --windowed --resolution 960x540 res://tools/view_vehicle.tscn -- --vehicle=$v 2>&1 | grep -E "ERROR|error" | head -5
	o="$ROOT/tests/output/car_${v}"
	python3 "$ROOT/tools/sheet.py" "$OUT/${v}_out.png" 2 ${o}_a_front34.png ${o}_b_rear34.png ${o}_c_side.png ${o}_d_front.png
	python3 "$ROOT/tools/sheet.py" "$OUT/${v}_in.png" 2 ${o}_e_rear.png ${o}_f_top.png ${o}_h_cockpit.png ${o}_k_inside.png
done
