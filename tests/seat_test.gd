extends Node
## Checks that every camera stays with the car however unevenly the pictures come: at 50, 130 and 250 km/h, held to
## 30 to 144 pictures a second, with frames held up for as long as 160 ms, and when the origin of the world moves.
## The driver's eye must stay within 0.10 m of its place at the seat, the movement of the head included; the bonnet,
## the bumper and the mirrors' camera must not move in the car at all, and the views from outside must not jump.
## Also that nothing in a vehicle that a script moves in every frame is smoothed again by the
## engine, and that a picture of a covered window, which is drawn on demand, shows the camera and the car of the same
## frame.
##   tools/godot_run.sh 150 --headless res://tests/seat_test.tscn -- [--vehicle=coupe,lorry] [--csv=file]
##   tools/godot_run.sh 100 --windowed res://tests/seat_test.tscn -- --world=70 --x=3000 --z=-3000   autodrive in the country
## Never with --fixed-fps: the frames have to be as uneven as on a real, busy computer.

const MOST := 0.10
const PLACE := Vector3(1100.0, 0.05, 1300.0)
const THOROUGH := ["coupe", "bus", "lorry"] # at every speed and pace; the others once
## Pictures a second to hold to (0: as many as there can be), then the longest a frame is held up, in milliseconds,
## and how many frames in a hundred are.
const PACES := [[30, 0, 0], [60, 0, 0], [120, 0, 0], [144, 0, 0], [60, 40, 25], [120, 30, 40], [0, 160, 30]]
const VIEWS := ["chase", "far", "bonnet", "cockpit", "bumper", "orbit"]
## The furthest each view may move in the car from one frame to the next, in a straight line, metres. The two that
## follow at a distance glide by up to 0.16 m in a long frame; a tick behind the car they would be 0.3 m off at 130 km/h.
const STEP := {"chase": 0.25, "far": 0.25, "bonnet": 0.002, "cockpit": 0.03, "bumper": 0.002, "orbit": 0.02}

var failures := 0
var session: DriveSession
var rigs: Array[CameraRig] = []
var speed := 0.0
var watching := false
var pace: Array = PACES[0]
var rng := RandomNumberGenerator.new()
var worst := {}
var _ticks := 0
var _was := Transform3D() # the car at the last two physics ticks, by the test's own book
var _now := Transform3D()
var _before: Array[Vector3] = [] # where each camera was in the car in the last frame
var _last_eye := Vector3.ZERO # the cockpit camera and the car when the last frame was complete
var _last_car := Transform3D()
var _frame := 0
var _move_by := Vector3.ZERO # the origin is to move by this much at the next tick
var _csv: FileAccess
var _label := ""


func _ready() -> void:
	process_priority = 100000 # after every camera
	rng.seed = 5
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _physics_process(_dt: float) -> void:
	if session == null or session.vehicle == null:
		return
	var v := session.vehicle
	_ticks += 1
	_was = _now
	_now = v.global_transform
	if speed > 0.0:
		for b: RigidBody3D in [v, v.trailer]:
			if b != null:
				var ahead := -b.global_transform.basis.z
				b.linear_velocity = Vector3(ahead.x, 0.0, ahead.z).normalized() * speed + Vector3.UP * b.linear_velocity.y
	if _move_by != Vector3.ZERO:
		_move_origin(_move_by)
		_move_by = Vector3.ZERO


func _seat() -> Vector3:
	return (session.vehicle.spec["seat"] as Vector3) + Vector3(0.0, 0.03, 0.04)


func _worst(key: String, value: float) -> void:
	worst[key] = maxf(worst.get(key, 0.0), value)


