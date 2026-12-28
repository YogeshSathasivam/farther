extends Node
## Are streets, junctions and roundabouts smooth to drive on, and closed at every seam?
## Feels the solid surface under a wheel along every street near the middle of a city, a
## town and a village, across every junction from arm to arm, and round every roundabout.
##   godot --headless --path . res://tests/streets_test.tscn [-- --verbose]

const REACH := 330.0 # metres round the middle: what of it is near enough to be solid, see _solid
const STEP := 0.25

var failures := 0
var world: World
var _worst: Array = [] # [kick, x, z, what]


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _feel(x: float, z: float, from_y: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y + 1.0, z), Vector3(x, from_y - 2.0, z), 1)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else NAN


## Follows a line of scene points; returns [places felt, places with nothing there].
func _ride(line: PackedVector3Array, what: String, kicks: Array) -> Vector2i:
	var felt := 0
	var missing := 0
	var a := NAN
	var b := NAN
	for i in range(1, line.size()):
		var leg := line[i] - line[i - 1]
		var parts := maxi(1, int(round(leg.length() / STEP)))
		for k in parts:
			var p := line[i - 1] + leg * (float(k) / parts)
			var y := _feel(p.x, p.z, p.y)
			felt += 1
			if is_nan(y):
				missing += 1
			elif not is_nan(a) and not is_nan(b):
				var kick := absf(y - 2.0 * b + a) / STEP
				kicks.append(kick)
				_worst.append([kick, p.x + world.origin_x, p.z + world.origin_z, what])
			a = b
			b = y
	return Vector2i(felt, missing)


func _tell() -> void:
	_worst.sort_custom(func(m: Array, o: Array) -> bool: return m[0] > o[0])
	var said := 0
	var last := Vector2.INF
	for w: Array in _worst:
		var at := Vector2(w[1], w[2])
		if at.distance_to(last) < 3.0:
			continue
		last = at
		said += 1
		if said > 9 or w[0] < 0.02:
			break
		var x := at.x - world.origin_x
		var z := at.y - world.origin_z
		var road := world.gen.surface_at(at.x, at.y)
		var hits: Array = []
		for off: float in [-0.5, -0.25, 0.0, 0.25, 0.5]:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x + off, road[6] + 1.0, z), Vector3(x + off, road[6] - 2.0, z), 1)
			var h := world.get_world_3d().direct_space_state.intersect_ray(q)
			if h.is_empty():
				hits.append("none")
				continue
			var c: Node = h["collider"]
			hits.append("%s/%s/%s#%d %+.3f" % [c.get_parent().get_parent().name, c.get_parent().name, c.name, h["shape"], h["position"].y - road[6]])
		print("   KICK %.1f%% %s at %.1f %.1f: %s" % [w[0] * 100.0, w[3], at.x, at.y, hits])


