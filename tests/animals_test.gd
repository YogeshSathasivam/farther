extends Node
## Animals: herds stand in fields near farmland, birds settle and fly, and all of them get clear of a car that drives
## right at them, at any speed.
##   tools/godot_run.sh 100 --headless --fixed-fps 60 res://tests/animals_test.tscn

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
	var seen := 0
	for i in 600:
		await get_tree().process_frame
		ms += animals.last_ms
		if i % 60 == 0:
			for h: Dictionary in herds:
				for b: Animals.Beast in h["beasts"]:
					seen += 1
					if world.gen.surface_at(b.x, b.z)[1] >= 0.0:
						in_road += 1
	check(in_road == 0, "%d of %d looks found one on a road" % [in_road, seen])
	print("  %.2f ms a frame" % (ms / 600.0))
	check(ms / 600.0 < 0.8, "time stays small")
	# The car is moved by hand, straight at the thick of a herd.
	var car := session.vehicle
	car.freeze = true
	session.set_physics_process(false)
	var touched := 0
	var runs := 0
	var nearest := 99.0
	for kmh: float in [10.0, 30.0, 60.0, 120.0]:
		for h: Dictionary in _herds(animals).slice(0, 3):
			var beasts: Array = h["beasts"]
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
	check(runs > 5 and touched == 0, "the car touched none of them in %d runs at 10 to 120 km/h (nearest %.2f m)" % [runs, nearest])
	check(animals.stats["fled"] > runs, "they ran off %d times; %d were taken away" % [animals.stats["fled"], animals.stats["vanished"]])
	_done(session)


func _herds(animals: Animals) -> Array:
	return animals.herds.values().filter(func(h: Variant) -> bool: return h is Dictionary and not (h as Dictionary).get("beasts", []).is_empty())


func _done(session: DriveSession) -> void:
	session.queue_free()
	await get_tree().process_frame
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)