## At the end of a frame, when every camera has its place.
func _process(_dt: float) -> void:
	if not watching:
		_ticks = 0
		return
	var v := session.vehicle
	var frac := Engine.get_physics_interpolation_fraction()
	var car := v.get_global_transform_interpolated()
	var into := car.affine_inverse()
	var eye := into * session.rig.camera.global_position - _seat()
	_worst("eye", eye.length())
	_worst("car", _was.interpolate_with(_now, frac).origin.distance_to(car.origin)) # the engine's place for the car against the test's
	_worst("ticks", _ticks)
	_frame += 1
	var middle := car.origin
	if v.trailer != null:
		middle = middle.lerp(v.trailer.get_global_transform_interpolated().origin, 0.5)
	for i in rigs.size():
		var at := into * rigs[i].camera.global_position
		if i == CameraRig.ORBIT:
			at = rigs[i].camera.global_position - middle
		if i < _before.size():
			_worst(VIEWS[i], at.distance_to(_before[i]))
			_before[i] = at
		else:
			_before.append(at)
	for m: Mirrors in session.visual.find_children("*", "Mirrors", false, false):
		if m._view.render_target_update_mode == SubViewport.UPDATE_ONCE:
			var back := into * m._cam.global_position
			_worst("mirrors", back.distance_to(Vector3(0.0, float(v.spec["height"]) * 0.62, float(v.spec["length"]) * 0.5 + 0.05)))
	if _csv != null:
		_csv.store_line("%s,%d,%.4f,%.4f,%.4f,%.4f,%.4f" % [_label, _ticks, frac, get_process_delta_time(), eye.x, eye.y, eye.z])
	_ticks = 0
	if _frame == 4:
		Director.picture_ready(get_tree(), 1, true)
	_last_eye = session.rig.camera.global_position
	_last_car = car
	if float(pace[2]) > 0.0 and rng.randf() * 100.0 < float(pace[2]):
		OS.delay_usec(int(rng.randf() * float(pace[1]) * 1000.0))


## The graphics side is about to draw. The engine hands it the car's place for a frame before the scripts run, and
## the camera's when they are done: between the two it still has the last frame's camera.
func _drawing() -> void:
	if not watching or _frame < 4:
		return
	var car := _last_car if Engine.is_in_physics_frame() else session.vehicle.get_global_transform_interpolated()
	_worst("picture", (car.affine_inverse() * _last_eye - _seat()).length())


