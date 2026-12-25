extends Node
## Drives every vehicle on keys from grass over a pavement and down its kerb onto the street, and from the street back
## up: from a standstill, at walking pace and at 20 km/h, straight on and at a slant, with the grass as high as the
## pavement and lower. Each must get over by itself, without being thrown up, turned round or stopped.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/kerb_test.tscn -- [--vehicle=coupe,bus] [--full] [--table]

const TICKS := 120.0
const KERB := 0.12 # as in world_streets.cpp
const PAVE := 2.0
const PACES := {"stand": 9.0, "walk": 5.0, "20": 20.0, "50": 50.0} # km/h kept with the key

var failures := 0
var car: Vehicle
var driver: PlayerDriver
var grounds := {}
var t := 0.0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		print("  FAIL  ", what)
		failures += 1


func _tick(input: Dictionary) -> void:
	Controls.script_input = input
	await get_tree().physics_frame
	t += 1.0 / TICKS


func _strip(profile: Array, surface: int, at: Vector3, parent: Node) -> void:
	var faces := PackedVector3Array()
	for i in profile.size() - 1:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i + 1]
		var z := 150.0
		for v: Array in [[a, -z], [b, -z], [b, z], [a, -z], [b, z], [a, z]]:
			faces.append(Vector3((v[0] as Vector2).x, (v[0] as Vector2).y, v[1]))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var node := CollisionShape3D.new()
	node.shape = shape
	var body := StaticBody3D.new()
	body.add_child(node)
	body.position = at
	body.set_meta("surface", surface)
	parent.add_child(body)


## Street, kerb, pavement with its back edge, and grass that lies `drop` below the pavement.
func _ground(drop: float) -> Vector3:
	if not grounds.has(drop):
		var at := Vector3(1000.0 * grounds.size(), 0.0, 0.0)
		grounds[drop] = at
		_strip([Vector2(-PAVE - 0.14, KERB - 0.4), Vector2(-PAVE, KERB), Vector2(-0.012, KERB), Vector2(0.0, -0.03)], 0, at, self)
		_strip([Vector2(0.0, 0.0), Vector2(120.0, 0.0)], 0, at, self)
		_strip([Vector2(-120.0, KERB - drop), Vector2(-PAVE - (0.0 if drop < 0.02 else 0.05), KERB - drop)], 2, at, self)
	return grounds[drop]


## One crossing. inward: from the grass to the street. Returns what happened.
func _cross(inward: bool, degrees: float, pace: String, drop: float) -> Dictionary:
	var at := _ground(drop)
	var way := 1.0 if inward else -1.0
	var a := deg_to_rad(90.0 - degrees)
	var ahead := Vector3(way * cos(a), 0.0, -sin(a))
	var long := float(car.spec["length"])
	var wide := float(car.spec["width"])
	var edge := -PAVE - 0.14 if inward else 0.0
	# The corner that comes first stands a hand's breadth from the edge, or far enough back to get up speed.
	var back := (long * 0.5 * cos(a) + wide * 0.5 * sin(a)) + (0.3 if pace == "stand" else (1.5 if pace == "walk" else (14.0 if pace == "20" else 0.5)) * cos(a))
	var start := at + Vector3(edge - way * back, 0.05 + (KERB - drop if inward else 0.0), 0.0)
	car.place(Transform3D(Basis.looking_at(ahead, Vector3.UP), start))
	driver.put(car.global_transform)
	for i in 40:
		await _tick({})
	if pace == "50":
		car.linear_velocity = ahead * 50.0 / 3.6
	var r := {"over": false, "time": 0.0, "jolt": 0.0, "air": 0.0, "turn": 0.0, "slow": 99.0, "hit": 0.0, "roll": 0.0, "body": false, "nose": 0.0}
	var began := t
	var was := car.linear_velocity.y
	var g := 0.0
	var met := false
	while t - began < 30.0:
		var gas := 1.0 if car.speed_kmh() < float(PACES[pace]) else 0.0
		await _tick({"throttle": gas})
		var up := (car.linear_velocity.y - was) * TICKS / 9.81
		was = car.linear_velocity.y
		g = lerpf(g, up, 0.25) # what a body in the seat feels, not one step of the solver
		r["jolt"] = maxf(r["jolt"], absf(g))
		if car.wheels_on_ground() < 2:
			r["air"] += 1.0 / TICKS
		var least := INF
		var most := -INF
		for i in car.wheel_count:
			var p := car.global_transform * car.wheel_local_position(i)
			var x := (p.x - at.x) * way
			least = minf(least, x)
			most = maxf(most, x)
		if most > edge * way - 0.3:
			met = true
		if met:
			r["slow"] = minf(r["slow"], car.speed_kmh())
		if car.get_contact_count() > 0:
			r["body"] = true
		var f := -car.global_transform.basis.z
		r["turn"] = maxf(r["turn"], absf(rad_to_deg(Vector2(f.x, f.z).angle_to(Vector2(ahead.x, ahead.z)))))
		r["nose"] = maxf(r["nose"], rad_to_deg(asin(clampf(absf(f.y), 0.0, 1.0))))
		r["roll"] = maxf(r["roll"], rad_to_deg(acos(clampf(car.global_transform.basis.y.y, -1.0, 1.0))))
		if least > (0.25 if inward else PAVE + 0.4 + (4.0 if pace == "50" else 0.0)):
			r["over"] = true
			break
	r["time"] = t - began
	r["stuck"] = most_x(at, way)
	return r


