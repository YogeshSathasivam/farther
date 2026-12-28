#!/bin/sh
# Runs every automated test and reports which passed. A script error anywhere counts as a failure.
# Usage: tools/test_all.sh [quick]      JOBS=4 tools/test_all.sh   (how many run side by side)
#        PART=2/5 tools/test_all.sh   (every fifth test, from the second on: five machines share the list, nothing is left out)
cd "$(dirname "$0")/.."
MINUTES=3
[ "$1" = "quick" ] && MINUTES=1
JOBS="${JOBS:-5}"
PART="${PART:-1/1}"
PARTS="${PART#*/}"; PART="${PART%/*}"
[ "$PART" -ge 1 ] && [ "$PART" -le "$PARTS" ] || { echo "PART must be like 2/5"; exit 1; }
# One import first: what starts side by side must find everything registered already.
tools/import.sh || { echo "The import failed, so no test was run"; exit 1; }
T="$(mktemp -d)"
N=0
run() {
	NAME="$1"; shift
	N=$((N + 1))
	[ $(((N - 1) % PARTS + 1)) -eq "$PART" ] || return 0
	FILE="$T/$(printf '%03d' $N)"
	echo "$NAME" > "$FILE.name"
	while [ "$(ls "$T" | grep -c '\.busy$')" -ge "$JOBS" ]; do sleep 0.3; done
	touch "$FILE.busy"
	( "$@" > "$FILE.out" 2>&1; rm "$FILE.busy" ) &
}
godot() { tools/godot_run.sh 900 --headless "$@"; }
physics() { tools/physics_all.sh; }
apart() { SAVES="$(mktemp -d)"; godot --fixed-fps 30 res://tests/apart_test.tscn -- --quit=900000 --saves="$SAVES"; rm -rf "$SAVES"; }

physics_table() { OUT="$(physics)"; echo "$OUT"; echo "$OUT" | grep -q "did not pass" || echo "PASSED"; }
run "vehicle physics, every vehicle, dry wet snow" physics_table
wait
run "the lock of the land, many threads at once" tools/quick_lock_test.sh
run "same world from the same number" godot -s tests/determinism_test.gd
run "the same world on every kind of computer" godot -s tests/one_world_test.gd
run "forgetting far roads is never felt" godot -s tests/forget_test.gd
run "streets, lots and junctions fit together" godot res://tests/network_test.tscn
run "every place can be reached by road" godot res://tests/route_test.tscn
run "limits as on the signs, and free ways into yards" godot res://tests/limits_test.tscn
run "motorways: gentle, joined up and clear of other roads" godot -s tests/motorway_test.gd
run "direction signs: in sight, off the road and right" godot res://tests/direction_signs_test.tscn
run "land without steps, rivers running downhill" godot -s tests/land_test.gd
run "bridges wherever a road meets water" godot -s tests/bridge_test.gd
run "no road under the ground" godot -s tests/buried_test.gd
run "every bridge open to drive and closed at its edges" godot res://tests/deck_test.tscn
run "railways: gentle, clear of everything, smooth to cross" godot -s tests/rail_test.gd
run "trains on time, barriers down before them" godot --fixed-fps 30 res://tests/trains_test.tscn
run "traffic keeps off a shut level crossing" godot --fixed-fps 30 res://tests/rail_traffic_test.tscn
run "hit by a train: car" godot --fixed-fps 60 res://tests/train_hit_test.tscn -- --vehicle=coupe
run "hit by a train: bus" godot --fixed-fps 60 res://tests/train_hit_test.tscn -- --vehicle=bus
run "hit by a train: lorry and trailer" godot --fixed-fps 60 res://tests/train_hit_test.tscn -- --vehicle=lorry --trailer=box
run "smooth roads, no gaps between pieces" godot res://tests/surface_test.tscn
run "no kerb or pavement in the carriageway" godot res://tests/clear_kerbs_test.tscn
run "building kit: every use, style and distance" godot res://tests/kit_test.tscn
run "no gaps in any building" godot res://tests/kit_gaps_test.tscn
run "parked cars and drives lie on the ground" godot -s tests/parked_test.gd
run "smooth streets, junctions and roundabouts" godot res://tests/streets_test.tscn
run "traffic with its wheels on the road in junctions and roundabouts" godot res://tests/junction_ride_test.tscn -- --nodes=12
run "streets solid well ahead of a fast car" godot res://tests/solid_test.tscn
run "towns shared out and built" godot -s tests/towns_test.gd
run "benches and doors for people" godot --fixed-fps 30 res://tests/benches_test.tscn
run "nothing solid where people drive, in the whole game" godot res://tests/free_road_test.tscn
run "nothing on the tarmac of streets and junctions" godot -s tests/clear_road_test.gd
run "the open sky is no tunnel" godot -s tests/open_sky_test.gd
run "signs say what the map says" godot -s tests/signs_test.gd
run "problem report" godot -s tests/report_test.gd
run "sound" godot res://tests/audio_test.tscn
run "closes while still loading" tools/godot_run.sh 90 --headless res://tests/quit_test.tscn
run "maps, names on them and the display" godot --fixed-fps 60 res://tests/map_test.tscn
run "moving the map: two fingers, mouse, keys" godot --fixed-fps 60 res://tests/map_move_test.tscn
run "two fingers on every list" godot --fixed-fps 60 res://tests/fingers_test.tscn
run "new versions: looking, getting, the window" godot --fixed-fps 60 res://tests/update_test.tscn
run "replacing the app on a Mac" godot -s tests/update_mac_test.gd
run "a drive begins in the country that was asked for" godot --headless res://tests/starts_test.tscn
run "every menu screen" godot --fixed-fps 60 res://tests/ui_test.tscn
run "picture suited to the computer" godot --fixed-fps 60 res://tests/graphics_test.tscn
# This one looks at pictures, so it needs a screen.
[ -n "$CI" ] || run "no grass inside the car" tools/godot_run.sh 500 --windowed --resolution 960x540 res://tests/meadow_test.tscn -- --quit=490
[ -n "$CI" ] || run "the night sky after a jump in time" tools/godot_run.sh 300 --windowed --resolution 960x540 res://tests/sky_jump_test.tscn -- --quit=290
run "pictures behind the menu" godot res://tests/slides_test.tscn
run "loading a drive without a hitch" godot res://tests/load_test.tscn -- --slowly
run "jumps end in a lane, clear of junctions" godot res://tests/lane_test.tscn
run "the dark lifts only over finished ground" godot res://tests/ground_test.tscn -- --slowly --short
run "the same for the jumps of the career" godot res://tests/career_ground_test.tscn -- --slowly
for c in "0 coupe" "1 muscle" "3 hatchback" "5 truck" "6 supercar" "0 taxi" "3 classic" "1 camper" "5 bus" "6 lorry"; do
	set -- $c
	run "sits still and goes straight, start $1, $2" godot --fixed-fps 60 res://tests/straight_test.tscn -- --start=$1 --vehicle=$2
done
for v in $(sed -n 's/^const ORDER.*= \[\(.*\)\]/\1/p' game/vehicle/vehicle_specs.gd | tr -d '",'); do
	run "smooth turns on keys, $v" godot --fixed-fps 60 res://tests/feel_test.tscn -- --vehicle=$v
	run "a calm chase camera, $v" godot --fixed-fps 60 res://tests/camera_test.tscn -- --vehicle=$v
	run "a set course on keys alone, $v" godot --fixed-fps 30 res://tests/keys_test.tscn -- --vehicle=$v
done
for v in hatchback supercar sedan_ev classic bus; do
	run "the same course with a stick, $v" godot --fixed-fps 30 res://tests/keys_test.tscn -- --vehicle=$v --stick
done
for v in coupe camper lorry; do
	run "the same course on keys in rain, $v" godot --fixed-fps 30 res://tests/keys_test.tscn -- --vehicle=$v --wet=1
	run "the same course on keys in snow, $v" godot --fixed-fps 30 res://tests/keys_test.tscn -- --vehicle=$v --snow=1
done
run "easy for a beginner on keys: cars" godot --fixed-fps 30 res://tests/easy_test.tscn -- --vehicle=hatchback,coupe,supercar,sedan_ev,muscle,suv,taxi
run "easy for a beginner on keys: the rest" godot --fixed-fps 30 res://tests/easy_test.tscn -- --vehicle=pickup,classic,camper,truck,bus,lorry
run "easy for a beginner on keys: in snow" godot --fixed-fps 30 res://tests/easy_test.tscn -- --vehicle=hatchback,muscle,classic,truck --snow=1
run "back up a kerb: cars" godot --fixed-fps 30 res://tests/kerb_test.tscn -- --vehicle=hatchback,coupe,supercar,sedan_ev,muscle,suv,taxi
run "back up a kerb: the rest" godot --fixed-fps 30 res://tests/kerb_test.tscn -- --vehicle=pickup,classic,camper,truck,bus,lorry
run "every vehicle and trailer is complete" godot --fixed-fps 60 res://tests/fleet_test.tscn
run "every camera keeps its place in the car" godot res://tests/seat_test.tscn
run "looking round with the mouse, and who has it" godot --fixed-fps 60 res://tests/look_test.tscn
run "lorry, bus and eight-wheeler" godot --fixed-fps 30 res://tests/axles_test.tscn
run "trailers: hitching, backing up, letting go" godot --fixed-fps 30 res://tests/trailer_test.tscn -- --trailer=none --yard
for t in box flatbed tanker container; do
	run "trailer on the road: $t" godot --fixed-fps 30 res://tests/trailer_test.tscn -- --trailer=$t
done
run "autodrive hauls a full trailer" godot --fixed-fps 30 res://tests/haul_test.tscn -- --minutes=$MINUTES
run "round a roundabout: car, bus and lorry" godot --fixed-fps 30 res://tests/ring_test.tscn
run "no barrier across a road or a roundabout" godot res://tests/barriers_test.tscn
run "autodrive switched on in odd places" godot --fixed-fps 30 res://tests/switch_on_test.tscn
run "a bus gets past a queue beside its tight turn" godot --fixed-fps 30 res://tests/long_drive_test.tscn -- --minutes=2.5 --vehicle=bus --start=6 --traffic=empty --queue=11
run "autodrive by routes in traffic: the bus" godot --fixed-fps 30 res://tests/long_drive_test.tscn -- --minutes=4 --vehicle=bus --start=6
for b in car van bus rig traffic; do
	run "turns of every kind: $b" godot --fixed-fps 30 res://tests/turns_test.tscn -- --body=$b --each=1
done
run "simulated steering wheel" godot --fixed-fps 30 res://tests/wheel_sim_test.tscn
run "wheel rotation and gear lever, every vehicle" godot --fixed-fps 30 res://tests/lever_test.tscn
run "wheel set-up steps" godot --fixed-fps 30 res://tests/wheel_setup_test.tscn
run "open-road drive, hills" godot --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=0
run "open-road drive, mountains in rain" godot --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=2 --wet
run "open-road drive, snow, pickup" godot --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=5 --snow --vehicle=pickup
run "town drive" godot --fixed-fps 30 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=6
run "town drive on a slow machine" godot --fixed-fps 13 res://tests/drive_test.tscn -- --minutes=$MINUTES --start=6 --late
run "a car waiting at a junction lets the player go first" godot --fixed-fps 30 res://tests/meet_test.tscn -- --mine=3 --steps=4 --by=14 --case=0,0,1,2
run "traffic, realistic" godot --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=$MINUTES --preset=realistic
run "traffic stands on its shadow in the mountains" godot --fixed-fps 60 res://tests/under_test.tscn -- --at=2
run "traffic on a motorway, past its slip roads in the outer lane" godot --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=2 --preset=realistic --start=12
run "traffic, rush hour in a city" godot --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=$MINUTES --preset=rush_hour --start=7
run "autodrive on a motorway, through services and off it" godot --fixed-fps 30 res://tests/motorway_drive_test.tscn
run "cars on the streets of a town, none out of nowhere" godot --fixed-fps 30 res://tests/busy_streets_test.tscn
run "traffic, roadworks on most roads" godot --fixed-fps 30 res://tests/traffic_test.tscn -- --minutes=$((MINUTES * 2)) --preset=realistic --roadworks=1 --density=0.8
run "autodrive lane keeping and cruise" godot --fixed-fps 30 res://tests/modes_test.tscn
run "routes, deliveries and time trials" godot --fixed-fps 30 res://tests/activities_test.tscn -- --minutes=12
run "the career's money, file and first hours" godot res://tests/career_test.tscn
run "work on offer, and how parking is judged" godot res://tests/market_test.tscn
run "a job in hand and everything goes wrong" godot --fixed-fps 30 res://tests/trouble_test.tscn --
run "every kind of job can be found" godot res://tests/kinds_test.tscn -- --find
for t in taxi delivery van truck lorry bus; do
	run "kinds of job: $t" godot --fixed-fps 30 res://tests/kinds_test.tscn -- --trade=$t
done
run "doors and benches close by, over the edges of the map's squares" godot res://tests/near_search_test.tscn
for t in taxi delivery truck lorry bus rest; do
	run "a job in hand over a break: $t" godot --fixed-fps 30 res://tests/held_job_test.tscn -- --only=$t
done
run "into the bays of real yards by hand" godot --fixed-fps 30 res://tests/docks_test.tscn -- --drive=1 --yards=3
run "into the bays of real yards with keys alone" godot --fixed-fps 60 res://tests/docks_test.tscn -- --drive=2 --yards=2 --keys
run "room for a lorry with a trailer in every yard" godot res://tests/lorry_yards_test.tscn
run "in at the gate of every yard without a step" godot --fixed-fps 30 res://tests/gates_test.tscn
for v in hatchback muscle classic truck bus lorry; do
	run "off the road and back by oneself: $v" godot --fixed-fps 30 res://tests/offroad_test.tscn -- --vehicle=$v --places=10
	run "off the road and back by oneself in rain: $v" godot --fixed-fps 30 res://tests/offroad_test.tscn -- --vehicle=$v --places=10 --weather=rain
done
run "service, breaks and questions on the way" godot --fixed-fps 30 res://tests/career_life_test.tscn
for t in delivery taxi truck lorry bus; do
	run "menu, job, pay, quit and again: $t" tools/journey.sh $t whole
	run "quit in the middle of the job: $t" tools/journey.sh $t half
done
run "the game ended hard while it saves" tools/killed_save.sh 10
run "the game ended hard while it saves a new career" tools/killed_save.sh 10 fresh
run "whose doing a knock was" godot --fixed-fps 60 res://tests/knock_blame_test.tscn
run "what counts as a red light" godot res://tests/red_light_test.tscn
run "free drive leaves the career alone" apart
run "the career's screens" godot --fixed-fps 60 res://tests/career_ui_test.tscn
run "fuel and charge used" godot --fixed-fps 30 res://tests/fuel_test.tscn
for t in taxi delivery truck bus; do
	# The truck's first work is 9 km away, and it has 4 more to go with the load.
	run "a whole job, $t" godot --fixed-fps 30 res://tests/jobs_test.tscn -- --only=$t --minutes=$([ $t = truck ] && echo 30 || echo 25)
done
run "knock-over signs, fences and skid marks" godot --fixed-fps 30 res://tests/knock_test.tscn
run "autodrive waits for people on the road" godot --fixed-fps 60 res://tests/people_ahead_test.tscn
run "past whatever has broken down" godot --fixed-fps 30 res://tests/breakdown_test.tscn
run "put back on the road, never on top of others" godot --fixed-fps 30 res://tests/put_back_test.tscn
run "through a tunnel both ways" godot --fixed-fps 30 res://tests/tunnel_test.tscn
run "steering wheel and hands, every vehicle" godot --fixed-fps 60 res://tests/hands_test.tscn
run "people in the streets" godot --fixed-fps 60 res://tests/people_test.tscn
run "nobody walks in the road" godot --fixed-fps 30 res://tests/people_roads_test.tscn
run "where people walk" godot res://tests/walkways_test.tscn
run "animals" godot --fixed-fps 60 res://tests/animals_test.tscn
run "airfield, quarry and circuit" godot --fixed-fps 30 res://tests/landmark_test.tscn
run "small places beside the road and the album" godot res://tests/sights_test.tscn
run "a clear view for the album's pictures" godot --headless res://tests/album_view_test.tscn
wait
echo "part $PART of $PARTS: $(ls "$T" | grep -c "\.name$") of $N tests"
FAILED=0
for F in "$T"/*.name; do
	OUT="${F%.name}.out"
	if grep -q "PASSED" "$OUT" && ! grep -q "SCRIPT ERROR\|FAILED\|TIMED OUT\|did not pass" "$OUT"; then
		echo "pass  $(cat "$F")"
	else
		echo "FAIL  $(cat "$F")"
		grep "FAIL\|SCRIPT ERROR\|at: \|TIMED OUT\|did not pass" "$OUT" | head -8 | sed 's/^/        /'
		[ -z "$CI" ] || { echo "        --- all it said, the end of it:"; grep -v '^world:' "$OUT" | tail -60 | cut -c1-400 | sed 's/^/        | /'; }
		FAILED=$((FAILED + 1))
	fi
done
if [ "$FAILED" -eq 0 ]; then echo "ALL TESTS PASSED"; else echo "$FAILED TEST(S) FAILED; logs in $T"; exit 1; fi
