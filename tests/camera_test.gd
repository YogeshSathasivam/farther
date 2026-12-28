extends Node
## Does the chase camera stay calm? Brakes hard, speeds up, drives over boards, over a kerb with one side, over a hill
## and off a ramp, and measures how far and how suddenly the picture nods, tilts and bobs, and how much of the body's
## dive on its springs can be seen.
##   tools/godot_run.sh 200 --headless --fixed-fps 60 res://tests/camera_test.tscn -- [--vehicle=coupe|all] [--table]

const RUNS := {"stop": 80.0, "gas": 20.0, "boards": 60.0, "kerb": 40.0, "hill": 70.0, "jump": 70.0}

## At 60 pictures a second: how far the picture may nod, how suddenly, and how suddenly it may bob. While the
## camera nodded with the body, the coupe had 1.8 under the brakes, 260 on the hill and 453 off the ramp.
const LIMITS := {"stop": [1.0, 20.0, 3.0], "gas": [0.8, 50.0, 3.0], "boards": [0.7, 40.0, 8.0], "kerb": [1.0, 50.0, 7.0], "hill": [10.0, 280.0, 38.0], "jump": [20.0, 430.0, 65.0]}

var failures := 0
var session: DriveSession
var chase: CameraRig
var fps := 60.0
var _things: Array[Node] = []
var _names := {} # which part of the vehicle a point belongs to
var _low_part := ""
var _part := "" # the one that went into a tyre last


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _slab(size: Vector3, at: Vector3, tilt: float = 0.0) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	session.add_child(body)
	body.global_transform = Transform3D(Basis(Vector3.RIGHT, tilt), at)
	_things.append(body)


## Builds what the run drives over, from 25 m ahead of the start. The vehicle goes towards -z.
func _build(kind: String, start: Vector3) -> void:
	for t in _things:
		t.free()
	_things.clear()
	match kind:
		"boards":
			for i in 8:
				_slab(Vector3(6.0, 0.06, 0.5), start + Vector3(0.0, -0.005, -25.0 - 9.0 * i)) # 25 mm
		"kerb":
			_slab(Vector3(3.0, 0.2, 5.0), start + Vector3(-1.5, -0.02, -30.0)) # 80 mm below the left wheels
		"hill": # 7 in 100, up and down
			for up in 2:
				var a := 0.07 * (1.0 if up == 0 else -1.0)
				_slab(Vector3(8.0, 1.0, 50.0), start + Vector3(0.0, 1.745 - 0.5, -50.0 - 49.9 * up), a)
		"jump":
			_slab(Vector3(8.0, 1.0, 10.0), start + Vector3(0.0, 0.5 - 0.5, -35.0), 0.1)


func _drive(kind: String) -> Dictionary:
	var v := session.vehicle
	var home := Vector3(1100.0, 0.05, 1300.0)
	_build(kind, Vector3(home.x, 0.0, home.z))
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	v.place(Transform3D(Basis.IDENTITY, home))
	for i in int(fps):
		await get_tree().process_frame
	var kmh: float = RUNS[kind]
	v.linear_velocity = Vector3(0.0, 0.0, -kmh / 3.6)
	chase.snap()
	var rows: Array[Vector4] = [] # pitch, tilt, height above the road's level, dive seen in the picture
	for i in int(fps * 7.0):
		var now := v.speed_kmh()
		var inp := {"throttle": clampf((kmh - now) * 0.3, 0.0, 1.0), "brake": 0.0, "steer": 0.0}
		if i > fps:
			if kind == "stop":
				inp = {"throttle": 0.0, "brake": 1.0 if now > 1.0 and i < fps * 6.0 else 0.0, "steer": 0.0}
			elif kind == "gas":
				inp["throttle"] = 1.0
		Controls.script_input = inp
		await get_tree().process_frame
		var c := chase.camera.global_transform.basis.get_euler()
		var body := (session.visual.global_transform.basis if session.visual.is_inside_tree() else v.global_transform.basis)
		rows.append(Vector4(rad_to_deg(c.x), rad_to_deg(c.z), chase.camera.global_position.y, rad_to_deg(asin(clampf(-body.z.y, -1.0, 1.0))) - rad_to_deg(c.x)))
	var out := {"nod": 0.0, "jolt": 0.0, "tilt": 0.0, "bob": 0.0, "dive": 0.0, "when": 0.0}
	var from := int(fps * 0.5)
	var least := rows[from].x
	var most := least
	for i in range(from, rows.size()):
		least = minf(least, rows[i].x)
		most = maxf(most, rows[i].x)
		out["tilt"] = maxf(out["tilt"], absf(rows[i].y))
		out["dive"] = maxf(out["dive"], absf(rows[i].w - rows[int(fps * 0.9)].w))
		var bend := (rows[i] - rows[i - 1] * 2.0 + rows[i - 2]) * fps * fps
		if absf(bend.x) > out["jolt"]:
			out["jolt"] = absf(bend.x)
			out["when"] = i / fps
		out["bob"] = maxf(out["bob"], absf(bend.z))
	out["nod"] = most - least
	return out


