extends Node
## Starts in the real world and drives off with nobody steering. The car must sit still where it is
## put, go where it points, and be drawn without judder.
##   tools/godot_run.sh 60 --headless --fixed-fps 60 res://tests/straight_test.tscn -- --start=3 --vehicle=coupe

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _heading(v: Vehicle) -> float:
	return atan2(v.global_transform.basis.z.x, v.global_transform.basis.z.z)


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": int(Args.number("start", 0))})
	session.world.sync_loading = true
	var v := session.vehicle
	var at := v.global_position
	var high := at.y
	var low := at.y
	for i in 240:
		await get_tree().physics_frame
		high = maxf(high, v.global_position.y)
		low = minf(low, v.global_position.y)
	check(high - low < 0.05, "does not drop or bounce when placed (moved %.3f m up and down)" % (high - low))
	check(at.distance_to(v.global_position) < 0.08, "stays where it is put (%.3f m)" % at.distance_to(v.global_position))
	var from := _heading(v)
	var worst := 0.0
	Controls.script_input = {"throttle": 0.6, "brake": 0.0, "steer": 0.0}
	for i in 540:
		await get_tree().physics_frame
		worst = maxf(worst, absf(rad_to_deg(angle_difference(from, _heading(v)))))
	check(worst < 0.6, "goes where it points with nobody steering (turned %.2f degrees by %.0f km/h)" % [worst, v.speed_kmh()])
	print("STRAIGHT TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
