extends Node
## Headless physics check: acceleration, braking and cornering for each vehicle
## on dry, wet and snowy asphalt.
##   godot --headless --fixed-fps 30 --path . res://tests/physics_test.tscn

var results: Array = []


func _ready() -> void:
	_run.call_deferred()


func _make_ground(surface: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20000.0, 1.0, 20000.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	body.set_meta("surface", surface)
	add_child(body)
	return body


func _wait(seconds: float) -> void:
	var n := int(seconds * 120.0)
	for i in n:
		await get_tree().physics_frame


## Full throttle, but a car with nothing to stop its wheels spinning is driven the way a person would:
## off the pedal while they do.
func _foot(v: Vehicle) -> float:
	if float((v.spec.get("assists", {}) as Dictionary).get("tc", 1.0)) > 0.0 or v.snow_cover < 0.5:
		return 1.0
	var spin := 0.0
	for i in v.wheel_count:
		spin = maxf(spin, v.wheel_value(i, Vehicle.W_SLIP_RATIO))
	return clampf(1.0 - (spin - 0.05) * 7.0, 0.06, 1.0)


func _test_vehicle(id: String, wet: float, snow: float) -> Dictionary:
	var v := Vehicle.new()
	add_child(v)
	v.setup(id)
	v.apply_settings(1.0, 1.0, 1.0, true, true, false)
	v.wetness = wet
	v.snow_cover = snow
	v.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 0.0)))
	await _wait(2.0)
	var r := {"id": id, "wet": wet, "snow": snow}
	r["rest_yaw"] = absf(rad_to_deg(v.global_transform.basis.get_euler().y))
	r["rest_height"] = v.global_position.y
	r["rest_speed"] = v.linear_velocity.length()

	# 0-100 km/h
	v.in_throttle = 1.0
	var t := 0.0
	var t100 := -1.0
	while t < 60.0:
		v.in_throttle = _foot(v)
		await get_tree().physics_frame
		t += 1.0 / 120.0
		if v.speed_kmh() >= 100.0:
			t100 = t
			break
	r["t100"] = t100
	# Carry on to find a rough top speed over the next stretch.
	var top := v.speed_kmh()
	if snow < 0.5 and wet < 0.5:
		var t2 := 0.0
		while t2 < 45.0:
			await get_tree().physics_frame
			t2 += 1.0 / 120.0
			top = maxf(top, v.speed_kmh())
	r["top"] = top

	# Bring it back to 100 and brake.
	v.in_throttle = 0.0
	while v.speed_kmh() > 101.0:
		v.in_brake = 0.3
		await get_tree().physics_frame
	v.in_brake = 0.0
	if v.speed_kmh() < 99.0:
		v.in_throttle = 1.0
		while v.speed_kmh() < 100.0 and t < 260.0:
			v.in_throttle = _foot(v)
			await get_tree().physics_frame
			t += 1.0 / 120.0
		v.in_throttle = 0.0
	var start := v.global_position
	var v0 := v.speed_kmh()
	v.in_brake = 1.0
	var tb := 0.0
	while v.speed_kmh() > 1.0 and tb < 30.0:
		await get_tree().physics_frame
		tb += 1.0 / 120.0
	r["brake_from"] = v0
	# From 100, also for one that never got that far.
	r["brake_dist"] = start.distance_to(v.global_position) * pow(100.0 / clampf(v0, 20.0, 100.0), 2.0)
	r["brake_yaw"] = rad_to_deg(absf(v.global_transform.basis.get_euler().y))
	v.in_brake = 0.0

	# Cornering: hold about 70 km/h and wind on steering lock. Stability control off, to measure the tyres.
	v.apply_settings(1.0, 1.0, 0.0, true, true, false)
	v.in_throttle = 1.0
	var tc := 0.0
	while v.speed_kmh() < 70.0 and tc < 60.0:
		await get_tree().physics_frame
		tc += 1.0 / 120.0
	var max_lat := 0.0
	var steer := 0.0
	var tt := 0.0
	var flipped := false
	while tt < 14.0:
		steer = minf(steer + 0.08 / 120.0, 0.5)
		v.in_steer = steer
		v.in_throttle = 0.35 if v.speed_kmh() < 70.0 else 0.0
		await get_tree().physics_frame
		tt += 1.0 / 120.0
		var lat := absf(v.out[Vehicle.O_YAW] * v.speed) / 9.81
		if tt > 1.0:
			max_lat = maxf(max_lat, lat)
		if v.global_transform.basis.y.y < 0.3:
			flipped = true
			break
	r["lat_g"] = max_lat
	r["flipped"] = flipped
	v.queue_free()
	await get_tree().physics_frame
	return r


## Pulls away on a tilted road with nobody steering. The car must go where it points.
func _test_tilt(id: String, degrees: float) -> Dictionary:
	var v := Vehicle.new()
	add_child(v)
	v.setup(id)
	v.apply_settings(1.0, 1.0, 1.0, true, true, false)
	v.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.4, 0.0)))
	var start := v.global_position
	await _wait(3.0)
	var crept := start.distance_to(v.global_position)
	v.in_throttle = 1.0
	var worst := 0.0
	for i in 240:
		await get_tree().physics_frame
		worst = maxf(worst, absf(rad_to_deg(v.global_transform.basis.get_euler().y)))
	v.queue_free()
	await get_tree().physics_frame
	return {"id": id, "crept": crept, "yaw": worst, "tilt": degrees}


func _run() -> void:
	await get_tree().process_frame
	_make_ground(0)
	var ids := VehicleSpecs.ORDER.duplicate()
	if Args.has("vehicle"):
		ids.assign([Args.text("vehicle")]) # one at a time, so all of them can be run side by side
	var failures := 0
	print("vehicle      cond  0-100s  top km/h  brake m  lat g  rest m")
	for id in ids:
		for cond in [[0.0, 0.0, "dry "], [1.0, 0.0, "wet "], [0.0, 1.0, "snow"]]:
			var r: Dictionary = await _test_vehicle(id, cond[0], cond[1])
			print("%-12s %s  %6.2f  %7.1f  %7.1f  %5.2f  %5.3f%s" % [id, cond[2], r["t100"], r["top"], r["brake_dist"], r["lat_g"], r["rest_height"], "  FLIPPED" if r["flipped"] else ""])
			results.append(r)
	# Sanity rules: wet must brake longer than dry, snow longer than wet.
	for i in range(0, results.size(), 3):
		var dry: Dictionary = results[i]
		var wet: Dictionary = results[i + 1]
		var snow: Dictionary = results[i + 2]
		if not (dry["brake_dist"] < wet["brake_dist"] and wet["brake_dist"] < snow["brake_dist"]):
			print("FAIL braking order for ", dry["id"])
			failures += 1
		if dry["t100"] < 0.0:
			print("FAIL never reached 100 km/h: ", dry["id"])
			failures += 1
		if dry["rest_speed"] > 0.05:
			print("FAIL does not sit still: ", dry["id"], " ", dry["rest_speed"])
			failures += 1
	for b in get_children():
		if b is StaticBody3D:
			b.rotation.z = deg_to_rad(3.5)
	await get_tree().physics_frame
	await get_tree().physics_frame
	for id in ids:
		var r := await _test_tilt(id, 3.5)
		print("%-12s on a 3.5 degree cross-slope: crept %.3f m at rest, turned %.2f degrees pulling away" % [id, r["crept"], r["yaw"]])
		if r["crept"] > 0.05 or r["yaw"] > 1.3:
			print("FAIL slides or turns by itself on a tilted road: ", id)
			failures += 1
	print("PHYSICS TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
