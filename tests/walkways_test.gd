extends Node
## Looks whether the lines people walk on lie on the pavements, join up, and are clear of anything solid.
##   tools/godot_run.sh 100 --headless res://tests/walkways_test.tscn -- [--start=7]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	for start: int in [int(Args.number("start", -1))] if Args.has("start") else [7, 6, 8]:
		await _town(start)
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _town(start: int) -> void:
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": start, "time": 13.0, "weather": "fair"})
	var world: World = session.world
	Settings.put("people/density", "off")
	var ways := (world.people as People).walkways
	for i in 5400:
		await get_tree().process_frame
		if world.is_ready() and ways.ways.size() > 6 and ways.settled():
			break
	for i in 240:
		await get_tree().process_frame
	var car := session.vehicle.global_position
	var me := Vector2(car.x + world.origin_x, car.z + world.origin_z)
	var kinds := [0, 0, 0, 0]
	var ends := 0
	var points := 0
	var off := 0
	var hits := 0
	var steep := 0
	var deep := 0
	var alone := 0
	var space := world.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var body := CapsuleShape3D.new()
	body.radius = 0.25
	body.height = 1.4
	q.shape = body
	q.collision_mask = 1
	var told := 0
	for id: int in ways.ways:
		var w: Walkways.Way = ways.ways[id]
		kinds[w.kind] += 1
		if w.kind == Walkways.Kind.STREET and w.mid.distance_to(me) < 200.0:
			ends += 2
			for join: Array in [w.from, w.to]:
				if (ways.joins.get(join, []) as Array).size() < 2:
					alone += 1
		var along := 0.0
		var last := 1e9
		while along <= w.length:
			var s := Walkways.spot(w, along)
			points += 1
			if last < 1e8 and absf(s[1] - last) > 0.45:
				steep += 1
			last = s[1]
			var here := world.to_local_pos(s[0], s[1], s[2])
			# The ground under it, and whether it is as high as we think. Far off only the ground under the streets is solid.
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(here + Vector3.UP * 1.2, here + Vector3.DOWN * 1.5, 1))
			var close := Vector2(s[0], s[2]).distance_to(me) < 240.0
			if not hit.is_empty() or close:
				if close and (hit.is_empty() or absf((hit["position"] as Vector3).y - here.y) > 0.1):
					off += 1
					if told < 40 and Args.has("verbose"):
						told += 1
						print("    height: kind %d at %.0f of %.0f, ground %s, road %s" % [w.kind, along, w.length, "none" if hit.is_empty() else "%.2f" % ((hit["position"] as Vector3).y - here.y), w.road])
				q.transform = Transform3D(Basis.IDENTITY, here + Vector3.UP * 1.05)
				var closed := true
				var met: Array[Dictionary] = []
				var u := -w.room_left - 0.45
				while u <= w.room_right + 0.45 and closed:
					q.transform.origin = here + Vector3(-s[4], 0.0, s[3]) * u + Vector3.UP * 1.05
					met = space.intersect_shape(q, 1)
					closed = not met.is_empty()
					u += 0.15
				if closed:
					hits += 1
					if told < 60 and Args.has("verbose"):
						told += 1
						print("    solid: kind %d at %.0f of %.0f, room %.2f, road %s, node %s, at %.0f %.0f, %s" % [w.kind, along, w.length, w.room_left, w.road, w.node, s[0], s[2], (met[0]["collider"] as Node).get_path()])
				deep += int(close)
			along += 1.0
	if Args.has("verbose") and kinds[0] < 9:
		for id: int in ways.ways:
			var w: Walkways.Way = ways.ways[id]
			print("    way: kind %d, %.0f m long, middle %.0f m away, road %s, joins %d and %d" % [w.kind, w.length, w.mid.distance_to(me), w.road, (ways.joins.get(w.from, []) as Array).size(), (ways.joins.get(w.to, []) as Array).size()])
	print("start %d: %d streets, %d corners, %d crossings, %d points, %d of them near" % [start, kinds[0], kinds[2], kinds[3], points, deep])
	check(kinds[0] >= 4, "there are pavements")
	check(deep > 50, "some are close enough to look at")
	check(off <= deep * 0.01, "%d points are not on the ground" % off)
	check(hits <= deep * 0.004, "%d places are shut from wall to kerb" % hits)
	check(steep == 0, "%d steps higher than a kerb" % steep)
	check(alone <= ends * 0.25, "%d of %d ends of pavements lead nowhere" % [alone, ends])
	session.queue_free()
	await get_tree().process_frame
