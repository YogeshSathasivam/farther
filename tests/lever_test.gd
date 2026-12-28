extends Node3D
## The player's own steering wheel and gear lever in every vehicle, with the simulated wheel:
##  - the wheel on screen turns exactly as far as the one in the hands, for wheels of 180 to 2520 degrees, and the
##    car is at full lock just when the wheel says so; the soft lock is where the steering ends
##  - a wheel whose rotation can be set is set to suit each vehicle
##  - six gears and reverse on the lever, twelve in the lorry with two ranges, and nothing silly in places a gearbox
##    does not have; paddles and the automatic keep working
##   godot --headless --fixed-fps 30 --path . res://tests/lever_test.tscn [-- --vehicle=lorry --loud]

var failures := 0
var loud := false
var car: Vehicle
var visual: VehicleVisual
var driver: PlayerDriver
var w: SimWheel
var said: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok or loud:
		print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func wait(seconds: float) -> void:
	for i in maxi(int(seconds * 120.0), 1):
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	loud = Args.has("loud")
	Settings.reset_section("wheel")
	Settings.put("controls/level", "auto")
	Settings.put_base("drive/steer_rotation", 0)
	Settings.put_base("drive/gearbox", "auto")
	Settings.put_base("drive/allow_stall", false)
	Controls.use_simulated_wheel(true)
	w = Controls.sim_wheel
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000.0, 1.0, 4000.0)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	ground.set_meta("surface", 0)
	add_child(ground)
	var only := Args.text("vehicle", "")
	for id: String in VehicleSpecs.ORDER:
		if only == "" or only == id:
			await _vehicle(id)
	Settings.reset_section("wheel")
	Controls.use_simulated_wheel(false)
	Controls.sim_wheel = null
	print("LEVER TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _vehicle(id: String) -> void:
	print(id)
	Settings.set_vehicle(id)
	car = Vehicle.new()
	add_child(car)
	car.setup(id)
	visual = VehicleVisual.new()
	visual.is_player = true
	car.add_child(visual)
	visual.setup(car)
	driver = PlayerDriver.new()
	add_child(driver)
	driver.attach(car)
	driver.message.connect(func(t: String) -> void: said.append(t))
	await _stand()
	await _rotation(id)
	await _gears(id)
	await _shift_key(id)
	driver.queue_free()
	car.queue_free()
	await get_tree().process_frame


func _stand() -> void:
	w.throttle = 0.0
	w.brake = 0.0
	w.clutch = 0.0
	car.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.05, 0.0)))
	driver.put(car.global_transform)
	await wait(0.4)


## Holds the wheel at an angle, whatever pulls at it.
func _hold(degrees: float, seconds: float) -> void:
	for i in int(seconds * 120.0):
		w.angle_deg = clampf(degrees, -w.range_deg * 0.5, w.range_deg * 0.5)
		w.velocity = 0.0
		w.hands_target_deg = degrees
		await get_tree().physics_frame