func most_x(at: Vector3, way: float) -> float:
	var most := -INF
	for i in car.wheel_count:
		most = maxf(most, ((car.global_transform * car.wheel_local_position(i)).x - at.x) * way)
	return most


func _run() -> void:
	await get_tree().process_frame
	var full := Args.has("full")
	var ids := VehicleSpecs.ORDER.duplicate()
	if Args.has("vehicle"):
		ids.assign(Args.text("vehicle").split(","))
	for id: String in ids:
		car = Vehicle.new()
		add_child(car)
		car.setup(id)
		Settings.set_vehicle(id)
		driver = PlayerDriver.new()
		add_child(driver)
		driver.attach(car)
		var worst := {"time": 0.0, "jolt": 0.0, "air": 0.0, "turn": 0.0, "roll": 0.0}
		var stuck := 0
		var n := 0
		for inward: bool in [true, false]:
			for drop: float in ([0.0, 0.12, 0.2] if full else [0.0, 0.2]):
				if not inward and drop > 0.0:
					continue
				for pace: String in PACES:
					for degrees: float in ([90.0, 45.0, 20.0] if pace != "50" and (full or pace == "stand") else ([90.0] if pace == "50" else [90.0, 20.0])):
						var r := await _cross(inward, degrees, pace, drop)
						n += 1
						stuck += int(not r["over"])
						for k: String in worst:
							worst[k] = maxf(worst[k], r[k])
						var what := "%s, %s, grass %.2f lower, %s, %.0f degrees" % [id, "grass to street" if inward else "street to grass", drop, pace, degrees]
						if Args.has("table"):
							print("  %-62s %s %4.1f s, slowest %4.1f km/h, jolt %.2f g, air %.2f s, turned %3.0f, leant %4.1f, nose %4.1f%s" % [what, "over " if r["over"] else "STUCK at %.1f" % r["stuck"], r["time"], r["slow"], r["jolt"], r["air"], r["turn"], r["roll"], r["nose"], ", body touched" if r["body"] else ""])
						check(r["over"], what + ": gets over")
						check(r["jolt"] < (1.6 if drop < 0.15 else 3.2) * (1.5 if pace == "50" else 1.0) and r["air"] < 0.25, "%s: a bump, not a bounce (%.2f g, %.2f s off the ground)" % [what, r["jolt"], r["air"]])
						check(r["nose"] < (8.0 if drop < 0.15 else 18.0), "%s: does not dive (%.0f degrees)" % [what, r["nose"]])
						check(r["turn"] < 25.0, "%s: keeps its way (%.0f degrees off)" % [what, r["turn"]])
		print("%-10s %d of %d over; at worst %.1f s, %.2f g, %.2f s in the air, turned %.0f degrees, leant %.0f" % [id, n - stuck, n, worst["time"], worst["jolt"], worst["air"], worst["turn"], worst["roll"]])
		driver.queue_free()
		car.queue_free()
		await get_tree().process_frame
	print("KERB TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
