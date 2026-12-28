extends Node
## Does a driver ever meet a street that is only drawn? Streets are solid only near the car, and are
## made on threads while it drives. This follows the streets of a city at 250 km/h by the clock, jumps
## about on the map, and feels each time whether the road is there: under the wheels and well ahead.
##   godot --headless --path . res://tests/solid_test.tscn [-- --seed=20261224 --seconds=16 --kmh=250]

const Pace := preload("res://tests/pace.gd")
const LOOK := 240.0 # how far ahead it looks, in metres
const AHEAD := 120.0 # how far the road has to be solid at the least

var failures := 0
var world: World
var path_x := PackedFloat64Array()
var path_z := PackedFloat64Array()
var path_y := PackedFloat64Array()
var speed := 250.0 / 3.6
var felt := 0
var missing := 0 # places under the wheels without a road
var missing_at := Vector2.ZERO
var driven := 0.0 # seconds
var nearest := INF # the shortest way ahead that was solid
var nearest_at := Vector2.ZERO


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	Engine.max_fps = 60
	speed = Args.number("kmh", 250.0) / 3.6
	world = World.new()
	world.options = {"seed": int(Args.number("seed", 20261224.0)), "start": 7, "own_place": true, "without": ["traffic"]}
	add_child(world)
	var at := world.get_spawn()
	_check_jump("at the start")
	await _drive(at, Args.number("seconds", 16.0), 1)
	_tell("through a city at %.0f km/h" % (speed * 3.6))
	_check_long()
	_check_rushed()
	# On to other places while the last one is still being made.
	var spots: Array = [["on in the same city", path_x[0], path_z[0]]]
	for p: Dictionary in world.places.places_near(path_x[0], path_z[0], 14000.0):
		if int(p["type"]) >= 2 and int(p["type"]) <= 3 and spots.size() < 4:
			spots.append(["in " + str(p["name"]), float(p["x"]), float(p["z"])])
	for i in spots.size():
		var spot: Array = spots[i]
		if i % 2 == 0:
			at = world.teleport(spot[1], spot[2])
		else:
			at = await world.arrive(world.find_spot("teleport", Transform3D(Basis.IDENTITY, Vector3(spot[1], 0.0, spot[2]))))
		_check_jump("after a jump, " + str(spot[0]))
		await _drive(at, 4.0, i + 2)
		_tell("driving off, " + str(spot[0]))
	print("    %.0f s in all, %.0f of them waiting for worlds and places" % [Time.get_ticks_msec() / 1000.0, Time.get_ticks_msec() / 1000.0 - driven])
	print("SOLID TEST PASSED" if failures == 0 else "SOLID TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _tell(where: String) -> void:
	check(felt > 100 / Pace.of_machine(), "%s: there is a way to follow (%d places felt)" % [where, felt])
	check(missing == 0, "%s: the road is always there under the wheels (%d of %d times not%s)" % [where, missing, felt, ", last at %v" % missing_at if missing > 0 else ""])
	check(nearest >= AHEAD, "%s: it is solid well ahead (at least %.0f m of %.0f, at %v)" % [where, minf(nearest, LOOK), LOOK, nearest_at])


## The square that a street belongs to: the one with its middle point.
func _square_of(key: Vector3i) -> Vector4i:
	var pts: PackedFloat64Array = world.roads.roads[key]["data"]["points"]
	var mid := pts.size() / 4
	return Vector4i(key.x, key.y, floori(pts[mid * 2] / RoadStreamer.TILE), floori(pts[mid * 2 + 1] / RoadStreamer.TILE))


## Every street that comes within reach of a place has to be solid, whichever square it belongs to.
func _check_near(where: String, x: float, z: float, reach: float) -> void:
	var hollow := 0
	var streets := 0
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		if not d["in_town"]:
			continue
		var pts: PackedFloat64Array = d["points"]
		var near := INF
		for i in pts.size() / 2:
			near = minf(near, Vector2(pts[i * 2] - x, pts[i * 2 + 1] - z).length())
		if near > reach:
			continue
		streets += 1
		var tile: Dictionary = world.roads._tiles[_square_of(key)]
		if tile["node"] == null or (tile["node"] as Node).find_children("*", "StaticBody3D", true, false).is_empty():
			hollow += 1
	check(streets > 0 and hollow == 0, "%s: all %d streets within %.0f m are solid (%d are not)" % [where, streets, reach, hollow])


func _check_jump(where: String) -> void:
	_check_near(where, world.focus_x, world.focus_z, 230.0)


## The street that reaches farthest out of its square, and driving away from that square at its far end:
## the worst place there is for being only drawn.
func _check_long() -> void:
	var most := 0.0
	var at := Vector2.ZERO
	var from := Vector2.ZERO
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		if not d["in_town"]:
			continue
		var id := _square_of(key)
		var square := Rect2(Vector2(id.z, id.w) * RoadStreamer.TILE, Vector2.ONE * RoadStreamer.TILE)
		var pts: PackedFloat64Array = d["points"]
		for i in pts.size() / 2:
			var p := Vector2(pts[i * 2], pts[i * 2 + 1])
			var out := p.distance_to(p.clamp(square.position, square.end))
			if out > most:
				most = out
				at = p
				from = p.clamp(square.position, square.end)
	var way := (at - from).normalized()
	world.teleport(at.x, at.y)
	# It has come from there at speed, and everything asked for on the way has been made.
	for i in 3:
		world.roads._timer = 0.0
		world.update_focus(Vector3(at.x - world.origin_x, 0.0, at.y - world.origin_z), Vector3(way.x, 0.0, way.y) * speed, 1.0)
		world.jobs.drain()
	_check_near("at the end of a street that reaches %.0f m out of its square, at %.0f km/h" % [most, speed * 3.6], at.x, at.y, 25.0)


## A jump to where the squares have just been asked for, and nobody has made them yet.
func _check_rushed() -> void:
	world.teleport(path_x[0], path_z[0]) # always from the city: where the drive ended depends on how busy the computer is
	world.jobs.drain() # on a busy computer the streets that far away may not be there yet
	var here := Vector2(world.focus_x, world.focus_z)
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		var pts: PackedFloat64Array = d["points"]
		var p := Vector2(pts[pts.size() / 4 * 2], pts[pts.size() / 4 * 2 + 1])
		if d["in_town"] and p.distance_to(here) > 900.0 and p.distance_to(here) < 1600.0:
			world.jobs.drain()
			world.roads._timer = 0.0
			world.roads.update(p.x, p.y, 1.0)
			world.teleport(p.x, p.y)
			_check_near("after a jump to where the streets have only been asked for", p.x, p.y, 230.0)
			return
	check(false, "there is a street to jump to")


## The way a driver goes from here, picking a turning at each junction.
func _plan(from: Transform3D, metres: float, pick: int) -> void:
	path_x.clear()
	path_y.clear()
	path_z.clear()
	var c := RoadCursor.new()
	c.roads = world.roads
	c.wander = 0.7
	c.seed_value = pick
	if not c.seat(from.origin, -from.basis.z):
		return
	var gone := 0.0
	while gone < metres:
		var p := c.point()
		path_x.append(p.x + world.origin_x)
		path_y.append(p.y)
		path_z.append(p.z + world.origin_z)
		if not c.advance(2.0):
			return
		gone += 2.0


## 1 where there is a road to drive on, 0 where not, -1 where there is nothing to be told: the island of a roundabout.
func _road_at(i: int) -> int:
	var x := path_x[i]
	var z := path_z[i]
	for id: Vector3i in world.roads.nodes:
		var n: Dictionary = world.roads.nodes[id]
		if int(n["control"]) == 3 and Vector2(float(n["x"]) - x, float(n["z"]) - z).length() < float(n["ring"]) + 4.0:
			return -1
	var from := Vector3(x - world.origin_x, path_y[i] + 1.0, z - world.origin_z)
	var hit := get_viewport().find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 2.5, 0.0), 1))
	if hit.is_empty() or world.terrain.is_ancestor_of(hit["collider"]):
		# A ray has no width and may slip through exactly along a seam; a real hole is there beside it too.
		from += Vector3(0.003, 0.0, 0.003)
		hit = get_viewport().find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 2.5, 0.0), 1))
	return 0 if hit.is_empty() or world.terrain.is_ancestor_of(hit["collider"]) else 1


