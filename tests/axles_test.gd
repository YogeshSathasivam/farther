extends Node
## Vehicles on two, four and more axles: every wheel carries its share, all steered wheels turn round one point,
## and a bus, a lorry by itself and an eight-wheel tipper pull away, stop, turn and change lanes calmly.
##   tools/godot_run.sh 150 --headless --fixed-fps 30 res://tests/axles_test.tscn

var failures := 0
var v: Vehicle
var driver: PlayerDriver


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _hold(seconds: float, input: Dictionary) -> Dictionary:
	var lean := 0.0
	var up := 1.0
	var esc := 0.0
	var side := 0.0
	Controls.script_input = input
	for i in int(seconds * 120.0):
		await get_tree().physics_frame
		var b := v.global_transform.basis
		lean = maxf(lean, absf(rad_to_deg(asin(clampf(b.x.y, -1.0, 1.0)))))
		up = minf(up, b.y.y)
		esc += v.out[Vehicle.O_ESC] / 120.0
		side = maxf(side, absf(v.speed * v.angular_velocity.y) / 9.81)
		if Args.has("trace") and i % 60 == 0:
			print("     %.1f s %.1f km/h gear %d %.0f rpm, steer %.2f, yaw %.1f, lean %.1f, clutch %.2f, front slide %.2f rear %.2f" % [i / 120.0, v.speed_kmh(), v.gear, v.rpm, v.in_steer, rad_to_deg(v.angular_velocity.y), lean, v.out[Vehicle.O_CLUTCH], v.out[Vehicle.O_FRONT_SLIDE], v.out[Vehicle.O_REAR_SLIDE]])
	return {"lean": lean, "up": up, "esc": esc, "side": side}


func _run() -> void:
	await get_tree().process_frame
	add_child(TestTrack.new())
	driver = PlayerDriver.new()
	add_child(driver)
	Controls.level = Controls.Level.KEYBOARD
	for id: String in ["lorry", "bus", "rigid8"]:
		v = Vehicle.new()
		add_child(v)
		v.setup_from(id, HeavySpecs.get_spec(id))
		v.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.05, 1350.0)))
		driver.attach(v)
		print("%s: %.1f t on %d wheels" % [v.spec["name"], v.mass / 1000.0, v.wheel_count])
		var was := v.global_position
		await _hold(4.0, {})
		var sum := 0.0
		var off := 0.0
		for i in v.wheel_count:
			var load := v.wheel_value(i, Vehicle.W_LOAD) / 9.81
			sum += load
			off = maxf(off, absf(load - float(v.axles[i / 2]["load"]) * 0.5) / v.mass)
		check(absf(sum - v.mass) < v.mass * 0.01 and off < 0.02, "stands on all its wheels, each with its share (%.0f kg in all, worst %.1f%% off)" % [sum, off * 100.0])
		check(v.global_position.distance_to(was) < 0.05, "and stays there (%.3f m)" % v.global_position.distance_to(was))
		# Every steered wheel points along a circle round the same middle.
		await _hold(4.0, {"steer": 1.0})
		var fixed := 0.0
		var n := 0
		for a: Dictionary in v.axles:
			if float(a["steer"]) == 0.0:
				fixed += float(a["z"])
				n += 1
		fixed /= n
		var middles: Array[float] = []
		for i in v.wheel_count:
			var angle := v.wheel_steer_angle(i)
			if absf(angle) > 0.01:
				middles.append((fixed - v.ray_setup[i * 6 + 2]) / tan(angle) + v.ray_setup[i * 6])
		check(middles.size() >= 2 and middles.max() - middles.min() < 0.05, "its %d steered wheels turn round one point, %.1f m to the right" % [middles.size(), middles[0]])
		await _hold(4.0, {})
		var t := 0.0
		while v.speed_kmh() < 80.0 and t < 80.0:
			await _hold(0.1, {"throttle": 1.0})
			t += 0.1
		check(t < 60.0, "reaches 80 km/h in %.1f s, in gear %d at %.0f rpm" % [t, v.gear, v.rpm])
		var r := await _hold(0.7, {"steer": 1.0, "throttle": 0.4})
		var r2 := await _hold(1.4, {"steer": -1.0, "throttle": 0.4})
		await _hold(0.7, {"steer": 1.0, "throttle": 0.4})
		var r3 := await _hold(5.0, {"throttle": 0.4})
		check(r3["up"] > 0.98 and r["esc"] + r2["esc"] + r3["esc"] == 0.0 and absf(rad_to_deg(v.angular_velocity.y)) < 0.5, "a lane change: leans %.1f degrees, pulls %.2f g, stability control quiet, straight again" % [maxf(r["lean"], r2["lean"]), maxf(r["side"], r2["side"])])
		r = await _hold(8.0, {"steer": 1.0, "throttle": 0.4})
		check(r["up"] > 0.98, "the key held for 8 s: leans %.1f degrees at %.2f g, and stays up" % [r["lean"], r["side"]])
		await _hold(4.0, {"throttle": 1.0})
		var from := v.global_position
		var v0 := v.speed
		t = 0.0
		while v.speed > 0.3 and t < 15.0:
			await _hold(0.05, {"brake": 1.0})
			t += 0.05
		var g := v0 * v0 / 2.0 / from.distance_to(v.global_position) / 9.81
		check(g > 0.45, "stops from %.0f km/h in %.1f m (%.2f g)" % [v0 * 3.6, from.distance_to(v.global_position), g])
		v.queue_free()
		await get_tree().physics_frame
	print("AXLES TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
