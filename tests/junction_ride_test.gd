extends Node
## Do the wheels of the traffic stay on the road all the way through a junction and round a roundabout? Leads a car, a
## bus and a lorry with its trailer through some twenty of each and feels the solid road below every wheel.
##   tools/godot_run.sh 200 --headless res://tests/junction_ride_test.tscn -- [--nodes=20] [--verbose]

const BODIES := {"car": "hatchback", "bus": "bus", "lorry": "lorry"}
const STEP := 0.5 # metres between two looks
const BEFORE := 25.0 # metres of plain road before the turn begins
const RUN_IN := 30.0 # a trailer is set down straight behind its lorry: it has found its own line after this many metres
const MOST := 0.03 # metres 98 of 100 wheels may stand above the road or in it
const EVER := 0.15 # and any wheel at all: a long stiff vehicle bridges the bends in a steep road
const PLACES: Array[int] = [3, 2, 1] # city, town, village, as in WorldGen.get_place()

var failures := 0
var world: World
var gaps := {} # "roundabout, bus" -> every gap
var worst := {} # vehicle, place and part of the way -> [size, text]
var missing := 0
var over := 0
var walls := {} # where the wall of a bridge stands in the way: place -> wheels
var ruler: TarmacRuler


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	Traffic.apply_preset("empty")
	world = World.new()
	world.options = {"start": 7, "seed": 20261224}
	world.sync_loading = true
	get_tree().root.add_child(world)
	world.get_spawn()
	ruler = TarmacRuler.new(world)
	var began := Time.get_ticks_msec()
	var many := int(Args.number("nodes", 20.0))
	var done := {"roundabout": 0, "junction": 0}
	for ring: Dictionary in _rings(many):
		world.focus_x = ring["x"]
		world.focus_z = ring["z"]
		for i in 3:
			world.settle()
			await get_tree().physics_frame
			await get_tree().physics_frame
		if _through(ring, "roundabout"):
			done["roundabout"] += 1
		var near: Array = world.roads.nodes.values().filter(func(n: Dictionary) -> bool: return int(n.get("control", 0)) != 3 and (n.get("arms", []) as Array).size() > 2 and _far(n, ring) < 160.0)
		near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _far(a, ring) < _far(b, ring))
		for n: Dictionary in near.slice(0, 3):
			if _through(n, "junction"):
				done["junction"] += 1
				break
	for kind: String in gaps:
		var all: Array = gaps[kind]
		all.sort()
		var at := func(part: float) -> float: return float(all[int(part * (all.size() - 1))]) * 1000.0
		print("  %s: %d wheels, lowest %.0f, 1%% %.0f, 10%% %.0f, middle %.0f, 90%% %.0f, 99%% %.0f, highest %.0f mm" % [kind, all.size(), at.call(0.0), at.call(0.01), at.call(0.1), at.call(0.5), at.call(0.9), at.call(0.99), at.call(1.0)])
		check(float(at.call(0.01)) > -MOST * 1000.0 and float(at.call(0.99)) < MOST * 1000.0, "%s: 98 of 100 wheels within %.0f mm of the road" % [kind, MOST * 1000.0])
		check(float(at.call(0.0)) > -EVER * 1000.0 and float(at.call(1.0)) < EVER * 1000.0, "%s: none more than %.0f mm off it" % [kind, EVER * 1000.0])
	var list: Array = worst.values()
	list.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for w: Array in list.slice(0, 60 if Args.has("verbose") else 6):
		print("    ", w[1])
	check(int(done["roundabout"]) >= many * 3 / 4 and int(done["junction"]) >= many / 2, "%d roundabouts and %d junctions ridden through" % [done["roundabout"], done["junction"]])
	print("  %d wheels on a kerb left out" % over)
	if not walls.is_empty():
		print("  NOTE: the wall of a bridge stands in the way of wheels near ", walls)
	check(missing == 0, "%d places with no road below a wheel" % missing)
	print("JUNCTION RIDE TEST %s, %.0f s" % ["PASSED" if failures == 0 else "FAILED (%d)" % failures, (Time.get_ticks_msec() - began) / 1000.0])
	get_tree().quit(1 if failures > 0 else 0)


func _far(a: Dictionary, b: Dictionary) -> float:
	return Vector2(float(a["x"]) - float(b["x"]), float(a["z"]) - float(b["z"])).length()


## Roundabouts, a third from cities, a third from towns and the rest from villages as far as there are any.
func _rings(many: int) -> Array[Dictionary]:
	var by_place := {}
	for type in PLACES:
		by_place[type] = []
	for ring in 9:
		for ci in range(-ring, ring + 1):
			for cj in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring:
					continue
				var type := int(world.gen.get_place(ci, cj).get("type", 0))
				if not by_place.has(type) or (by_place[type] as Array).size() >= many:
					continue
				for node: Dictionary in world.gen.get_cell(ci, cj)["nodes"]:
					if int(node["control"]) == 3 and (node["arms"] as Array).size() > 2:
						by_place[type].append(node)
	var out: Array[Dictionary] = []
	while out.size() < many:
		var had := out.size()
		for type in PLACES:
			if not (by_place[type] as Array).is_empty() and out.size() < many:
				out.append((by_place[type] as Array).pop_front())
		if out.size() == had:
			break
	return out


## Every vehicle, by up to three ways: the first arm it may come from, and the ways out of there.
func _through(node: Dictionary, kind: String) -> bool:
	var id: Vector3i = node["id"] if node.has("id") else world.roads.nodes.find_key(node)
	var any := false
	for body: String in BODIES:
		var taken := 0
		for a: Array in node["arms"]:
			if taken > 0:
				break
			for b: Array in node["arms"]:
				if taken < 3 and a[0] != b[0] and _fits(a, b, body != "car") and _ride(id, a, b, kind, body):
					taken += 1
					any = true
	return any


