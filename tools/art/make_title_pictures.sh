#!/bin/sh
# Takes the photographs behind the title and the main menu (game/ui/slides.gd), in the game itself at its best
# level, 3840x2160, and puts them in assets/ui/title as WebP. Run it again when the world looks better.
# Needs cwebp (brew install webp). The name of the game stands at the left, a third down: keep that part calm.
# Usage: tools/art/make_title_pictures.sh [name ...]
cd "$(dirname "$0")/../.." || exit 1
OUT=assets/ui/title
ONLY=" $* "
mkdir -p "$OUT"

take() { # name vehicle start seed hour season weather height,pitch,yaw,fov,side,behind [more options]
	if [ "$ONLY" != "  " ] && [ "${ONLY#* "$1" }" = "$ONLY" ]; then return; fi
	NAME=$1; CAR=$2; START=$3; SEED=$4; HOUR=$5; SEASON=$6; SKY=$7; VIEW=$8; shift 8
	tools/godot_run.sh 120 --windowed --resolution 1280x720 -- --scene=world "--vehicle=$CAR" \
		"--set=world/start=$START,world/seed=$SEED,world/time=$HOUR,world/season=$SEASON,world/weather=$SKY,world/time_speed=0.0,graphics/preset=cinematic,traffic/density=0.6" \
		"--postcard=$VIEW" --big=3840x2160 --shots=14 --quit=16 --label="title_$NAME" "$@"
	cwebp -quiet -q 82 -m 6 -sharp_yuv "tests/output/title_${NAME}_01.png" -o "$OUT/$NAME.webp" && du -k "$OUT/$NAME.webp"
	# Kept as it is, and read as a plain picture on a thread.
	[ -f "$OUT/$NAME.webp.import" ] || printf '[remap]\n\nimporter="image"\n' > "$OUT/$NAME.webp.import"
}

take city_night coupe 7 20261224 21.6 summer rain 1.1,2,24,42,-2.6,7.5
take mountain_dawn suv 2 11 6.4 summer fair 1.6,1,-20,46,3.0,9
take coast supercar 4 77 18.6 summer fair 1.3,0,26,44,-2.8,8 --goto=-4200,1650
take rain hatchback 1 20261224 11 autumn rain 1.0,3,-22,40,2.4,7
take snow pickup 2 20261224 9.5 winter snow 1.5,1,24,44,-2.8,8.5
take motorway lorry 0 20261224 17.8 summer fair 2.2,2,20,42,-6,22
take bus_town bus 6 20261224 16.8 spring fair 1.9,2,-22,46,5,15
take taxi taxi 7 20261224 8.4 summer clear 1.2,3,24,42,-2.6,7.5
take street sedan_ev 7 4 13 summer fair 1.7,0,-12,50,3.5,10
take fields classic 5 20261224 18.2 autumn fair 1.2,1,22,42,-2.4,7
take desert muscle 3 20261224 18.4 summer clear 1.0,2,-24,40,2.6,7.5
take circuit supercar 9 20261224 17.4 summer fair 0.9,3,24,42,-2.6,7.5

du -ck "$OUT"/*.webp | tail -1
