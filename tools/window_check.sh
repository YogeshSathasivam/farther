#!/bin/zsh
# Does the renderer complain when much is in view? Shows a wood and a city from high up at High for a few seconds each,
# in a window, and fails on any error it prints, such as "Too many instances using shader instance variables".
#   tools/window_check.sh
cd "${0:A:h}/.."
failed=0
look() { # name, arguments
	local name=$1 out; shift
	out=$(tools/godot_run.sh 120 --windowed --resolution 1600x900 -- --scene=world --windowed --defaults --time=10.5 --weather=fair --season=summer --postcard=130,-22,0,60,0 --shots=8 --quit=9 --jpg --set=graphics/preset=high,graphics/auto_adapt=false --label=check_$name "$@" 2>&1)
	if ! echo "$out" | grep -q "^saved"; then
		echo "FAIL  $name: no picture was taken"
		failed=1
	elif echo "$out" | grep -q "ERROR"; then
		echo "FAIL  $name: $(echo "$out" | grep -c "ERROR") errors, such as $(echo "$out" | grep -m1 "ERROR")"
		failed=1
	else
		echo "ok    $name: the renderer has nothing to say"
	fi
}
look wood --seed=42 --goto=-158,-31102 --towards=-99,-31114
look city --goto=city
look city_by_night --goto=city --time=22.5
[ $failed = 0 ] && echo "WINDOW CHECK PASSED" || echo "WINDOW CHECK FAILED"
exit $failed