func _run() -> void:
	world = World.new()
	world.options = {"start": 7, "seed": int(Args.number("seed", 20261224.0))}
	world.sync_loading = true
	get_tree().root.add_child(world)
	for start: int in [7, 6, 8]:
		world.options["start"] = start
		var xf := world.get_spawn()
		var from := Vector2(xf.origin.x + world.origin_x, xf.origin.z + world.origin_z)
		# From the edge, where one starts, to the middle.
		var middle := from
		var near := INF
		for id: Vector3i in world.roads.nodes:
			var n: Dictionary = world.roads.nodes[id]
			var d := Vector2(float(n["x"]), float(n["z"])).distance_to(from)
			if int(n["type"]) == {7: 3, 6: 2, 8: 1}[start] and d < near:
				near = d
				middle = Vector2(float(n["x"]), float(n["z"]))
		world.focus_x = middle.x
		world.focus_z = middle.y
		for i in 3:
			world.settle()
			await get_tree().physics_frame
			await get_tree().physics_frame
		_town({7: "city", 6: "town", 8: "village"}[start], middle)
	print("STREETS TEST PASSED" if failures == 0 else "STREETS TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## Whether a place lies in a square of streets near enough to be solid. Beyond that streets are
## only drawn, and what one would feel there is the ground under them.
func _solid(x: float, z: float) -> bool:
	const SIDE := RoadStreamer.TILE
	var a := Vector2(floorf(x / SIDE), floorf(z / SIDE)) * SIDE
	var here := Vector2(world.focus_x, world.focus_z)
	return here.distance_to(here.clamp(a, a + Vector2(SIDE, SIDE))) < float(RoadStreamer.TILE_DIST[0]) - 1.0


## The square a street belongs to is the one its middle lies in.
func _street_solid(d: Dictionary) -> bool:
	var pts: PackedFloat64Array = d["points"]
	var k := pts.size() / 4
	return _solid(pts[k * 2], pts[k * 2 + 1])


## Whether the junction at the end of a street is solid as well, so that one can drive on to it.
func _end_solid(id: Vector3i) -> bool:
	var n: Dictionary = world.roads.nodes.get(id, {})
	return n.is_empty() or _solid(float(n["x"]), float(n["z"]))


func _at(x: float, y: float, z: float) -> Vector3:
	return Vector3(x - world.origin_x, y, z - world.origin_z)


func _town(name_of: String, middle: Vector2) -> void:
	_worst.clear()
	var kicks: Array = []
	var felt := Vector2i.ZERO
	var streets := 0
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		if not d["in_town"]:
			continue
		var pts: PackedFloat64Array = d["points"]
		var n := pts.size() / 2
		var far := 0.0
		for i in n:
			far = maxf(far, Vector2(pts[i * 2], pts[i * 2 + 1]).distance_to(middle))
		if far > REACH or not _street_solid(d) or not _end_solid(d["a_node"]) or not _end_solid(d["b_node"]):
			continue
		streets += 1
		var c := RoadCursor.new()
		c.roads = world.roads
		c.key = key
		for way: float in [1.0, -1.0]:
			var line := PackedVector3Array()
			var s := float(d["a_radius"]) # from junction to junction
			var off := (float(d["median"]) * 0.5 + float(d["lane_width"]) * 0.5) * way
			while s <= float(d["length"]) - float(d["b_radius"]):
				c.set_along(s)
				var t := c.tangent()
				line.append(c.point() + Vector3(-t.z, 0.0, t.x) * off)
				s += 2.0
			felt += _ride(line, "street %s" % key, kicks)
	print("%s: %d streets, %.1f km felt" % [name_of, streets, felt.x * STEP / 1000.0])
	_tell()
	check(streets > 3, "there are streets to try")
	_judge(kicks, felt, "streets", 0.02)

	kicks = []
	felt = Vector2i.ZERO
	var round_kicks: Array = []
	var round_felt := Vector2i.ZERO
	var crossings := 0
	var rounds := 0
	for id: Vector3i in world.roads.nodes:
		var n: Dictionary = world.roads.nodes[id]
		if Vector2(float(n["x"]), float(n["z"])).distance_to(middle) > REACH or n["dead_end"] or not _solid(float(n["x"]), float(n["z"])):
			continue
		var x := float(n["x"])
		var z := float(n["z"])
		if int(n["control"]) == 3:
			rounds += 1
			var ring := PackedVector3Array()
			for k in 65:
				var o := Vector2.from_angle(TAU * k / 64.0) * float(n["ring"])
				ring.append(_at(x + o.x, float(n["y"]) + o.x * float(n["gx"]) + o.y * float(n["gz"]), z + o.y))
			round_felt += _ride(ring, "roundabout %s" % id, round_kicks)
			continue
		# From well up each arm to the middle: over the seam between street and junction.
		for arm: Array in n["arms"]:
			if not world.roads.roads.has(arm[0]) or not _street_solid(world.roads.roads[arm[0]]["data"]):
				continue
			crossings += 1
			var c := RoadCursor.new()
			c.roads = world.roads
			c.key = arm[0]
			var d := c.data()
			var off := float(d["median"]) * 0.5 + float(d["lane_width"]) * 0.5
			var line := PackedVector3Array()
			var reach := minf(c.length() * 0.5, float(n["radius"]) + 12.0)
			var s := reach
			while s > 0.0:
				c.set_along(s if arm[1] else c.length() - s)
				var t := c.tangent()
				line.append(c.point() + Vector3(-t.z, 0.0, t.x) * off)
				s -= 1.0
			line.append(line[-1] + (_at(x, float(n["y"]), z) - c.point()))
			felt += _ride(line, "junction %s" % id, kicks)
	print("    %d ways into junctions, %d roundabouts" % [crossings, rounds])
	_judge(kicks, felt, "ways into junctions", 0.05)
	if rounds > 0:
		_judge(round_kicks, round_felt, "roundabouts", 0.03)
	if Args.has("verbose"):
		_worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		for w: Array in _worst.slice(0, 12):
			print("      %.1f %% at (%.1f, %.1f) on %s" % [w[0] * 100.0, w[1], w[2], w[3]])


func _judge(kicks: Array, felt: Vector2i, what: String, most: float) -> void:
	kicks.sort()
	var worst: float = kicks[-1] if not kicks.is_empty() else 0.0
	var usual: float = kicks[int(kicks.size() * 0.99)] if not kicks.is_empty() else 0.0
	check(felt.y == 0, "%s are solid all the way (%d gaps in %d places)" % [what, felt.y, felt.x])
	check(worst < most, "%s have no kinks (worst change of slope %.2f %% in a quarter metre, 99 of 100 below %.2f %%)" % [what, worst * 100.0, usual * 100.0])
