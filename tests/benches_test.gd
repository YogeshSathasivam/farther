extends Node
## Places in towns for people to use: are the benches and doors that Towns names really there, on firm
## ground with room in front of them, and do they stay where they are when the origin of the scene moves?
##   godot --headless --fixed-fps 30 --path . res://tests/benches_test.tscn

const KINDS := {"city": 3, "town": 2} # whatever the land looks like, the nearest of each to the middle of the world
const REACH := 200.0

var failures := 0


func _ready() -> void:
	_run.call_deferred()
	await get_tree().create_timer(150.0).timeout
	print("FAILED: the test did not come to its end")
	get_tree().quit(1)


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(ticks: int) -> void:
	for i in ticks:
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": 0})
	var world: World = session.world
	world.sync_loading = true
	session.driver.active = false
	session.vehicle.in_handbrake = 1.0
	for name: String in KINDS:
		var found: Array = []
		for reach: float in [6000.0, 12000.0, 24000.0]:
			if found.is_empty():
				found = world.places.places_near(0.0, 0.0, reach).filter(func(p: Dictionary) -> bool: return int(p["type"]) == int(KINDS[name]))
		check(not found.is_empty(), "there is a %s to look at" % name)
		if found.is_empty():
			continue
		var at := Vector2(float(found[0]["x"]), float(found[0]["z"]))
		print("    %s, at %.0f, %.0f" % [found[0]["name"], at.x, at.y])
		session.vehicle.place(world.teleport(at.x, at.y))
		world.settle()
		await _wait(60)
		var towns: Towns = world.towns
		var x := world.focus_x
		var z := world.focus_z
		var benches := towns.benches_near(x, z, REACH)
		check(benches.size() > 0, "%s: %d benches within %.0f m" % [name, benches.size(), REACH])
		check(towns.doors_near(x, z, REACH).size() > 0, "%s: %d front doors" % [name, towns.doors_near(x, z, REACH).size()])
		var far: Array = benches.filter(func(b: Array) -> bool: return Vector2(float(b[0]) - x, float(b[2]) - z).length() > REACH)
		check(far.is_empty() and towns.benches_near(x + 90000.0, z, REACH).is_empty(), "%s: none out of reach, and none where no town is" % name)
		_stand_on(world, benches, name)
		var t := Time.get_ticks_usec()
		for i in 100:
			towns.benches_near(x, z, REACH)
		var us := (Time.get_ticks_usec() - t) / 100.0
		check(us < 1000.0, "%s: asking takes %.0f microseconds" % [name, us])
		# Move the origin one step to the side, which is as far as it may be from the car.
		var before := Vector2(world.origin_x, world.origin_z)
		world._recentre(x + World.SHIFT * 3.0, z)
		world._recentre(x + World.SHIFT, z)
		world._apply_shift()
		await _wait(10)
		check(not is_equal_approx(world.origin_x, before.x), "%s: the origin has moved by %.0f m" % [name, world.origin_x - before.x])
		check(_same(benches, towns.benches_near(x, z, REACH)), "%s: the benches are where they were" % name)
		_stand_on(world, benches, name + ", after the move")
	print("PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(0 if failures == 0 else 1)


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for one: Array in a:
		if not b.has(one):
			return false
	return true


## Is there ground at each bench and before it, and nothing solid where a sitter's legs go?
func _stand_on(world: World, benches: Array, name: String) -> void:
	var space := get_viewport().world_3d.direct_space_state
	var loose: Array = []
	var blocked: Array = []
	var ball := SphereShape3D.new()
	ball.radius = 0.2
	for b: Array in benches:
		var foot := Vector3(float(b[0]) - world.origin_x, float(b[1]), float(b[2]) - world.origin_z)
		var front := foot + Vector3(sin(float(b[3])), 0.0, cos(float(b[3]))) * 0.75
		var ray := PhysicsRayQueryParameters3D.create(front + Vector3.UP * 1.5, front + Vector3.DOWN * 1.5, 1)
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or absf((hit["position"] as Vector3).y - foot.y) > 0.35:
			loose.append([snappedf(b[0], 0.1), snappedf(b[2], 0.1), "no ground" if hit.is_empty() else snappedf((hit["position"] as Vector3).y - foot.y, 0.01)])
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = ball
		query.collision_mask = TownPieces.SOLID_LAYER
		query.transform = Transform3D(Basis.IDENTITY, front + Vector3.UP * 0.9)
		if not space.intersect_shape(query, 1).is_empty():
			blocked.append([snappedf(b[0], 0.1), snappedf(b[2], 0.1)])
	check(loose.is_empty(), "%s: every bench stands on the ground %s" % [name, loose.slice(0, 4)])
	check(blocked.is_empty(), "%s: every bench can be walked up to %s" % [name, blocked.slice(0, 4)])
