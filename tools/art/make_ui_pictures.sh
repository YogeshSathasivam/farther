#!/bin/sh
# Takes the photographs of the country that the menus and the loading screen use, in the
# game itself, and puts them in assets/ui/places. Run it again when the world looks better.
# Usage: tools/art/make_ui_pictures.sh [name ...]
cd "$(dirname "$0")/../.." || exit 1
OUT=assets/ui/places
mkdir -p "$OUT/small"
ONLY=" $* "

take() { # name start seed hour season weather height,pitch,yaw,fov,side [more options]
	if [ "$ONLY" != "  " ] && [ "${ONLY#* "$1" }" = "$ONLY" ]; then return; fi
	NAME=$1; START=$2; SEED=$3; HOUR=$4; SEASON=$5; SKY=$6; VIEW=$7; shift 7
	tools/godot_run.sh 90 --windowed --resolution 1920x1080 -- --scene=world \
		"--set=world/start=$START,world/seed=$SEED,world/time=$HOUR,world/season=$SEASON,world/weather=$SKY,world/time_speed=0.0,graphics/preset=ultra,traffic/density=0.25" \
		"--postcard=$VIEW" --jpg --shots=7 --quit=8 --label="place_$NAME" "$@"
	/bin/cp -f "tests/output/place_${NAME}_01.jpg" "$OUT/$NAME.jpg"
}

take hills 0 20261224 16.5 summer fair 3,-4,0,50,0
take forest 1 20261224 10 summer fair 2.4,-1,0,50,0
take mountains 2 11 17 summer fair 6,1,0,50,0
take desert 3 20261224 16.8 summer clear 3,-3,0,45,0
take coast 4 77 17.4 summer fair 9,-6,0,50,0 --goto=-4200,1650 --towards=-3600,1750
take farmland 5 20261224 16.8 autumn fair 3.4,-4,0,48,0
take village 8 20261224 16.5 spring fair 3,-3,0,50,0
take town 6 20261224 16.5 summer fair 3,-1,0,50,0
take city 7 20261224 16.5 summer fair 3,2,0,55,0
take circuit 9 20261224 16.5 summer fair 4,-3,0,50,0
take airfield 10 20261224 17 summer fair 3,-2,0,50,0
take quarry 11 20261224 16 summer fair 5,-3,0,55,0
take anywhere 0 77 17.2 summer fair 7,-3,0,46,0

if [ "$ONLY" = "  " ] || [ "${ONLY#* track }" != "$ONLY" ]; then
	tools/godot_run.sh 90 --windowed --resolution 1920x1080 -- --scene=track "--set=graphics/preset=ultra" \
		"--postcard=5,-5,0,50,0" --jpg --shots=5 --quit=6 --label=place_track
	/bin/cp -f tests/output/place_track_01.jpg "$OUT/track.jpg"
fi

# The small ones, for the row of places to choose from.
for f in "$OUT"/*.jpg; do
	sips -Z 480 -s format jpeg -s formatOptions 88 "$f" --out "$OUT/small/$(basename "$f")" >/dev/null
done
