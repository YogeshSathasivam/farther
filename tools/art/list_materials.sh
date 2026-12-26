#!/bin/sh
# Lists the kinds of built-in material the game uses in assets/ui/material_kinds.json, so that
# the first start on a computer can prepare them all (game/ui/warm_up.gd). Run it again after
# adding materials with new options. Only adds; delete the file first to start afresh.
cd "$(dirname "$0")/../.." || exit 1
OUT=assets/ui/material_kinds.json
go() { tools/godot_run.sh 90 --windowed --resolution 960x540 -- "$@" --material-kinds="$OUT" 2>&1 | grep "material kinds\|ERROR"; }
go --menu=title --quit=6
tools/godot_run.sh 100 --headless res://tools/art/vehicle_kinds.tscn -- --material-kinds="$OUT" | grep "material kinds\|ERROR"
go --menu=garage --quit=8
go --scene=world --drive=auto --start=7 --time=22 --weather=rain --set=graphics/preset=ultra --quit=14
go --scene=world --drive=auto --start=2 --time=12 --weather=snow --vehicle=truck --camera=3 --quit=14
go --scene=world --drive=auto --start=8 --vehicle=pickup --press=hazards@4 --quit=12
go --scene=world --drive=auto --start=9 --vehicle=supercar --camera=3 --quit=12
go --scene=world --drive=auto --start=10 --vehicle=muscle --quit=12
go --scene=world --drive=auto --start=11 --vehicle=suv --quit=12
go --scene=world --drive=auto --goto=tunnel --vehicle=sedan_ev --camera=3 --quit=16
go --scene=world --drive=auto --goto=works --vehicle=hatchback --quit=12
