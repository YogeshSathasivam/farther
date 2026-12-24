#!/bin/sh
# Measures frame rate on autodrive for each preset in a few kinds of country.
# Usage: tools/bench.sh [presets] [starts] [extra game options]
#   tools/bench.sh "low high" "1 7"
cd "$(dirname "$0")/.."
PRESETS="${1:-low medium high ultra}"
STARTS="${2:-1 5 7}"
EXTRA="$3"
for start in $STARTS; do
	for preset in $PRESETS; do
		tools/godot_run.sh 200 --windowed --resolution 1920x1080 -- --scene=world --windowed --drive=auto --vehicle=coupe --time=10.5 --weather=fair --start=$start --bench=6 --quit=15 --label=start$start --set=graphics/preset=$preset,graphics/auto_adapt=false $EXTRA 2>&1 | grep "^bench\|^   render\|ERROR"
	done
done
