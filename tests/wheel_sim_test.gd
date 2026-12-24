extends Node
## Checks all three control levels using the simulated wheel, with no hardware:
##  1. keyboard: the car can be driven and steered with keys alone
##  2. wheel and pedals: pedals and rim work, force feedback centres the rim
##     the right way round, the soft lock holds, forces stop when driving stops
##  3. wheel, pedals and shifter: H-pattern gear changes with the clutch,
##     grinding without it, stalling and restarting
##   godot --headless --fixed-fps 30 --path . res://tests/wheel_sim_test.tscn

var failures := 0
var session: DriveSession
var controls: Node
var settings: Node


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func wait(seconds: float) -> void:
	for i in int(seconds * 120.0):
		await get_tree().physics_frame


func fresh(vehicle_id: String) -> Vehicle:
	if session != null:
		session.queue_free()
		await get_tree().physics_frame
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "track", "vehicle": vehicle_id})
	await wait(1.5)
	return session.vehicle


func _run() -> void:
	await get_tree().process_frame
	controls = Controls
	settings = Settings
	settings.put("controls/level", "auto")
	settings.put("drive/gearbox", "auto")
	settings.put("wheel/has_shifter", "auto")
	settings.put("wheel/ffb_invert", false)

	print("Level 1: keyboard")
	controls.use_simulated_wheel(false)
	var v: Vehicle = await fresh("hatchback")
	check(controls.level == 0, "starts on keyboard controls with no wheel")
	controls.script_input = {"throttle": 1.0}
	await wait(5.0)
	check(v.speed_kmh() > 50.0, "accelerates with the throttle key (%.0f km/h)" % v.speed_kmh())
	controls.script_input = {"throttle": 0.4, "steer": 1.0}
	await wait(3.0)
	var heading := v.global_transform.basis.get_euler().y
	check(heading < -0.5, "turns right with the steer key (heading %.2f)" % heading)
	check(v.global_transform.basis.y.y > 0.9, "stays on its wheels at full key steering")
	controls.script_input = {"brake": 1.0}
	var slowest := 999.0
	for i in 600:
		await get_tree().physics_frame
		slowest = minf(slowest, v.speed_kmh())
		if session.driver.reversing:
			break
	check(slowest < 1.0, "stops with the brake key")
	await wait(1.0)
	check(session.driver.reversing, "holding brake at a standstill selects reverse")
	await wait(2.5)
	check(v.speed < -1.0, "reverses (%.1f m/s)" % v.speed)
	controls.script_input = {}

	print("Level 2: wheel and pedals")
	controls.use_simulated_wheel(true)
	var w: SimWheel = controls.sim_wheel
	v = await fresh("coupe")
	check(controls.level == 2, "switches to wheel controls when a wheel appears")
	# The car may hold itself on the brake at a standstill (hill hold), so the pedal itself is read.
	check(absf(v.in_throttle) < 0.01 and controls.brake < 0.01, "pedals at rest read as released")
	w.throttle = 1.0
	w.hands_grip = 1.0
	await wait(6.0)
	check(v.speed_kmh() > 80.0, "accelerator pedal works (%.0f km/h)" % v.speed_kmh())
	w.throttle = 0.35
	w.hands_target_deg = 60.0
	await wait(2.0)
	check(w.angle_deg > 40.0, "hands can turn the rim against the force (%.0f deg)" % w.angle_deg)
	check(v.in_steer > 0.08, "rim angle steers the car (%.2f)" % v.in_steer)
	check(session.driver.ffb.force < -0.05, "in a right turn the force pushes left, back to centre (%.2f)" % session.driver.ffb.force)
	var yaw: float = v.out[Vehicle.O_YAW]
	check(yaw < -0.05, "the car turns right (yaw %.2f)" % yaw)
	# Let go: the rim should come back towards the centre by itself.
	w.hands_grip = 0.0
	for i in 15:
		await wait(0.1)
		if OS.get_cmdline_user_args().has("--trace"):
			print("    t=%.1f rim=%6.1f force=%5.2f align=%5.2f yaw=%5.2f kmh=%5.1f steerT=%6.1f" % [(i + 1) * 0.1, w.angle_deg, session.driver.ffb.force, session.driver.ffb.parts["align"], v.out[Vehicle.O_YAW], v.speed_kmh(), v.steer_torque])
	check(absf(w.angle_deg) < 25.0, "hands off: the rim self-centres (%.0f deg)" % w.angle_deg)
	await wait(2.0)
	check(absf(v.out[Vehicle.O_YAW]) < 0.08, "hands off: the car straightens up (yaw %.3f)" % v.out[Vehicle.O_YAW])
	check(v.global_transform.basis.y.y > 0.95, "hands off: no oscillation or spin")
	# Soft lock.
	w.throttle = 0.0
	w.brake = 0.6
	await wait(4.0)
	w.brake = 0.0
	w.hands_grip = 0.25
	w.hands_target_deg = 450.0
	await wait(2.5)
	var half_lock: float = float(v.spec["lock_to_lock_deg"]) * 0.5
	check(w.angle_deg < half_lock + 40.0, "soft lock resists past the car's steering limit (%.0f of %.0f deg)" % [w.angle_deg, half_lock])
	w.hands_target_deg = 0.0
	w.hands_grip = 1.0
	await wait(1.0)
	# Paddles pick reverse and drive at a standstill.
	w.press(5, true)
	await wait(0.1)
	w.press(5, false)
	await wait(0.2)
	check(session.driver.reversing, "left paddle at a standstill selects reverse")
	w.press(4, true)
	await wait(0.1)
	w.press(4, false)
	await wait(0.2)
	check(not session.driver.reversing, "right paddle selects drive again")
	# Forces stop when driving stops.
	session.driver.active = false
	await wait(0.3)
	check(absf(w.ffb_force) < 0.001, "force drops to zero when driving is paused")
	session.driver.active = true
	check(w.ffb_peak <= 1.0, "force never exceeded the limit (peak %.2f)" % w.ffb_peak)

	print("Level 3: wheel, pedals and H-shifter")
	settings.put("drive/gearbox", "manual_clutch")
	settings.put("drive/allow_stall", true)
	v = await fresh("coupe")
	w.hands_target_deg = 0.0
	w.shifter_gear = 1
	w.clutch = 1.0
	await wait(0.3)
	check(controls.level == 3, "moving the lever switches to shifter controls")
	check(v.gear == 1, "first gear selected with the clutch down")
	w.throttle = 0.45
	await wait(0.5)
	for i in 120:
		w.clutch = 1.0 - (i + 1) / 120.0
		await get_tree().physics_frame
	await wait(2.5)
	check(v.speed_kmh() > 15.0, "pulls away as the clutch comes up (%.0f km/h)" % v.speed_kmh())
	check(v.out[Vehicle.O_STALLED] < 0.5, "does not stall with a normal start")
	w.throttle = 0.0
	w.clutch = 1.0
	await wait(0.15)
	w.shifter_gear = 0
	await wait(0.1)
	w.shifter_gear = 2
	await wait(0.15)
	w.clutch = 0.0
	w.throttle = 0.8
	await wait(3.0)
	check(v.gear == 2, "second gear through the gate")
	check(v.speed_kmh() > 40.0, "keeps accelerating in second (%.0f km/h)" % v.speed_kmh())
	# Change without the clutch at mismatched speeds: should grind and fall into neutral.
	w.throttle = 0.0
	w.shifter_gear = 0
	await wait(0.4)
	w.throttle = 1.0
	await wait(0.6)
	var ground := [false]
	v.gear_ground.connect(func() -> void: ground[0] = true)
	w.shifter_gear = 5
	await wait(0.3)
	check(ground[0] and v.gear == 0, "forcing a gear without the clutch grinds and stays in neutral")
	w.throttle = 0.0
	w.shifter_gear = 0
	# Stop in gear with the clutch up: the engine should stall, then restart with the clutch.
	w.clutch = 1.0
	await wait(0.2)
	w.shifter_gear = 3
	await wait(0.2)
	w.clutch = 0.0
	w.brake = 1.0
	await wait(6.0)
	check(v.out[Vehicle.O_STALLED] > 0.5, "braking to a stop in gear with the clutch up stalls the engine")
	w.brake = 0.0
	w.clutch = 1.0
	await wait(0.5)
	check(v.out[Vehicle.O_STALLED] < 0.5, "pressing the clutch restarts it")
	w.shifter_gear = -1
	await wait(0.3)
	check(v.gear == -1, "reverse gate selects reverse")
	# Automatic gearbox with a shifter fitted: the lever only picks direction.
	settings.put("drive/gearbox", "auto")
	v = await fresh("pickup")
	w.clutch = 0.0
	w.brake = 0.0
	w.shifter_gear = -1
	await wait(0.4)
	w.throttle = 0.5
	await wait(2.5)
	check(v.speed < -1.0, "automatic gearbox: reverse gate backs the car up")
	w.throttle = 0.0
	w.shifter_gear = 0
	# Unplugging mid-drive falls back to the keyboard.
	w.connected = false
	await wait(0.3)
	check(controls.level == 0, "unplugging the wheel falls back to keyboard controls")
	controls.sim_wheel = null

	settings.put("drive/gearbox", "auto")
	settings.put("drive/allow_stall", false)
	settings.put("wheel/has_shifter", "auto")
	print("WHEEL TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