## A wall stands up behind the vehicle and goes away again; then the driver looks back.
func _wall(id: String) -> void:
	var v := session.vehicle
	var home := Vector3(1100.0, 0.05, 1300.0)
	_build("", home)
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0} # the brake would send it backwards
	v.place(Transform3D(Basis.IDENTITY, home))
	for i in int(fps * 1.5):
		await get_tree().process_frame
	chase.snap()
	for i in int(fps):
		await get_tree().process_frame
	var free := chase.camera.global_position.z
	var back := VehicleSpecs.body_middle(v.spec) + float(v.spec["length"]) * 0.5 + home.z
	var wall := (free + back) * 0.5
	_slab(Vector3(20.0, 16.0, 0.4), Vector3(home.x, 8.0, wall + 0.2))
	for i in int(fps * 1.5):
		await get_tree().process_frame
	var drawn := chase.camera.global_position.z
	_build("", home)
	for i in int(fps * 4.0):
		await get_tree().process_frame
	var again := chase.camera.global_position.z
	check(drawn < wall and again > free - 0.15 and again < free + 0.05, "%s: a wall %.1f m behind draws the camera in from %.1f to %.1f m, and it comes back to %.1f" % [id, wall - back, free - back, drawn - back, again - back])
	Input.action_press("look_back")
	for i in int(fps * 2.0):
		await get_tree().process_frame
	var ahead := chase.camera.global_position.z
	var tilt := chase.camera.global_transform.basis.get_euler().x
	Input.action_release("look_back")
	check(ahead < home.z - float(v.spec["length"]) * 0.5 and absf(tilt) < 0.6, "%s: looking back, the camera stands in front of it" % id)


## Points of the drawn body that could meet the road (first) or each tyre (the others), in the visual's own axes.
func _points() -> Array[PackedVector3Array]:
	var v := session.vehicle
	var visual := session.visual
	var out: Array[PackedVector3Array] = []
	_names.clear()
	for i in v.wheel_count + 1:
		out.append(PackedVector3Array())
	for m: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		if not m.is_visible_in_tree() or m == visual.shadow or m.skin != null or (visual.driver != null and visual.driver.is_ancestor_of(m)) or visual.wheel_nodes.any(func(w: Node3D) -> bool: return w.is_ancestor_of(m)):
			continue
		if m.mesh == null or m.mesh.get_faces().is_empty():
			continue
		var faces := (visual.global_transform.affine_inverse() * m.global_transform) * m.mesh.get_faces()
		for t in range(0, faces.size(), 3):
			for p: Vector3 in [faces[t], (faces[t] + faces[t + 1]) * 0.5, (faces[t + 1] + faces[t + 2]) * 0.5, (faces[t] + faces[t + 2]) * 0.5]:
				if p.y < 0.45:
					out[0].append(p)
					_names[p] = m.name
				for i in v.wheel_count:
					var at := v.wheel_local_position(i)
					if absf(p.x - at.x) < 0.3 and Vector2(p.y - at.y, p.z - at.z).length() < float(v.spec["wheel_radius"]) + 0.25:
						out[i + 1].append(p)
						_names[p] = m.name
	return out


