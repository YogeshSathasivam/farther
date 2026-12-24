#!/bin/sh
# Joins studio pictures of a freshly built vehicle into one sheet: <folder>/<vehicle>.png
# Usage: tools/art/look.sh <folder> <vehicle> <views, comma separated> [viewer options]
cd "$(dirname "$0")/../.."
OUT="$1"; V="$2"; VIEWS="$3"; shift 3
tools/godot_run.sh 60 --windowed --resolution 1100x620 res://tools/art/view_car.tscn -- --dir="$OUT" --vehicle="$V" --out="$OUT/$V" --views="$VIEWS" "$@" 2>&1 | grep -i "error\|FAILED\|at: " | head -20
F=""
for v in $(echo "$VIEWS" | tr ',' ' '); do F="$F $OUT/${V}_$v.png"; done
python3 tools/art/sheet.py "$OUT/$V.png" 2 $F
