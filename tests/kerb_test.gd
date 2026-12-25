extends Node
## Drives every vehicle on keys from grass over a pavement and down its kerb onto the street, and from the street back
## up: from a standstill, at walking pace and at 20 km/h, straight on and at a slant, with the grass as high as the
## pavement and lower. Each must get over by itself, without being thrown up, turned round or stopped.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/kerb_test.tscn -- [--vehicle=coupe,bus] [--full] [--table] [--solid, only the walls and the jump]

const TICKS := 120.0
const KERB := 0.12 # as in world_streets.cpp
const PAVE := 2.0
const PACES := {"stand": 9.0, "walk": 5.0, "20": 20.0, "50": 50.0} # km/h kept with the key

var failures := 0
var car: Vehicle
var driver: PlayerDriver
var trailer: Trailer
var who := ""
var grounds := {}
var t := 0.0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		print("  FAIL  ", what)
		failures += 1


## Each try begins with a new vehicle, at a new clock and on the same step of a picture, so that what was tried before
## cannot change it. --shift=0.02 starts everything that many metres further back, --spec=rake:0.2 changes the vehicle.
func _fresh() -> void:
	if car != null:
		driver.queue_free()
		car.queue_free()
		await get_tree().process_frame
	await get_tree().process_frame
	t = 0.0
	car = Vehicle.new()
	add_child(car)
	var spec := Upgrades.apply(VehicleSpecs.get_spec(who), car.fitted).duplicate(true)
	for part in Args.text("spec", "").split("/", false):
		spec[part.get_slice(":", 0)] = float(part.get_slice(":", 1))
	car.setup_from(who, spec)
	Settings.set_vehicle(who)
	driver = PlayerDriver.new()
	add_child(driver)
	driver.attach(car)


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
		var at := Vector3(5000.0 * drop, 0.0, 0.0) # always the same place, whatever was tried before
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
	var back := (long * 0.5 * cos(a) + wide * 0.5 * sin(a)) + (0.3 if pace == "stand" else (1.5 if pace == "walk" else (14.0 if pace == "20" else 0.5)) * cos(a)) + Args.number("shift", 0.0)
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
	while t - began < (30.0 if trailer == null else 60.0):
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
		if trailer != null:
			for i in trailer.wheel_count:
				least = minf(least, ((trailer.global_transform * trailer.wheel_local_position(i)).x - at.x) * way)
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


## Off a ramp a metre high at speed: comes down on its wheels, not through the ground, and drives on.
func _jump(id: String) -> void:
	await _fresh()
	var at := Vector3(0.0, 0.0, -3000.0)
	if not grounds.has("ramp"):
		grounds["ramp"] = at
		_strip([Vector2(-150.0, 0.0), Vector2(-7.0, 0.0), Vector2(0.0, 1.0), Vector2(0.02, 0.0), Vector2(400.0, 0.0)], 0, at, self)
	var pace := 40.0 if float(car.spec["mass"]) > 5000.0 else 60.0
	car.place(Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), at + Vector3(-35.0 - Args.number("shift", 0.0), 0.05, 0.0)))
	driver.put(car.global_transform)
	for i in 60:
		await _tick({})
	var rest := car.global_position.y
	car.linear_velocity = Vector3.RIGHT * pace / 3.6
	var lowest := INF
	var air := 0.0
	var up := 1.0
	var on_belly := 0.0
	var shaken := 0.0
	var g := 0.0
	for i in int(7.0 * TICKS):
		var was := car.linear_velocity.y
		await _tick({"throttle": 1.0 if car.speed_kmh() < pace else 0.0})
		g = lerpf(g, (car.linear_velocity.y - was) * TICKS / 9.81, 0.25)
		shaken = maxf(shaken, g)
		up = minf(up, car.global_transform.basis.y.y)
		if Args.has("trace") and i % 15 == 0:
			print("    %4.2f s at %6.1f, %.3f m from rest, nose %5.1f, side %5.1f, %d wheels down, %d contacts, %.0f km/h" % [i / TICKS, car.global_position.x, car.global_position.y - rest, rad_to_deg(asin(-car.global_transform.basis.z.y)), rad_to_deg(asin(car.global_transform.basis.x.y)), car.wheels_on_ground(), car.get_contact_count(), car.speed_kmh()])
		if car.wheels_on_ground() == 0:
			air += 1.0 / TICKS
		if car.global_position.x > at.x + 2.0:
			lowest = minf(lowest, car.global_position.y - rest)
			if car.get_contact_count() > 0:
				on_belly += 1.0 / TICKS
	var settled := absf(car.global_position.y - rest)
	if Args.has("table"):
		print("  %s off a ramp at %.0f km/h: %.2f s in the air, %.2f m lower than at rest at most, %.1f g, leant %.0f degrees, belly on the ground %.2f s, then %.0f km/h and %.3f m from its height" % [id, pace, air, -lowest, shaken, rad_to_deg(acos(up)), on_belly, car.speed_kmh(), settled])
	check(air > 0.05 and lowest > -0.3 and settled < 0.05, "%s lands on the ground, not in it (%.2f m lower than at rest, %.3f m in the end)" % [id, -lowest, settled])
	check(up > 0.85 and on_belly < 0.5 and car.speed_kmh() > pace * 0.8 and car.wheels_on_ground() == car.wheel_count, "%s drives on after a jump (%.2f s on its belly, %.0f km/h)" % [id, on_belly, car.speed_kmh()])


