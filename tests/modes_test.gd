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
	var worst := -INF # metres past the edge of the road that it is on
	var slid := 0.0
	var knock := 0.0
	var was := 0.0
	for i in int(50.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if i % 30 == 0:
			var s: Array = world.gen.surface_at(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
			var on: Dictionary = world.gen.nearest_road(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, 60.0)
			worst = maxf(worst, absf(float(s[2])) - float(on.get("half_width", 4.0)))
			slid += 0.25 if maxf(v.wheel_value(0, 5), v.wheel_value(2, 5)) > 5.0 else 0.0
			knock = maxf(knock, was - v.speed_kmh())
			was = v.speed_kmh()
			if Args.has("trace"):
				print("    t=%.1f off=%.1f kmh=%.0f steer=%.2f slip=%.2f" % [i / 120.0, float(s[2]), v.speed_kmh(), v.in_steer, v.wheel_value(0, 5)])
				var a := d.autodrive
				print("           on %s of half width %.1f, %.1f from its middle, wants %.1f, %.0f m to the junction%s, at (%.0f, %.0f)" % [a.cursor.key, a.cursor.half_width(), a._lateral, a.lane_wanted(), a.cursor.to_junction(), "" if a.turn == null else ", in a turn at %.0f of %.0f m, bend %.3f" % [a._turn_s, a.turn.length, a.turn.bend(a._turn_s)], v.global_position.x + world.origin_x, v.global_position.z + world.origin_z])
	var here := v.global_position + Vector3(world.origin_x, 0.0, world.origin_z)
	check(d.auto_mode() == "lane", "lane keeping stays on while only the pedals are used")
	check(here.distance_to(start) > 250.0, "the driver's pedal moves the car (%.0f m)" % here.distance_to(start))
	check(worst < 0.5, "it holds the road by itself (at most %.1f m past the edge)" % worst)
	check(slid < 0.6, "without sliding (%.1f s)" % slid)
	check(knock < 25.0, "and without hitting anything (%.0f km/h lost in a quarter of a second at most)" % knock)

	# A car standing in the way is the driver's business: it must not swerve for it.
	d.recover()
	await _seconds(1.0)
	d.set_autodrive(true)
	w.throttle = 0.35
	await _seconds(6.0)
	var further: RoadCursor = d.autodrive.cursor.copy()
	further.advance(90.0)
	var spot: Vector3 = further.lane_point(further.lane_offset())
	var other: TrafficCar = world.traffic.add_parked(spot + Vector3(world.origin_x, 0.0, world.origin_z), Basis.looking_at(further.tangent(), Vector3.UP), 0.3)
	var swerve := 0.0
	for i in int(20.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if v.global_position.distance_to(other.global_position) < 14.0:
			break
		if d.autodrive.turn == null:
			swerve = maxf(swerve, absf(d.autodrive._lateral - d.autodrive.lane_wanted()))
	check(v.global_position.distance_to(other.global_position) < 30.0 and swerve < 0.8, "it does not swerve for a car ahead (%.1f m at most from its lane, %.0f m from the car)" % [swerve, v.global_position.distance_to(other.global_position)])
	world.traffic.remove(other)
	d.recover()
	await _seconds(1.0)
	d.set_autodrive(true)

	# The force turns the wheel along with it, softly, and a hand that only rests on it is no driver.
	for hand: float in [0.0, 0.05]:
		w.hands_grip = hand
		w.hands_target_deg = 0.0
		w.throttle = 0.3
		var gap := 0.0
		var quick := 0.0
		for i in int(12.0 * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
			if i > 240:
				gap = maxf(gap, absf(w.angle_deg - d.rim_for(d.steer)))
				quick = maxf(quick, absf(w.velocity))
		var who := "hands off" if hand == 0.0 else "a light hand"
		check(d.auto_mode() == "lane", "%s: lane keeping stays on" % who)
		check(gap < 60.0 and quick < 400.0, "%s: the wheel goes along without spinning (at most %.0f degrees behind, %.0f degrees a second)" % [who, gap, quick])

	# A wheel without force stays where it is, and that is no driver either; turned by hand, it is.
	w.hands_grip = 0.0
	w.motor = false
	w.ffb_set_force(0.0)
	w.ffb_set_spring(0.0, 0.0)
	d.set_autodrive(false)
	d.set_autodrive(true)
	await _seconds(8.0)
	check(d.auto_mode() == "lane", "a wheel without force, left alone: lane keeping stays on")
	w.hands_grip = 1.0
	w.hands_target_deg = w.angle_deg + 60.0
	await _seconds(1.0)
	check(not d.autodrive_on, "a wheel without force, turned by hand: lane keeping goes off")
	w.motor = true
	w.hands_grip = 0.0
	d.set_autodrive(true)
	await _seconds(3.0)
	check(d.auto_mode() == "lane", "and it can be switched on again")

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