func _rotation(id: String) -> void:
	var built := float(car.spec["lock_to_lock_deg"])
	for own: int in [180, 270, 540, 900, 1080, 2520]:
		for chosen: int in ([0, 360] if own in [270, 900] else [0]):
			Settings.put_base("wheel/range", own)
			Settings.put_base("drive/steer_rotation", chosen)
			var lock := minf(float(chosen) if chosen > 0 else built, float(own))
			for share: float in [0.3, 1.0, -0.6]:
				await _hold(lock * 0.5 * share, 0.12)
				var seen := -rad_to_deg(visual._steer_now)
				if visual.steering_wheel != null:
					check(absf(absf(seen) - absf(lock * 0.5 * share)) < 0.6, "%s, a wheel of %d, %d in the car: turned %.0f, seen %.0f" % [id, own, int(lock), lock * 0.5 * share, seen])
				check(absf(car.in_steer - share) < 0.01, "%s, a wheel of %d: %.0f degrees steers %.2f (%.2f)" % [id, own, lock * 0.5 * share, share, car.in_steer])
			# Further than the car's steering goes: full lock, and the wheel is pushed back.
			if own > lock + 100.0:
				await _hold(lock * 0.5 + 40.0, 0.2)
				check(is_equal_approx(car.in_steer, 1.0) and w.ffb_force < -0.5, "%s, a wheel of %d: firm past %.0f degrees (%.2f)" % [id, own, lock * 0.5, w.ffb_force])
	Settings.put_base("drive/steer_rotation", 0)
	Settings.put_base("wheel/range", 900)
	# Calmer near the middle, and still full lock at the end.
	Settings.put_base("wheel/middle", 0.6)
	var half := minf(built, 900.0) * 0.5
	await _hold(half * 0.2, 0.12)
	check(car.in_steer > 0.10 and car.in_steer < 0.15, "%s: calmer near the middle (%.3f at a fifth)" % [id, car.in_steer])
	await _hold(half, 0.12)
	check(car.in_steer > 0.99, id + ": and still full lock at the end")
	for middle: float in [0.5, 1.0, 1.5]:
		Settings.put_base("wheel/middle", middle)
		for share: float in [-0.8, 0.0, 0.25, 1.0]:
			check(absf(driver.rim_for(PlayerDriver.answer(share, middle)) - share * half) < (1.0 if middle < 1.5 or absf(share) < 0.9 else 6.0), "%s: rim_for undoes the curve (%.1f, %.2f)" % [id, middle, share])
	Settings.put_base("wheel/middle", 1.0)
	# A wheel the game can set stops just past the car's own lock.
	w.sets_range = true
	Controls.wheel_info = w.get_info()
	driver.apply_settings()
	check(absf(w.range_deg - minf(built + 20.0, 900.0)) < 1.0, "%s: the wheel is set to %.0f degrees" % [id, w.range_deg])
	Settings.put_base("drive/steer_rotation", 360)
	await _hold(90.0, 0.12)
	check(absf(w.range_deg - 380.0) < 1.0 and absf(car.in_steer - 0.5) < 0.01, "%s: set to 360, a quarter turn is half lock (%.2f, %.0f)" % [id, car.in_steer, w.range_deg])
	Settings.put_base("drive/steer_rotation", 0)
	w.sets_range = false
	Controls.wheel_info = w.get_info()
	driver.apply_settings()
	await _hold(0.0, 0.1)


func _press(button: int) -> void:
	w.press(button, true)
	await wait(0.05)
	w.press(button, false)
	await wait(0.05)


## Clutch down, lever over, clutch up, standing still.
func _move(place: int) -> void:
	w.clutch = 1.0
	await wait(0.1)
	w.shifter_gear = place
	await wait(0.6)