## A bus full of people and a lorry with a full trailer, over a normal kerb.
func _loaded(id: String) -> void:
	await _fresh()
	if id == "bus":
		car.mass += 5000.0
	else:
		trailer = Trailer.new()
		add_child(trailer)
		trailer.setup("box", 1.0)
		trailer.join(car)
	for i in 120 * 8:
		await _tick({}) # its air springs come up
	for inward: bool in [true, false]:
		for pace: String in ["stand", "walk", "20"]:
			for degrees: float in [90.0, 45.0]:
				var r := await _cross(inward, degrees, pace, 0.12)
				var what := "%s with a full load, %s, %s, %.0f degrees" % [id, "grass to street" if inward else "street to grass", pace, degrees]
				if Args.has("table"):
					print("  %-62s %s %4.1f s, slowest %4.1f km/h, jolt %.2f g, air %.2f s, turned %3.0f%s" % [what, "over " if r["over"] else "STUCK at %.1f" % r["stuck"], r["time"], r["slow"], r["jolt"], r["air"], r["turn"], ", body touched" if r["body"] else ""])
				check(r["over"], what + ": gets over")
				check(r["jolt"] < 1.6 and r["air"] < 0.25, "%s: a bump, not a bounce (%.2f g, %.2f s off the ground)" % [what, r["jolt"], r["air"]])
	if trailer != null:
		trailer.queue_free()
		trailer = null


## Kerbs give way to wheels, walls and posts do not. Drives into one with the key held; metres that the nose got past it.
func _into(size: Vector3) -> float:
	await _fresh()
	var at := Vector3(0.0, 0.0, 3000.0)
	var ground := StaticBody3D.new()
	for b: Array in [[Vector3(200.0, 1.0, 200.0), Vector3(0.0, -0.5, 0.0)], [size, Vector3(0.0, size.y * 0.5, 0.0)]]:
		var node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[0]
		node.shape = box
		node.position = b[1]
		ground.add_child(node)
	ground.position = at
	ground.set_meta("surface", 0)
	add_child(ground)
	await get_tree().physics_frame
	var half := float(car.spec["length"]) * 0.5
	car.place(Transform3D(Basis.IDENTITY, at + Vector3(0.0, 0.05, half + 10.0 + Args.number("shift", 0.0))))
	driver.put(car.global_transform)
	var past := -INF
	for i in int(7.0 * TICKS):
		await _tick({"throttle": 1.0 if car.speed_kmh() < 20.0 else 0.0})
		past = maxf(past, at.z - (car.global_position - car.global_transform.basis.z * half).z)
	ground.queue_free()
	await get_tree().physics_frame
	return past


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
		who = id
		var worst := {"time": 0.0, "jolt": 0.0, "air": 0.0, "turn": 0.0, "roll": 0.0}
		var stuck := 0
		var stiff := 2.2 if id == "supercar" else 0.0 # its springs are hard and short, and it stands low: a kerb is felt in it
		var n := 0
		for inward: bool in ([] if Args.has("solid") else [true, false]):
			for drop: float in ([0.0, 0.12, 0.2] if full else [0.0, 0.2]):
				if not inward and drop > 0.0:
					continue
				for pace: String in PACES:
					for degrees: float in ([90.0, 45.0, 20.0] if pace != "50" and (full or pace == "stand") else ([90.0] if pace == "50" else [90.0, 20.0])):
						await _fresh()
						var r := await _cross(inward, degrees, pace, drop)
						n += 1
						stuck += int(not r["over"])
						for k: String in worst:
							worst[k] = maxf(worst[k], r[k])
						var what := "%s, %s, grass %.2f lower, %s, %.0f degrees" % [id, "grass to street" if inward else "street to grass", drop, pace, degrees]
						if Args.has("table"):
							print("  %-62s %s %4.1f s, slowest %4.1f km/h, jolt %.2f g, air %.2f s, turned %3.0f, leant %4.1f, nose %4.1f%s" % [what, "over " if r["over"] else "STUCK at %.1f" % r["stuck"], r["time"], r["slow"], r["jolt"], r["air"], r["turn"], r["roll"], r["nose"], ", body touched" if r["body"] else ""])
						check(r["over"], what + ": gets over")
						check(r["jolt"] < maxf((1.6 if drop < 0.15 else 3.2) * (1.5 if pace == "50" else 1.0), stiff) and r["air"] < 0.25, "%s: a bump, not a bounce (%.2f g, %.2f s off the ground)" % [what, r["jolt"], r["air"]])
						check(r["nose"] < ((8.0 if stiff == 0.0 else 9.0) if drop < 0.15 else 18.0), "%s: does not dive (%.0f degrees)" % [what, r["nose"]])
						check(r["turn"] < 25.0, "%s: keeps its way (%.0f degrees off)" % [what, r["turn"]])
		for thing: Array in [["a low wall", Vector3(20.0, 0.45, 0.3)], ["a bollard", Vector3(0.14, 0.9, 0.14)]]:
			var past := await _into(thing[1])
			check(past > -1.0 and past < 0.6, "%s is stopped by %s (its nose came %.2f m past)" % [id, thing[0], past])
			if Args.has("table"):
				print("  %s against %s: nose %.2f m past" % [id, thing[0], past])
		await _jump(id)
		if id in ["bus", "lorry"] and not Args.has("solid"):
			await _loaded(id)
		print("%-10s %d of %d over; at worst %.1f s, %.2f g, %.2f s in the air, turned %.0f degrees, leant %.0f" % [id, n - stuck, n, worst["time"], worst["jolt"], worst["air"], worst["turn"], worst["roll"]])
		driver.queue_free()
		car.queue_free()
		car = null
		await get_tree().process_frame
	print("KERB TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
