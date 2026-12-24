extends Node
## Autodrive's two part-time modes, driven through a simulated steering wheel:
## "lane" steers while the driver works the pedals, "cruise" holds the speed
## while the driver steers. Also checks that a firm input hands the car back.
##   godot --headless --fixed-fps 30 --path . res://tests/modes_test.tscn

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _seconds(s: float) -> void:
	for i in int(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	Controls.use_simulated_wheel(true)
	var w: SimWheel = Controls.sim_wheel
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "hatchback", "seed": 20261224, "start": 5})
	var world: World = session.world
	world.sync_loading = true
	var v := session.vehicle
	var d := session.driver
	await _seconds(1.0)

	# Lane keeping: hands off, a steady foot on the pedal.
	Settings.put_base("drive/autodrive_mode", "lane")
	d.set_autodrive(true)
	w.hands_grip = 0.0
	w.throttle = 0.0
	await _seconds(3.0)
	check(absf(v.speed) < 1.5, "lane keeping leaves the speed to the driver: no pedal, no movement (%.1f km/h)" % v.speed_kmh())
	w.throttle = 0.42
	var start := v.global_position + Vector3(world.origin_x, 0.0, world.origin_z)
	var worst := 0.0
	for i in int(50.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if i % 30 == 0:
			var s: Array = world.gen.surface_at(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
			worst = maxf(worst, absf(float(s[2])))
			if Args.has("trace"):
				print("    t=%.1f off=%.1f kmh=%.0f steer=%.2f slip=%.2f" % [i / 120.0, float(s[2]), v.speed_kmh(), v.in_steer, v.wheel_value(0, 5)])
	var here := v.global_position + Vector3(world.origin_x, 0.0, world.origin_z)
	var road: Dictionary = world.gen.nearest_road(here.x, here.z, 60.0)
	check(d.auto_mode() == "lane", "lane keeping stays on while only the pedals are used")
	check(here.distance_to(start) > 250.0, "the driver's pedal moves the car (%.0f m)" % here.distance_to(start))
	check(not road.is_empty() and worst < float(road.get("half_width", 4.0)) + 1.0, "it holds the road by itself (furthest %.1f m from the middle)" % worst)

	# A firm turn of the wheel takes the steering back.
	w.hands_grip = 1.0
	w.hands_target_deg = 120.0 if w.angle_deg < 0.0 else -120.0
	await _seconds(1.0)
	check(not d.autodrive_on, "turning the wheel firmly switches lane keeping off")
	w.hands_target_deg = 0.0
	w.throttle = 0.0
	w.brake = 0.8
	await _seconds(4.0)
	w.brake = 0.0
	d.recover()
	await _seconds(1.0)

	# Cruise: the car looks after the speed, the driver holds the wheel.
	Settings.put_base("drive/autodrive_mode", "cruise")
	d.set_autodrive(true)
	var top := 0.0
	for i in int(9.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		# A simple pair of hands: steer towards what full autodrive would ask for.
		var right := v.global_transform.basis.x
		var cursor: RoadCursor = d.autodrive.cursor
		if cursor != null and cursor.valid():
			var ahead := cursor.copy()
			ahead.advance(14.0)
			var to := ahead.lane_point(ahead.lane_offset()) - v.global_position
			w.hands_target_deg = clampf(-atan2(-to.dot(right), to.dot(-v.global_transform.basis.z)) * 57.3 * 12.0, -200.0, 200.0)
		top = maxf(top, v.speed_kmh())
	check(d.auto_mode() == "cruise", "cruise stays on while the driver steers")
	check(top > 35.0, "cruise brings the car up to speed with no pedal (%.0f km/h)" % top)
	w.brake = 0.7
	await _seconds(0.6)
	check(not d.autodrive_on, "braking switches cruise off")
	w.brake = 0.0
	Controls.use_simulated_wheel(false)
	Settings.put_base("drive/autodrive_mode", "full")
	print("MODES TEST PASSED" if failures == 0 else "MODES TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