func _gears(id: String) -> void:
	var gears := (car.spec["gears"] as Array).size()
	check(gears / int(car.spec.get("ranges", 1)) <= 6, id + ": no more than six places for the lever")
	var electric: bool = car.spec.get("electric", false)
	Settings.put_base("wheel/has_shifter", "yes")
	Settings.put_base("drive/gearbox", "manual_clutch")
	await _stand()
	w.clutch = 1.0
	w.shifter_gear = 1
	await wait(0.2)
	w.shifter_gear = 0
	await wait(0.6)
	w.clutch = 0.0
	check(Controls.level == Controls.Level.WHEEL_SHIFTER, id + ": the lever is in use")
	if electric:
		w.shifter_gear = 3
		await wait(0.2)
		w.throttle = 0.6
		await wait(1.5)
		check(car.speed > 1.0, "%s: electric, drives on in any place forwards (%.1f m/s)" % [id, car.speed])
		await _stand()
		w.shifter_gear = -1
		await wait(0.3)
		w.throttle = 0.6
		await wait(1.5)
		check(car.speed < -0.5, "%s: electric, and backs up in reverse (%.1f m/s)" % [id, car.speed])
	else:
		for place: int in [1, 2, 3, 4, 5, 6, -1, 0]:
			said.clear()
			await _move(place)
			var want := place if place <= gears else 0
			check(car.gear == want, "%s: place %d gives gear %d (%d)" % [id, place, want, car.gear])
			if place > gears:
				check(not said.is_empty() and "%d gears" % gears in said[-1], id + ": and says why there is none")
		if int(car.spec.get("ranges", 1)) == 2:
			await _ranges(id)
	w.shifter_gear = 0
	# Reverse is not for the open road.
	if not electric:
		Settings.put_base("drive/gearbox", "manual")
		await _stand()
		w.shifter_gear = 1
		await wait(0.5)
		w.throttle = 1.0
		for i in 1200:
			await get_tree().physics_frame
			if car.speed > 2.3:
				break
		check(car.speed > 2.2, "%s: pulls away in first without the clutch (%.1f m/s)" % [id, car.speed])
		w.throttle = 0.0
		w.shifter_gear = -1
		await wait(0.4)
		check(car.gear >= 0 and car.speed > 0.0, id + ": reverse is refused while it rolls on")
		w.shifter_gear = 0
	# Paddles, one after the other.
	Settings.put_base("wheel/has_shifter", "no")
	Settings.put_base("drive/gearbox", "manual")
	await _stand()
	if not electric:
		var before := car.gear
		await _press(4)
		await wait(0.9)
		check(car.gear == before + 1, "%s: the right paddle goes up one (%d to %d)" % [id, before, car.gear])
		await _press(5)
		await wait(0.9)
		check(car.gear == before, "%s: the left paddle goes down one (%d)" % [id, car.gear])
	Settings.put_base("drive/gearbox", "auto")
	await _stand()
	w.throttle = 0.8
	await wait(3.0)
	check(car.speed > 1.5, "%s: the automatic drives off (%.1f m/s)" % [id, car.speed])
	await _stand()


func _ranges(id: String) -> void:
	await _move(2)
	check(car.gear == 2 and driver.gear_label() == "2L", "%s: second, low range (%s)" % [id, driver.gear_label()])
	w.clutch = 0.0
	await wait(0.2)
	await _press(4)
	check(car.gear == 2 and driver.range_text() == "HIGH RANGE NEXT", "%s: a paddle only chooses the high range (%s)" % [id, driver.range_text()])
	w.clutch = 1.0
	await wait(0.7)
	check(car.gear == 8 and driver.gear_label() == "2H", "%s: the clutch goes down and it is second, high range (%d, %s)" % [id, car.gear, driver.gear_label()])
	for place: int in [1, 2, 3, 4, 5, 6]:
		await _move(place)
		check(car.gear == place + 6, "%s: high range, place %d is gear %d (%d)" % [id, place, place + 6, car.gear])
	await _press(5)
	await wait(0.5)
	await _move(1)
	check(car.gear == 1, "%s: back in the low range (%d)" % [id, car.gear])
	# The key and the button do the same.
	Controls.action.emit("range")
	await _move(0)
	check(driver.high_range, id + ": the key changes range too")
	Controls.action.emit("range")
	await _move(1)
	check(not driver.high_range and car.gear == 1, id + ": and back")


## Without a lever the range key, Shift, is only ever touched by accident: nothing is said and nothing changes.
func _shift_key(id: String) -> void:
	Settings.put("controls/level", "keyboard")
	Settings.put_base("drive/gearbox", "auto")
	driver.apply_settings()
	await _stand()
	said.clear()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SHIFT
	key.keycode = KEY_SHIFT
	key.pressed = true
	get_viewport().push_input(key)
	await wait(0.2)
	check(Controls.level == Controls.Level.KEYBOARD and said.is_empty() and not driver.low_range and not driver.range_wanted, "%s: Shift alone says and does nothing on keys (%s)" % [id, said])
	key = InputEventKey.new()
	key.physical_keycode = KEY_L
	key.keycode = KEY_L
	key.meta_pressed = true
	key.pressed = true
	var heard: Array[String] = []
	var hear := func(what: String) -> void: heard.append(what)
	Controls.action.connect(hear)
	get_viewport().push_input(key)
	await wait(0.05)
	Controls.action.disconnect(hear)
	check(heard.is_empty(), "%s: a shortcut of the system is not for the car (%s)" % [id, heard])
	Settings.put("controls/level", "auto")
