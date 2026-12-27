extends Node
## Animals: herds stand in fields near farmland, birds settle and fly, and all of them get clear of a car that drives
## right at them, at any speed.
##   tools/godot_run.sh 100 --headless --fixed-fps 60 res://tests/animals_test.tscn

const Pace := preload("res://tests/pace.gd")
const DT := 1.0 / 60.0

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": int(Args.number("start", 5)), "time": 13.0, "weather": "fair"})
	var world: World = session.world
	var animals := world.animals as Animals
	Settings.put("people/density", "normal")
	for i in 3600:
		await get_tree().process_frame
		if world.is_ready() and _herds(animals).size() > 1:
			break
	for i in 120:
		await get_tree().process_frame
	var herds := _herds(animals)
	check(herds.size() > 1, "%d herds are about" % herds.size())
	if herds.is_empty():
		_done(session)
		return
	var ms := 0.0
	var in_road := 0
	var wet := 0
	var crops := 0
	var buried := 0
	var seen := 0
	for i in 600:
		await get_tree().process_frame
		ms += animals.last_ms
		if i % 60 == 0:
			for h: Dictionary in herds:
				for b: Animals.Beast in h["beasts"]:
					seen += 1
					var s := world.gen.surface_at(b.x, b.z)
					if _on_road(s, float(Animals.SPECIES[b.kind]["long"]) * b.scale):
						in_road += 1
						if in_road < 8 and Args.has("verbose"):
							print("    a %s %.1f m from the middle of a road %.1f m wide each way, surface %d, bridge %d, tunnel %.1f, at %.0f %.0f" % [b.kind, s[4], s[3], int(s[0]), int(s[7]), s[10], b.x, b.z])
					crops += int(b.doing == Animals.Do.GRAZE and not world.gen.crop_at(b.x, b.z) in ["", "pasture"])
					var in_water := int(s[0]) == Surfaces.WATER
					var lifted := absf(b.y - s[6]) > 0.3
					wet += int(in_water)
					buried += int(lifted)
					if (in_water or lifted) and wet + buried < 8 and Args.has("verbose"):
						print("    a %s in water: %s, %.2f m above the ground, doing %d, at %.0f %.0f" % [b.kind, in_water, b.y - s[6], b.doing, b.x, b.z])
	check(in_road == 0, "%d of %d looks found one on a road" % [in_road, seen])
	check(crops == 0, "%d found one grazing in a field of crops" % crops)
	check(wet == 0, "%d found one in the water" % wet)
	check(buried == 0, "%d found one above or below the ground" % buried)
	print("  %.2f ms a frame" % (ms / 600.0))
	check(ms / 600.0 < 0.8 * Pace.of_machine(), "time stays small")
	# Herds belong in the country: none among the houses of the nearest settlements, nor on their car parks.
	var housed := 0
	var planned := 0
	for p: Dictionary in world.places.places_near(world.focus_x, world.focus_z, 6000.0).slice(0, 5):
		var middle := Vector2i(floori(float(p["x"]) / Animals.CELL), floori(float(p["z"]) / Animals.CELL))
		var far := ceili(float(p["radius"]) / Animals.CELL) + 1
		for i in range(-far, far + 1):
			for j in range(-far, far + 1):
				var h := Animals._plan_herd(world.places, middle + Vector2i(i, j), false)
				planned += int(not h.is_empty())
				for b: Animals.Beast in h.get("beasts", []):
					housed += int(Vector2(b.x - float(p["x"]), b.z - float(p["z"])).length() < float(p["radius"]))
	check(planned > 0 and housed == 0, "%d herds round the nearest settlements, %d animals inside one" % [planned, housed])
	# The car is moved by hand, straight at the thick of a herd.
	var car := session.vehicle
	car.freeze = true
	session.set_physics_process(false)
	var touched := 0
	var runs := 0
	var nearest := 99.0
	var stale := 0
	var outside := 0
	var cells: Array = animals.herds.keys().filter(func(c: Vector2i) -> bool: return not (animals.herds[c] as Dictionary).get("beasts", []).is_empty()).slice(0, 3)
	var places := cells.map(func(c: Vector2i) -> Vector2: return Vector2(animals.herds[c]["x"], animals.herds[c]["z"]))
	for kmh: float in [10.0, 30.0, 60.0, 120.0]:
		for k in cells.size():
			# A herd far from the camera is forgotten and comes back when the car does: take the one that is there now.
			var by: Vector2 = places[k] + Vector2(90.0, 0.0)
			for i in 600:
				car.global_transform = Transform3D(Basis.IDENTITY, world.to_local_pos(by.x, world.gen.surface_at(by.x, by.y)[6] + 0.4, by.y))
				car.linear_velocity = Vector3.ZERO
				await get_tree().process_frame
				if i > 20 and not (animals.herds.get(cells[k], {}) as Dictionary).get("beasts", []).is_empty():
					break
			var h: Dictionary = animals.herds.get(cells[k], {})
			var beasts: Array = h.get("beasts", [])
			if beasts.is_empty():
				continue
			runs += 1
			var aim: Animals.Beast = beasts[0]
			var way := Vector2.from_angle(runs * 1.7)
			var v := kmh / 3.6
			var at := Vector2(aim.x, aim.z) - way * minf(v * 4.0 + 8.0, 70.0)
			var time := 0.0
			while time < minf(8.0 + 30.0 / v, 14.0):
				time += DT
				at += way * v * DT
				var y := world.gen.surface_at(at.x, at.y)[6]
				car.global_transform = Transform3D(Basis.looking_at(Vector3(way.x, 0.0, way.y)), world.to_local_pos(at.x, y + 0.4, at.y))
				car.linear_velocity = Vector3(way.x * v, 0.0, way.y * v)
				await get_tree().process_frame
				outside += animals.outside()
				for b: Animals.Beast in beasts:
					if b.shown <= 0.0:
						continue
					var d := Vector2(b.x, b.z) - at
					var out := maxf(absf(d.dot(way)) - float(car.spec["length"]) * 0.5, absf(d.dot(way.orthogonal())) - float(car.spec["width"]) * 0.5)
					nearest = minf(nearest, out)
					if out < 0.12:
						if touched == 0:
							var cam := get_viewport().get_camera_3d().global_position
							print("  touched a %s at %d km/h, %.0f m from the camera, %.1f m above it" % [b.kind, kmh, Vector2(cam.x + world.origin_x - b.x, cam.z + world.origin_z - b.z).length(), car.global_position.y - b.y])
						touched += 1
			stale += int(not is_same(animals.herds.get(cells[k]), h))
	check(outside == 0, "%d times an animal was where the renderer would not look for it" % outside)
	check(stale == 0, "%d herds were changed for others on the way" % stale)
	check(runs > 5 and touched == 0, "the car touched none of them in %d runs at 10 to 120 km/h (nearest %.2f m)" % [runs, nearest])
	check(animals.stats["fled"] > runs, "they ran off %d times; %d were taken away" % [animals.stats["fled"], animals.stats["vanished"]])
	_done(session)


## Whether any part of an animal so long (from its middle to its nose) is over the carriageway or within 1 m of its
## edge, or on the open space of a junction.
func _on_road(s: PackedFloat32Array, long: float) -> bool:
	return s[1] >= 0.0 and (s[4] - long < s[3] + 1.0 or s[4] > 1e5)


func _herds(animals: Animals) -> Array:
	return animals.herds.values().filter(func(h: Variant) -> bool: return h is Dictionary and not (h as Dictionary).get("beasts", []).is_empty())


func _done(session: DriveSession) -> void:
	session.queue_free()
	await get_tree().process_frame
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)