func _drive(from: Transform3D, seconds: float, pick: int) -> void:
	felt = 0
	missing = 0
	nearest = INF
	_plan(from, speed * seconds + LOOK + 60.0, pick)
	var last := Time.get_ticks_usec()
	var gone := 0.0
	var time := 0.0
	var frame := 0
	while time < seconds:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1e6
		last = now
		time += dt
		driven += dt
		gone += speed * dt
		var i := int(gone / 2.0)
		if i + int(LOOK / 2.0) + 1 >= path_x.size():
			break
		var way := Vector3(path_x[i + 1] - path_x[i], 0.0, path_z[i + 1] - path_z[i]).normalized()
		var shifts := world.shifts
		world.update_focus(Vector3(path_x[i] - world.origin_x, path_y[i], path_z[i] - world.origin_z), way * speed, dt)
		if world.shifts != shifts:
			# Physics hears of moved things only at the end of a frame, and the ray is sent at once (see World._go).
			for body: CollisionObject3D in world.find_children("*", "CollisionObject3D", true, false):
				body.force_update_transform()
		var here := _road_at(i)
		if here >= 0:
			felt += 1
			missing += 1 - here
			if here == 0:
				missing_at = Vector2(path_x[i], path_z[i])
		frame += 1
		if frame % 4 == 0:
			for k in range(5, int(LOOK / 2.0), 5):
				if _road_at(i + k) == 0:
					if k * 2.0 < nearest:
						nearest = k * 2.0
						nearest_at = Vector2(path_x[i + k], path_z[i + k])
					break
