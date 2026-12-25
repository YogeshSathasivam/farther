#!/bin/zsh
# What Low, Medium and High cost, place by place: the runs for the speed table, on an otherwise idle computer.
#   tools/speed_table.sh [places | bench | threads]     each part stays under five minutes; without a word, all three
cd "${0:A:h}/.."
part=${1:-all}
out=tests/output/speed_table.txt
costs() { tools/godot_run.sh 290 --windowed --resolution 1920x1080 res://tools/costs.tscn -- --defaults --quit=285 "$@" 2>&1 | grep "^PLACE\|^PEOPLE\|^COST\|^  and\|^PART\|rror" | tee -a $out; }
drive() { # level, start, time, weather, more: frames a second while autodrive drives, everything as a player has it
	tools/godot_run.sh 60 --windowed --resolution 1920x1080 -- --scene=world --defaults --drive=auto --start=$2 --time=$3 --weather=$4 --bench=12 --quit=40 --set=graphics/preset=$1,graphics/auto_adapt=false "${@:5}" 2>&1 | grep "^bench\|^   render\|^   \|rror" | sed "s/^/DRIVE $1 start $2 at $3 $4 ${5:-}: /" | tee -a $out
}
echo "$(date '+%F %T') $(git rev-parse --short HEAD) $part" >> $out
if [ $part = all ] || [ $part = places ]; then
	costs --cases=centre,centre_night,forest,road --levels=low,medium,high
fi
if [ $part = all ] || [ $part = bench ]; then
	for level in low medium high; do
		drive $level 7 15 fair; drive $level 7 22 rain; drive $level 1 15 fair
	done
fi
if [ $part = all ] || [ $part = threads ]; then
	# An old laptop has four threads.
	for level in low medium; do
		drive $level 7 15 fair --threads=4; drive $level 1 15 fair --threads=4
	done
fi
echo "SPEED TABLE DONE"