func _fits(a: Array, b: Array, long: bool) -> bool:
	if not world.roads.roads.has(a[0]) or not world.roads.roads.has(b[0]):
		return false
	var da: Dictionary = world.roads.roads[a[0]]["data"]
	var db: Dictionary = world.roads.roads[b[0]]["data"]
	if (bool(da["one_way"]) and a[1]) or (bool(db["one_way"]) and not b[1]) or float(da["length"]) < 70.0:
		return false
	return not long or not (int(da["cls"]) == 2 or int(db["cls"]) == 2 or float(da["half_width"]) < 2.9 or float(db["half_width"]) < 2.9 or int(da["rank"]) == 4 or int(db["rank"]) == 4)


func _ride(id: Vector3i, a: Array, b: Array, kind: String, body: String) -> bool:
	var c := RoadCursor.new()
	c.roads = world.roads
	c.key = a[0]
	c.forward = not a[1]
	c.plan = {id: [b[0], b[1]]}
	c.set_along(c.length() - 1.0 if c.forward else 1.0)
	var question := TurnWay.ask(c, -1, true)
	if question.is_empty():
		return false
	var car := TrafficCar.new()
	car.setup(world.traffic, BODIES[body], Color.WHITE, body == "lorry")
	var way := TurnWay.make(world.gen, question, car.body)
	if way == null or way.awkward or way.clear < 0.0:
		car.free()
		return false
	world.traffic.add_child(car)
	var before := minf(way.lead - float(car.body["rear"]) + BEFORE + (RUN_IN if body == "lorry" else 0.0), c.length() - 25.0)
	c.set_along(c.length() - before if c.forward else before)
	car.cursor = c
	car.lane = car._lane()
	car.lane_home = car.lane
	car.lane_target = car.lane
	car.snap()
	car._next_from = c.key # after snap(), which forgets the way
	car._next_forward = c.forward
	car._next = way
	var turned := false
	var after := 0.0
	var says := "%s at (%.0f, %.0f), %s" % [kind, float(world.roads.nodes[id]["x"]), float(world.roads.nodes[id]["z"]), body]
	for k in 1000:
		if car.turn != null:
			turned = true
			car.turn_s += STEP
		elif not car.cursor.advance(STEP):
			break
		else:
			after += STEP if turned else 0.0
		if after > 10.0:
			break
		if not turned and car.turn == null and car.cursor.key != a[0]:
			break # drove past the turn: counts as not ridden through
		car._pose(STEP, STEP / 8.0, true)
		_feel(car, kind, body, "%s, %s" % [says, "in the turn" if car.turn != null else ("after it" if turned else "before it")], k * STEP)
	car.free()
	return turned


func _feel(car: TrafficCar, kind: String, body: String, says: String, gone: float) -> void:
	var wheels: Array[Vector3] = []
	for a: Dictionary in VehicleSpecs.axles(car.spec):
		for side: float in [-0.5, 0.5]:
			wheels.append(car.global_transform * Vector3(float(a["track"]) * side, 0.0, a["z"]))
	var where := "in the turn" if car.in_junction() else "on the road"
	_look(wheels, "%s, %s, %s" % [kind, body, where], says)
	if car.trailer != null and gone > RUN_IN:
		wheels.clear()
		for z: float in car.trailer.spec["axles"]:
			for side: float in [-0.5, 0.5]:
				wheels.append(car.trailer.global_transform * Vector3(float(car.trailer.spec["track"]) * side, 0.0, z))
		_look(wheels, "%s, trailer, %s" % [kind, where], says + ", trailer")


func _look(wheels: Array[Vector3], group: String, says: String) -> void:
	var space := world.get_world_3d().direct_space_state
	if not gaps.has(group):
		gaps[group] = []
	for i in wheels.size():
		var p := wheels[i]
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.8, p + Vector3.DOWN * 1.5, 1))
		if hit.is_empty():
			missing += 1
			continue
		var gap := p.y - (hit["position"] as Vector3).y
		if gap < -0.3 and "/Bridges/" in str((hit["collider"] as Node).get_path()):
			var spot := Vector2i(roundi((p.x + world.origin_x) / 8.0) * 8, roundi((p.z + world.origin_z) / 8.0) * 8)
			walls[spot] = int(walls.get(spot, 0)) + 1 # the wall of a bridge, not its road
			continue
		if absf(gap) > MOST and float(ruler.past(p.x + world.origin_x, p.z + world.origin_z)[0]) > 0.0:
			over += 1 # up on a kerb: what may touch those is for the test of turns
			continue
		gaps[group].append(gap)
		if absf(gap) > MOST * 0.8:
			if absf(gap) > float(worst.get(says, [0.0])[0]):
				worst[says] = [absf(gap), "%+.0f mm, wheel %d at (%.1f, %.1f), %s" % [gap * 1000.0, i, p.x + world.origin_x, p.z + world.origin_z, says + _about(p, hit)]]


## What the world says about a place, to find out why a wheel stands wrong there.
func _about(p: Vector3, hit: Dictionary) -> String:
	if not Args.has("verbose"):
		return ""
	var s := world.gen.surface_at(p.x + world.origin_x, p.z + world.origin_z)
	return " | past the edge %s; surface %d, class %.0f, %.2f of %.2f m, road %.3f, solid %.3f, wheel %.3f, on %s" % [ruler.past(p.x + world.origin_x, p.z + world.origin_z), s[0], s[1], s[4], s[3], s[6], hit["position"].y, p.y, (hit["collider"] as Node).get_path()]