## How low the body comes, and how deep it goes into a tyre; metres.
func _meet(points: Array[PackedVector3Array], at: Transform3D) -> Vector2:
	var v := session.vehicle
	var low := 9.0
	var world := v.global_transform * at
	for p in points[0]:
		if (world * p).y < low:
			low = (world * p).y
			_low_part = _names[p]
	var deep := 0.0
	var size: float = v.spec["wheel_radius"]
	for i in v.wheel_count:
		var into := Transform3D(Basis(Vector3.UP, -v.wheel_steer_angle(i)), v.wheel_drawn_position(i)).affine_inverse() * at
		for p in points[i + 1]:
			var q := into * p
			var away := Vector2(q.y, q.z).length()
			if absf(q.x) < float(v.spec["wheel_width"]) * 0.5 - 0.01 and q.y > 0.0 and away > size * 0.75: # further in are the axle and the brake
				if size - away > deep:
					deep = size - away
					_part = "%s, wheel %d, %.2f m out, %.0f degrees before the top" % [_names[p], i, absf(q.x), rad_to_deg(atan2(-q.z, q.y))]
	return Vector2(low, deep)


## Full brakes over boards 25 mm high: the drawn body stays off the road and out of the tyres.
func _touch(id: String) -> void:
	var v := session.vehicle
	var home := Vector3(1100.0, 0.05, 1300.0)
	_build("boards", Vector3(home.x, 0.0, home.z))
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	v.place(Transform3D(Basis.IDENTITY, home))
	for i in int(fps * 1.5):
		await get_tree().process_frame
	var points := _points()
	_part = ""
	var rest := _meet(points, Transform3D.IDENTITY)
	v.linear_velocity = Vector3(0.0, 0.0, -20.0)
	chase.snap()
	var drawn := Vector2(9.0, 0.0)
	var plain := Vector2(9.0, 0.0)
	for i in int(fps * 4.0):
		Controls.script_input = {"throttle": 0.0, "brake": 1.0 if i > fps * 0.3 and v.speed_kmh() > 1.0 else 0.0, "steer": 0.0}
		await get_tree().physics_frame
		var a := _meet(points, session.visual.transform)
		var b := _meet(points, Transform3D.IDENTITY)
		drawn = Vector2(minf(drawn.x, a.x), maxf(drawn.y, a.y))
		plain = Vector2(minf(plain.x, b.x), maxf(plain.y, b.y))
	check(drawn.x > 0.03 and drawn.y < maxf(rest.y, plain.y) + 0.004, "%s, full brakes over boards: lowest point %.0f mm above the road, %s (standing %.0f, without the drawn tip %.0f); into a tyre %.0f mm (standing %.0f, without %.0f) %s" % [id, drawn.x * 1000.0, _low_part, rest.x * 1000.0, plain.x * 1000.0, drawn.y * 1000.0, rest.y * 1000.0, plain.y * 1000.0, _part if drawn.y > 0.0 else ""])


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	fps = roundf(1.0 / get_process_delta_time()) # what --fixed-fps says
	var ids := VehicleSpecs.ORDER.duplicate()
	if Args.text("vehicle", "all") != "all":
		ids.assign([Args.text("vehicle")])
	print("vehicle    run     | camera nods, degrees | sudden nod, degrees/s2 | tilt | sudden bob, m/s2 | body tips in the picture, degrees")
	for id: String in ids:
		if session != null:
			_things.clear()
			session.queue_free()
			await get_tree().process_frame
		session = DriveSession.new()
		get_tree().root.add_child(session)
		session.start({"scene": "track", "vehicle": id})
		session.rig.set_mode(0)
		chase = session.rig
		for kind: String in RUNS:
			if Args.has("touch"):
				break
			var r := await _drive(kind)
			print("%-10s %-7s | %5.2f | %6.0f | %4.2f | %6.1f | %5.2f" % [id, kind, r["nod"], r["jolt"], r["tilt"], r["bob"], r["dive"]])
			if Args.has("when"):
				print("  the worst nod came %.2f s into the run" % r["when"])
			if not Args.has("table"):
				var limits: Array = LIMITS[kind]
				check(r["nod"] < limits[0] and r["jolt"] < limits[1] and r["bob"] < limits[2] and r["tilt"] < 0.5, "%s, %s: the picture stays calm" % [id, kind])
				if kind == "stop":
					check(r["dive"] > (0.7 if float(session.vehicle.spec["height"]) > 2.9 else 1.3) and r["dive"] < 3.4, "%s: one can see the nose go down, and no more than that (%.1f degrees)" % [id, r["dive"]])
		if not Args.has("table"):
			await _wall(id)
			await _touch(id)
	if Args.has("table"):
		print("TABLE ONLY, NOTHING CHECKED")
		get_tree().quit(2)
		return
	print("CAMERA TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
