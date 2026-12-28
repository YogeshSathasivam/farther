class_name HandsTest
extends Node3D
## The steering wheel and the driver's hands, in every vehicle: the wheel is found and turns the right way by
## the right angle, a hand that holds is on the rim, at least one always holds, and nothing ever jumps,
## however the wheel is turned.
## The same must hold whatever the gearing of the steering, so one vehicle with a small wheel, one with a middling
## and one with a large one are also tried from 180 to 2520 degrees lock to lock: some real steering wheels go that far.
##   godot --headless --fixed-fps 60 --path . res://tests/hands_test.tscn [-- --vehicle=coupe --loud]
##   ... -- --ratios=coupe,truck [--from=180 --to=2520 --by=10]     only the gearings, in these vehicles

const STEP := 1.0 / 120.0

var failures := 0
var loud := false


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok or loud:
		print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	loud = Args.has("loud")
	var only := Args.text("vehicle", "")
	var ratios := Args.text("ratios", "")
	if ratios == "":
		for id: String in VehicleSpecs.ORDER:
			if only == "" or only == id:
				await _vehicle(id)
	if only == "":
		await _ratios(ratios.split(",") if ratios not in ["", "all"] else PackedStringArray(VehicleSpecs.ORDER if ratios == "all" else _three_rims()))
	if loud:
		print("%.0f seconds" % (Time.get_ticks_msec() / 1000.0))
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(0 if failures == 0 else 1)


func _vehicle(id: String) -> void:
	var car := Vehicle.new()
	add_child(car)
	car.setup(id)
	car.freeze = true
	car.set_physics_process(false)
	var visual := VehicleVisual.new()
	visual.is_player = true
	car.add_child(visual)
	visual.setup(car)
	await get_tree().process_frame
	check(visual.steering_wheel != null, id + ": the steering wheel is found")
	check(visual.driver != null, id + ": there is a driver")
	if visual.steering_wheel == null or visual.driver == null:
		car.queue_free()
		return
	await _turns(id, car, visual)
	var d := visual.driver
	d.seen = DriverArms.Seen.OWN_EYES
	visual.set_process(false)
	var lock := float(car.spec["lock_to_lock_deg"])
	_holds(id, d)
	_steady(id, d, lock)
	_seldom(id, _storms(id, d, lock))
	_gears(id, car, d)
	car.queue_free()
	await get_tree().process_frame


## Through the game's own path: steer, and look at the wheel.
func _turns(id: String, car: Vehicle, visual: VehicleVisual) -> void:
	var half := deg_to_rad(PlayerDriver.lock_degrees(car.spec)) * 0.5
	var top := visual.steering_wheel.get_parent() as Node3D
	for steer: float in [0.0, 0.25, 1.0, -0.6]:
		car.in_steer = steer
		for i in 60:
			await get_tree().process_frame
		var turned := visual.steering_wheel.rotation.z
		check(absf(angle_difference(turned, -steer * half)) < 0.002, "%s: steering %.2f turns the wheel %.0f degrees (it is at %.1f)" % [id, steer, rad_to_deg(steer * half), rad_to_deg(-turned)])
	car.in_steer = 0.1
	for i in 30:
		await get_tree().process_frame
	# To the right means clockwise for the driver: what was at the top moves to the right.
	var up := top.transform.basis * visual.steering_wheel.transform.basis * Vector3.UP
	check(up.x > 0.05, id + ": the wheel turns the right way")
	check(top.transform.basis.z.z > 0.5 and top.transform.basis.z.y > 0.05, id + ": its axis runs along the column")
	car.in_steer = 0.0
	for i in 30:
		await get_tree().process_frame


## Distance from the palm's hold to the middle of the rim.
func _off_rim(d: DriverArms, a: DriverArms.Arm) -> float:
	var p := Transform3D(Basis(Vector3.BACK, d.plan.wheel), Vector3.ZERO) * (d.wheel.affine_inverse() * a.held.origin)
	return p.distance_to(d.rim.point(atan2(p.x, p.y)))


func _holds(id: String, d: DriverArms) -> void:
	d.settle(0.0)
	for a in d.arms:
		var at := rad_to_deg(a.hand.at) * a.side
		check(at > 60.0 and at < 92.0, "%s: hand rests at about three o'clock (%.0f degrees from the top)" % [id, at])
		check(_off_rim(d, a) < 0.006, "%s: hand is on the rim, %.1f mm off" % [id, _off_rim(d, a) * 1000.0])
	# A quarter turn moves the hands with the rim; a whole turn has them back at home.
	var angle := 0.0
	while angle < TAU:
		angle += STEP * 6.0
		d.follow(angle, STEP)
		if angle < 1.1:
			for a in d.arms:
				check(absf(a.hand.at - a.side * d.plan.home - angle) < 0.01, "%s: hand goes with the rim at %.0f degrees" % [id, rad_to_deg(angle)])
	for i in 300:
		d.follow(angle, STEP)
	for a in d.arms:
		check(absf(a.hand.at - a.side * d.plan.home) < 0.55, "%s: hands settle after a full turn (%.0f)" % [id, rad_to_deg(a.hand.at)])


