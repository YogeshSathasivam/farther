#!/bin/sh
# Takes the photographs behind the title and the main menu (game/ui/slides.gd), in the game itself at its best
# level, 3840x2160, and puts them in assets/ui/title as WebP. Run it again when the world looks better.
# Needs cwebp (brew install webp). The name of the game stands at the left, a third down: keep that part calm.
# Places are chosen by kind, not by fixed spots, so it still works when the world has changed: look at every picture
# afterwards, and give one that is not good another world number.
# Usage: tools/art/make_title_pictures.sh [name ...]      OUT=folder and SIZE=1920x1080 for a trial
cd "$(dirname "$0")/../.." || exit 1
OUT=${OUT:-assets/ui/title}
SIZE=${SIZE:-3840x2160}
ONLY=" $* "
mkdir -p "$OUT"

# The camera stands so many metres beside (left is negative) and behind the vehicle (negative is in front of it), and
# turns by itself so that the vehicle comes to stand in the right-hand part of the picture.
take() { # name vehicle start seed hour season weather height,pitch,fov,side,behind [more options]
	if [ "$ONLY" != "  " ] && [ "${ONLY#* "$1" }" = "$ONLY" ]; then return; fi
	NAME=$1; CAR=$2; START=$3; SEED=$4; HOUR=$5; SEASON=$6; SKY=$7; VIEW=$8; shift 8
	VIEW=$(echo "$VIEW" | awk -F, '{ d = 57.2958; turn = $5 > 0 ? 13 + atan2($4, $5) * d : 193 - atan2($4, -$5) * d; printf "%s,%s,%.1f,%s,%s,%s", $1, $2, turn, $3, $4, $5 }')
	tools/godot_run.sh 120 --windowed --resolution 1280x720 -- --scene=world "--vehicle=$CAR" \
		"--set=world/start=$START,world/seed=$SEED,world/time=$HOUR,world/season=$SEASON,world/weather=$SKY,world/time_speed=0.0,graphics/preset=cinematic,traffic/density=${TRAFFIC:-0.0}" \
		"--postcard=$VIEW" "--big=$SIZE" --shots=14 --quit=16 "--label=title_$NAME" "$@"
	cwebp -quiet -q 82 -m 6 -sharp_yuv "tests/output/title_${NAME}_01.png" -o "$OUT/$NAME.webp" && du -k "$OUT/$NAME.webp"
	# A small copy, for the first moment: it is there before the large one has been read.
	mkdir -p "$OUT/small"; sips -Z 960 -s format jpeg -s formatOptions 80 "tests/output/title_${NAME}_01.png" --out "$OUT/small/$NAME.jpg" >/dev/null
	# Kept as it is, and read as a plain picture on a thread.
	[ -f "$OUT/$NAME.webp.import" ] || printf '[remap]\n\nimporter="image"\n' > "$OUT/$NAME.webp.import"
}

# (TRAFFIC=0.5; take ...) lets other cars into that picture. --goto=downtown stands in the middle of a city (--off=metres moves it).
# start: 0 hills, 1 forest, 2 mountains, 3 desert, 4 coast, 5 farmland, 6 town, 7 city, 8 village, 9 race circuit
take mountain_dawn suv 2 4242 6.6 summer fair 1.5,1,44,-3.0,8.5
take coast supercar 4 77 18.4 summer fair 1.2,1,42,-2.8,7.5
take rain hatchback 1 20261224 11 autumn rain 1.1,2,42,-2.6,7.0
take snow pickup 2 20261224 9.5 winter snow 1.5,1,44,-3.0,8.5
(TRAFFIC=0.5; take motorway lorry 0 20261224 17.6 summer fair 2.0,3,46,-5.5,-15)
take village classic 8 20261224 17.2 autumn fair 1.2,1,42,-2.6,7.0
take city_night coupe 7 20261224 20.6 summer rain 1.1,2,42,-2.6,7.5 --goto=downtown
take fields muscle 5 20261224 18.0 summer clear 1.1,1,42,-2.6,-7.0
take desert pickup 3 11 18.2 summer clear 1.3,1,42,-2.9,8.0
take bus bus 6 20261224 16.6 spring fair 1.9,2,46,-5.0,-14
take hills sedan_ev 0 4 8.2 spring fair 1.3,1,44,-2.8,7.5
take circuit supercar 9 20261224 17.4 summer fair 0.9,3,42,-2.6,-7.0

du -ck "$OUT"/*.webp | tail -1