func _run() -> void:
	Settings.put("drive/camera", CameraRig.COCKPIT)
	if Args.has("csv"):
		_csv = FileAccess.open(Args.text("csv"), FileAccess.WRITE)
		_csv.store_line("case,ticks,fraction,dt,eye_x,eye_y,eye_z")
	RenderingServer.frame_pre_draw.connect(_drawing)
	session = DriveSession.new()
	add_child(session)
	if Args.has("world"):
		await _country()
	else:
		session.start({"scene": "track", "vehicle": THOROUGH[0]})
		for i in VIEWS.size():
			var r := CameraRig.new()
			session.add_child(r)
			r.mode = i
			rigs.append(r)
		session.rig.camera.make_current()
		for id: String in Args.text("vehicle", ",".join(VehicleSpecs.ORDER)).split(","):
			await _vehicle(id)
	print("SEAT TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(0 if failures == 0 else 1)


func _vehicle(id: String) -> void:
	if session.vehicle.spec_id != id:
		session.spawn_vehicle(id, Transform3D(Basis.IDENTITY, PLACE))
	if id == "lorry":
		session.add_trailer("box", 1.0)
	for i in rigs.size():
		rigs[i].mode = i # spawning reads the vehicle's own settings, the camera among them
		rigs[i].attach(session.vehicle)
	if id in THOROUGH:
		for kmh: float in [50.0, 130.0, 250.0]:
			for p: Array in PACES:
				await _drive(id, kmh, p)
	await _drive(id, 130.0, PACES[-1], true)
	await _everything(id)


## Moves all that can move in a vehicle: nothing that a script moves in every frame may be smoothed again by the engine.
func _everything(id: String) -> void:
	var v := session.vehicle
	var watch := SmoothWatch.new(session)
	add_child(watch)
	Engine.max_fps = 60
	speed = 0.0
	v.place(Transform3D(Basis.IDENTITY, PLACE))
	session.rig.camera.make_current()
	session.rig.mode = CameraRig.COCKPIT
	session.wiper_mode = 2
	session.visual.doors.open_all()
	Settings.put("drive/gearbox", "manual")
	session.driver.apply_settings()
	Controls.script_input = {"throttle": 0.6, "brake": 0.0, "steer": 1.0}
	await get_tree().create_timer(0.25).timeout
	Controls.action.emit("shift_up")
	await get_tree().create_timer(0.25).timeout
	session.rig.mode = 0 # from outside the driver has a head
	Controls.script_input = {"throttle": 0.0, "brake": 1.0, "steer": -1.0}
	await get_tree().create_timer(0.25).timeout
	if v.trailer != null:
		v.place(Transform3D(Basis.IDENTITY, PLACE))
		await get_tree().physics_frame
		await get_tree().physics_frame
		check(v.unhitch(), id + ": unhitched")
		await get_tree().create_timer(0.25).timeout
	Controls.script_input = {}
	Settings.put("drive/gearbox", "auto")
	session.rig.mode = CameraRig.COCKPIT
	watch.queue_free()
	var names := " ".join(watch.moved.keys())
	for part: String in ["wiper_", "steering_rim", "driver_torso", "driver_head", "gear_lever", "door_"]:
		var has := not session.visual.find_children(part + "*", "", true, false).is_empty() and (part != "door_" or not session.visual.doors.names().is_empty())
		if has and not names.contains(part):
			check(false, "%s: %s was to move, and did not" % [id, part])
	check(watch.found.is_empty(), "%s: nothing is smoothed twice, of %d things that move in every frame%s" % [id, watch.moved.size(), "" if watch.found.is_empty() else ": " + ", ".join(watch.found.keys())])


func _drive(id: String, kmh: float, p: Array, moving_origin: bool = false) -> void:
	var v := session.vehicle
	pace = p
	Engine.max_fps = p[0]
	speed = 0.0
	v.place(Transform3D(Basis.IDENTITY, PLACE))
	speed = kmh / 3.6
	for i in 60:
		await get_tree().physics_frame
	for r: CameraRig in rigs + [session.rig]:
		r.snap()
	await get_tree().process_frame
	await get_tree().process_frame
	worst = {}
	_before.clear()
	_frame = 0
	_label = "%s, %.0f km/h, %s%s" % [id, kmh, "%d pictures a second" % p[0] if p[0] > 0 else "free", ", up to %d ms held up" % p[1] if p[1] > 0 else ""]
	watching = true
	await get_tree().create_timer(0.35).timeout
	if moving_origin:
		_label += ", origin moved"
		_move_by = Vector3(-40.0, 0.0, 60.0)
		await get_tree().create_timer(0.35).timeout
	while _frame < 8: # a slow computer may need longer
		await get_tree().process_frame
	watching = false
	_judge()


## The world's own way of moving everything, on the flat ground of the track. Like the drive, on a physics tick.
func _move_origin(by: Vector3) -> void:
	var w := World.new()
	w.player = session.vehicle
	w.shifted.append(func(d: Vector3) -> void: Trailer.shift_all(get_tree(), d))
	w._shift_pending = by
	w._apply_shift()
	w.free()
	_now = session.vehicle.global_transform
	_was = _now # drawn from here, not from where it was


func _judge(steady := true) -> void:
	var ok: bool = _frame >= 4 and worst["eye"] < MOST and worst.get("picture", 1.0 if steady else 0.0) < MOST and worst.get("mirrors", 0.0) < 0.002
	if steady:
		ok = ok and worst["car"] < 0.002
		for k: String in STEP:
			ok = ok and worst[k] < STEP[k]
	var told := PackedStringArray()
	for k: String in worst:
		told.append("%s %s" % [k, str(worst[k]) if k == "ticks" else "%.3f" % worst[k]])
	check(ok, "%s: %s, %d frames" % [_label, ", ".join(told), _frame])


## Autodrive in the open country, a line every second.
func _country() -> void:
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe")})
	pace = [0, Args.number("hold", 0.0), Args.number("often", 0.0)]
	await get_tree().create_timer(2.0).timeout
	session.driver.set_autodrive(true)
	for i in int(Args.number("world", 60.0)):
		worst = {}
		_frame = 0
		watching = true
		await get_tree().create_timer(1.0).timeout
		watching = false
		_label = "%d s, %.0f km/h, origin moved %d times" % [i, session.vehicle.speed_kmh(), session.world.shifts]
		_judge(false)