## Turning as a driver does, from lock to lock at several speeds.
func _steady(id: String, d: DriverArms, lock: float) -> void:
	var half := deg_to_rad(lock) * 0.5
	var track := Track.new(self, d)
	for rate: float in [1.5, 3.0, 5.0, 8.0]:
		d.settle(0.0)
		track.start(0.0)
		for goal: float in [half, -half, 0.0]:
			while absf(goal - track.angle) > 0.001:
				track.to(move_toward(track.angle, goal, STEP * rate))
			for i in 90:
				track.to(goal)
	track.judge(id + " steady", {"off": 0.010, "step": 0.048, "turn": 0.27, "elbow": 0.070, "finger": 0.20, "stretch": 0.155, "through": 0.009, "near": 0.012})
	check(track.regrips > 20 or lock < 500.0, "%s: the hands change grip (%d times)" % [id, track.regrips])


## Wild steering of every speed, and the limits nothing may pass even then.
func _storms(id: String, d: DriverArms, lock: float, seconds := 60) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	d.settle(0.0)
	var track := Track.new(self, d)
	track.start(0.0)
	var speed := 0.0
	var goal := 0.0
	var hurry := 5.0
	var half := deg_to_rad(lock) * 0.5
	for i in 120 * seconds:
		if i % 90 == 0:
			goal = rng.randf_range(-half, half) if rng.randf() < 0.75 else 0.0
			hurry = [2.0, 6.0, 12.0, 22.0][rng.randi() % 4]
		speed = move_toward(speed, clampf((goal - track.angle) * 8.0, -hurry, hurry), STEP * 160.0)
		track.to(track.angle + speed * STEP)
	track.judge(id + " wild", {"off": 0.015, "step": 0.060, "turn": 0.32, "elbow": 0.080, "finger": 0.26, "stretch": 0.16, "through": 0.012, "near": 0.0})
	return track.touching


## The vehicles with the smallest, the middling and the largest steering wheel.
func _three_rims() -> Array:
	var all: Array = VehicleSpecs.ORDER.duplicate()
	var size := {}
	for id: String in all:
		var visual := _dressed(id)
		size[id] = visual.driver.rim.size
		visual.free()
	all.sort_custom(func(a: String, b: String) -> bool: return size[a] < size[b])
	return [all[0], all[all.size() / 2], all[-1]]


func _dressed(id: String) -> VehicleVisual:
	var visual := VehicleVisual.new()
	visual.is_player = true
	add_child(visual)
	visual.dress(id, VehicleSpecs.get_spec(id), Color.WHITE, VehicleOptions.DEFAULTS.duplicate())
	return visual


## Where in a turn the hands change over depends on how far the wheel goes, so try every gearing.
func _ratios(ids: PackedStringArray) -> void:
	for id in ids:
		var visual := _dressed(id)
		var d := visual.driver
		d.seen = DriverArms.Seen.OWN_EYES
		visual.set_process(false)
		var lock := Args.number("from", 180.0)
		var touching := 0.0
		var tried := 0
		while lock <= Args.number("to", 2520.0):
			var name_ := "%s (rim %.0f mm) at %.0f degrees" % [id, d.rim.size * 1000.0, lock]
			_steady(name_, d, lock)
			touching += _storms(name_, d, lock, 6)
			tried += 1
			lock += Args.number("by", 117.0)
		_seldom("%s at %d gearings" % [id, tried], touching / tried)
		visual.free()
		await get_tree().process_frame


func _seldom(id: String, touching: float) -> void:
	check(touching < 0.04, "%s wild: arms seldom touch (%.1f%% of the time)" % [id, touching * 100.0])


