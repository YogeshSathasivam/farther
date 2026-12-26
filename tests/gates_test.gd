extends Node
## Can one drive in at every gate? In the real world, yard after yard: the ground from the street into the yard has no
## step that a bumper hits, and nothing solid stands in the opening.
##   godot --headless --fixed-fps 30 --path . res://tests/gates_test.tscn -- [--x=27533 --z=19000] [--far=1500] [--yards=5]
## Prints GATES TEST PASSED or FAILED.

const STEP := 0.2 # metres: a little more than a kerb, and well below any bumper


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "truck", "seed": int(Args.number("seed", 20261224)), "start": 7, "career": true})
	var world: World = session.world
	world.sync_loading = true
	await _frames(60)
	var link := session.acts.duty.link
	var spots: Array = []
	# Places all over the map, each with its nearest yards.
	for at: Vector2 in [Vector2(Args.number("x", 27533), Args.number("z", 19000)), Vector2(-1573, -6086), Vector2(8447, 540), Vector2(20296, -11014), Vector2(5014, -16277), Vector2(1384, 12353)] if not Args.has("x") else [Vector2(Args.number("x", 0), Args.number("z", 0))]:
		spots.append_array(link.facility_spots(at.x, at.y, Args.number("far", 900), ["depot"]).slice(0, int(Args.number("yards", 3))))
	var bad := 0
	for s: Dictionary in spots:
		var f := link.places.facility(s["id"])
		var g := WorldLink.gate(f)
		var out := (g[2] - g[1]).normalized()
		var over := Vector2(-out.y, out.x)
		var to := g[1] - out * 24.0
		await session.take(func() -> Dictionary: return {"x": to.x, "z": to.y, "facing": Vector3(-out.x, 0.0, -out.y), "lift": 0.4})
		await _frames(15)
		var space := world.get_world_3d().direct_space_state
		var worst := 0.0
		var where := Vector2.ZERO
		var tall := 0.0
		for u: float in [-4.0, -3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0, 4.0]:
			var last := NAN
			for k in 71: # from the yard out to the middle of the street
				var n := -12.0 + k * 0.25
				var p := g[1] + over * u + out * n
				var up := world.ground_at(Vector3(p.x - world.origin_x, 0.0, p.y - world.origin_z))
				var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x - world.origin_x, up + 4.5, p.y - world.origin_z), Vector3(p.x - world.origin_x, up - 3.0, p.y - world.origin_z), 1 | 4, [session.vehicle.get_rid()])
				var hit := space.intersect_ray(ray)
				if hit.is_empty():
					continue
				var y: float = (hit["position"] as Vector3).y
				if not is_nan(last) and absf(y - last) > worst:
					worst = absf(y - last)
					where = Vector2(u, n)
				last = y
				tall = maxf(tall, y - up)
		var ok := worst < STEP and tall < 1.0
		bad += int(not ok)
		print("  %s  %s at %.0f, %.0f: the highest step is %.2f m, %.0f to the side and %.2f out of the gate" % ["ok  " if ok else "FAIL", f["name"], g[1].x, g[1].y, worst, where.x, where.y])
	session.queue_free()
	Career.tidy_up()
	var good := bad == 0 and spots.size() > 0
	print("GATES TEST %s (%d yards)" % ["PASSED" if good else "FAILED", spots.size()])
	get_tree().quit(0 if good else 1)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