## Follows the arms and keeps the worst of everything.
class Track:
	var test: Node
	var d: DriverArms
	var angle := 0.0
	var worst := {}
	var notes := {}
	var free := 0
	var regrips := 0
	var touching := 0.0
	var _steps := 0
	var _close := 0
	var _was_moving := false
	var _hand: Array[Transform3D] = []
	var _elbow: Array[Vector3] = []
	var _curl: Array[float] = []

	func _init(owner: Node, driver: DriverArms) -> void:
		test = owner
		d = driver

	func start(from: float) -> void:
		angle = from
		_hand.clear()
		_elbow.clear()
		_curl.clear()
		for a in d.arms:
			_hand.append(a.held)
			_elbow.append(a.elbow)
			_curl.append(a.curl)

	func _note(key: String, value: float) -> void:
		if value > float(worst.get(key, -9.0)):
			worst[key] = value
			notes[key] = "%s %.4f at step %d, angle %.0f, rate %.1f: %s | %s" % [key, value, _steps, rad_to_deg(angle), d.plan.rate, test._say(d.arms[0]), test._say(d.arms[1])]

	func to(next: float) -> void:
		var moved := absf(next - angle)
		angle = next
		d.follow(angle, STEP)
		_steps += 1
		var holding := 0
		for k in d.arms.size():
			var a := d.arms[k]
			# How much further than the rim itself each part moved.
			var with_rim := moved * d.rim.size
			_note("step", a.held.origin.distance_to(_hand[k].origin) - with_rim)
			_note("turn", a.held.basis.get_rotation_quaternion().angle_to(_hand[k].basis.get_rotation_quaternion()) - moved)
			_note("elbow", a.elbow.distance_to(_elbow[k]) - with_rim)
			_note("finger", absf(a.curl - _curl[k]))
			_hand[k] = a.held
			_elbow[k] = a.elbow
			_curl[k] = a.curl
			if not a.hand.moving:
				holding += 1
				_note("off", test._off_rim(d, a))
			_note("stretch", a.shoulder.distance_to(d._neck + DriverArms.SHOULDER * Vector3(a.side, 1.0, 1.0)))
			_note("through", test._through_rim(d, a))
		var gap := HandsTest._between(d.arms[0].elbow, d.arms[0].wrist, d.arms[1].elbow, d.arms[1].wrist)
		_note("near", -gap)
		if gap < 0.050:
			_close += 1
		touching = float(_close) / _steps
		if holding == 0:
			free += 1
		var moving := d.plan.right.moving or d.plan.left.moving
		if moving and not _was_moving:
			regrips += 1
		_was_moving = moving

	func judge(id: String, limits: Dictionary) -> void:
		if test.loud:
			print(id, " { regrips ", regrips, ", arms touching %.2f%% of the time" % (touching * 100.0))
			for key: String in notes:
				print("    ", notes[key])
		test.check(free == 0, "%s: a hand always holds (%d steps without)" % [id, free])
		const SAY := {"off": "a holding hand is on the rim", "step": "hands never jump", "turn": "hands never snap round", "elbow": "elbows never jump",
			"finger": "fingers never snap", "stretch": "the shoulders stay in place", "through": "no finger goes through the rim", "near": "forearms keep apart"}
		for key: String in SAY:
			var limit: float = limits[key]
			var ok: bool = -worst[key] >= limit if key == "near" else worst[key] < limit
			test.check(ok, "%s: %s (%.3f, limit %.3f)" % [id, SAY[key], absf(worst[key]), limit])


func _say(a: DriverArms.Arm) -> String:
	var h := a.hand
	return "%s at %.0f %s s %.2f %.0f->%.0f %s lift %.2f raised %.2f time %.2f" % ["R" if a.side > 0.0 else "L", rad_to_deg(h.at), "move" if h.moving else "hold", h.s, rad_to_deg(h.from), rad_to_deg(h.to), "over" if h.over else "under", h.lift, a.raised, h.time]


## How deep any finger bone is inside the rim, beyond the thickness of the finger.
func _through_rim(d: DriverArms, a: DriverArms.Arm) -> float:
	var deep := 0.0
	var to_wheel := Transform3D(Basis(Vector3.BACK, d.plan.wheel), Vector3.ZERO) * d.wheel.affine_inverse()
	for b in a.fingers:
		var p := to_wheel * d.bones.get_bone_global_pose(b).origin
		var angle := atan2(p.x, p.y)
		deep = maxf(deep, RimShape.value(d.rim.thick, angle) + 0.007 - p.distance_to(d.rim.point(angle)))
	return deep


static func _between(a: Vector3, b: Vector3, c: Vector3, e: Vector3) -> float:
	var q := Geometry3D.get_closest_points_between_segments(a, b, c, e)
	return q[0].distance_to(q[1])


## A gear change by hand: the hand gets there and back, and the other stays.
func _gears(id: String, car: Vehicle, d: DriverArms) -> void:
	if d.lever == null:
		return
	d.settle(0.0)
	d.by_hand = true
	car.gear = 1
	d.follow(0.0, STEP)
	var arm := d._lever_arm
	check(arm.side > 0.0, id + ": the lever is on the driver's right")
	car.gear = 2
	var most := 0.0
	var near := 9.0
	var last := arm.held
	for i in 150:
		d.follow(0.0, STEP)
		most = maxf(most, arm.held.origin.distance_to(last.origin))
		last = arm.held
		var knob := d.lever.transform * Vector3(0.0, d._knob_height(), 0.0)
		near = minf(near, (arm.held * DriverArms.KNOB).distance_to(knob))
		check(_off_rim(d, d.arms[1]) < 0.01, id + ": the other hand holds the wheel while changing gear")
	check(near < 0.004, "%s: the hand reaches the gear lever (%.0f mm)" % [id, near * 1000.0])
	check(most < 0.060, "%s: and does not jump there (%.0f mm)" % [id, most * 1000.0])
	check(_off_rim(d, arm) < 0.01, id + ": and comes back to the wheel")
