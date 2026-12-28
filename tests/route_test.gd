extends Node
## Checks that every place can be reached by road: cars to every facility of the
## settlements in a piece of the world, buses and lorries to theirs without
## squeezing through lanes, and long ways across country, which must be quick to find.
## Also asks the navigator for the way to chosen points, and for its advice on lanes.
##   godot --headless --path . res://tests/route_test.tscn [-- --seed=7 --reach=2]

const Pace := preload("res://tests/pace.gd")
const FOR_BUS := ["bus_depot", "station", "bus_stop"]
const FOR_TRUCK := ["depot", "fuel"]

var failures := 0
var gen: WorldGen


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## Whether the legs of a route follow on from each other, and keep to one-way roads.
func _joined(way: Dictionary) -> bool:
	var legs: Array = way["legs"]
	for i in legs.size():
		var leg: Dictionary = legs[i]
		var k: Vector3i = leg["key"]
		var d := gen.get_road(k.x, k.y, k.z)
		if d.is_empty() or (bool(d["one_way"]) and not leg["forward"]):
			return false
		if leg["to"] != d["b_node" if leg["forward"] else "a_node"]:
			return false
		if i > 0 and legs[i - 1]["to"] != d["a_node" if leg["forward"] else "b_node"]:
			return false
	return true


func _ready() -> void:
	gen = WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20261224.0)))
	var reach := int(Args.number("reach", 2.0))
	var places := Places.new(gen)
	var asked := [0, 0, 0]
	var lost := [0, 0, 0]
	var narrow := [0, 0, 0]
	var broken := 0
	var steep := 0 # ways of a lorry with a hill of more than 13 %
	var hills_wrong := 0
	var middles: Array = []
	var roadless := 0
	var slowest := 0.0
	for cj in range(-reach, reach + 1):
		for ci in range(-reach, reach + 1):
			var c := places.cell(Vector2i(ci, cj))
			if not gen.get_place(ci, cj).is_empty() and (gen.get_node(ci, cj).get("arms", []) as Array).is_empty():
				roadless += 1
			for p: Dictionary in c["places"]:
				var node := gen.get_node(ci, cj) if int(p["slot"]) == 0 else {}
				if node.is_empty() or (node["arms"] as Array).is_empty():
					continue
				var arm: Array = node["arms"][0]
				var from: Vector3i = arm[0]
				middles.append([from, bool(arm[1]), Vector2(float(p["x"]), float(p["z"])), p["name"], int(p["type"])])
				for f: Dictionary in c["facilities"]:
					if (f["id"] as Vector3i).z >= 8192:
						continue
					var kind := String(f["kind"])
					for profile in 3:
						if (profile == 1 and not kind in FOR_BUS) or (profile == 2 and not kind in FOR_TRUCK):
							continue
						asked[profile] += 1
						var t := Time.get_ticks_usec()
						var way := gen.plan_route(from, 0.0 if arm[1] else 1.0e9, arm[1], f["road"], float(f["along"]), 0, Vector3i(0, 0, -1), profile, 45.0, 1.0)
						slowest = maxf(slowest, (Time.get_ticks_usec() - t) / 1000.0)
						if way.has("error"):
							lost[profile] += 1
							continue
						if not _joined(way):
							broken += 1
						var most := 0.0
						for leg: Dictionary in way["legs"]:
							most = maxf(most, float(leg["climb"]))
						if not is_equal_approx(most, float(way["climb"])):
							hills_wrong += 1
						if profile == 2 and maxf(float(way["climb"]), float(way["drop"])) > 0.13:
							steep += 1
						for i in (way["legs"] as Array).size() - 1:
							if int(way["legs"][i]["rank"]) == 4:
								narrow[profile] += 1
								break
	print("%d places; %d ways by car, %d by bus, %d by lorry; the slowest took %.0f ms to find" % [middles.size(), asked[0], asked[1], asked[2], slowest])
	for profile in 3:
		var who: String = ["car", "bus", "lorry"][profile]
		check(asked[profile] > 0 and lost[profile] == 0, "every facility can be reached by %s (%d cannot)" % [who, lost[profile]])
		if profile > 0:
			check(narrow[profile] <= asked[profile] / 20, "a %s need not go through narrow lanes (%d ways do)" % [who, narrow[profile]])
	check(roadless == 0, "every place that can be chosen has a road (%d have none)" % roadless)
	check(hills_wrong == 0, "a way knows its steepest climb (%d do not)" % hills_wrong)
	print("    %d of %d ways of a lorry have a hill of more than 13 %%" % [steep, asked[2]])
	check(broken == 0, "the roads of a way follow on from each other (%d do not)" % broken)

	_lanes()
	_long_ones(places, middles)
	_points(places, middles + _city(places, middles, reach))

	# Across country, there and back again: the second time everything is known already.
	middles.sort_custom(func(a: Array, b: Array) -> bool: return (a[2] as Vector2).x < (b[2] as Vector2).x)
	if middles.size() >= 2:
		var a: Array = middles[0]
		var cell := Vector2i(int(floor((a[2] as Vector2).x / 3000.0)), int(floor((a[2] as Vector2).y / 3000.0)))
		var goal := {}
		for step in 40: # the first place of any size about thirty kilometres to the east
			var at := cell + Vector2i(10 + step / 5, step % 5 - 2)
			var n := gen.get_node(at.x, at.y)
			if n.get("exists", false) and int(n["type"]) in [1, 2, 3] and not (n["arms"] as Array).is_empty():
				goal = {"cell": at, "x": float(n["x"]), "z": float(n["z"])}
				break
		if not goal.is_empty():
			var fresh := WorldGen.new()
			fresh.set_seed(int(Args.number("seed", 20261224.0))) # get_seed gives it stirred
			for pass_no in 2:
				var t := Time.get_ticks_usec()
				var way := fresh.plan_route(a[0], 0.0 if a[1] else 1.0e9, a[1], Vector3i.ZERO, 0.0, 0, Vector3i(goal["cell"].x, goal["cell"].y, 0), 0, 45.0, 1.0)
				var ms := (Time.get_ticks_usec() - t) / 1000.0
				if way.has("error"):
					check(false, "a long way across country: " + String(way["error"]))
					break
				print("    %.1f km by road, %.0f minutes, %d roads: %.0f ms to find%s" % [float(way["length"]) / 1000.0, float(way["time"]) / 60.0, (way["legs"] as Array).size(), ms, " with nothing known" if pass_no == 0 else " again"])
				if pass_no == 1:
					check(ms < 60.0 * Pace.of_machine(), "finding a long way again is quick")
	print("ROUTE TEST PASSED" if failures == 0 else "ROUTE TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The advice on lanes, for roads made up here: from left to right, whichever side traffic keeps to.
func _lanes() -> void:
	var said := func(count: int, open: Array, way: int, side: float) -> String:
		var parts: Array = []
		for l: Dictionary in Navigator.lane_advice(count, open, way, side):
			parts.append("".join((l["ways"] as Array).map(func(w: int) -> String: return "<^>"[w + 1])) + ("*" if l["good"] else ""))
		return " ".join(parts)
	var right: Array = [[2, [-1, 0, 1], -1, "<^* ^>"], [2, [-1, 0, 1], 1, "<^ ^>*"], [3, [-1, 0, 1], 1, "<^ ^ ^>*"], [2, [-1, 1], -1, "<* >"], [2, [-1, 0, 1], 0, ""], [2, [-1, 0, 1], 3, "<^* ^>"], [3, [-1, 1], 1, "< < >*"]]
	var wrong := 0
	for r: Array in right:
		if said.call(r[0], r[1], r[2], 1.0) != r[3]:
			wrong += 1
			print("    %d lanes, going %d: \"%s\", not \"%s\"" % [r[0], r[2], said.call(r[0], r[1], r[2], 1.0), r[3]])
	# Where people keep left the lane by the kerb is the left one.
	if said.call(2, [-1, 0, 1], -1, -1.0) != "<^* ^>" or said.call(3, [0, 1], 1, -1.0) != "^ ^ ^>*":
		wrong += 1
	check(wrong == 0, "advice on lanes is right (%d wrong)" % wrong)


## A lorry with a trailer is led round the corners it does not fit, as long as there is another way.
func _long_ones(places: Places, middles: Array) -> void:
	var plan := TrailerSpecs.get_spec("box")
	var bogie := float(TrailerSpecs.sim_config(plan, 0.0)["bogie"])
	var body := TurnWay.body_of(VehicleSpecs.SPECS["lorry"], bogie - (plan["pin"] as Vector3).z, maxf(float(plan["length"]) * 0.5 - bogie, 0.3), float(plan["width"]))
	var before := 0
	var after := 0
	var least := 0
	var slowest := 0.0
	var ways := 0
	for m: Array in middles:
		for f: Dictionary in places.facilities_near((m[2] as Vector2).x, (m[2] as Vector2).y, 2500.0, FOR_TRUCK).slice(0, 8):
			var dest := {"road": f["road"], "along": f["along"], "side": 0, "node": Vector3i(0, 0, -1), "type": 0, "name": ""}
			var plain := Navigator._plan(gen, places, m[0], 0.0 if m[1] else 1.0e9, m[1], dest, 2, 45.0, 1.0)
			var t := Time.get_ticks_usec()
			var way := Navigator._plan(gen, places, m[0], 0.0 if m[1] else 1.0e9, m[1], dest, 2, 45.0, 1.0, body)
			slowest = maxf(slowest, (Time.get_ticks_usec() - t) / 1000.0)
			if plain.has("error") or way.has("error"):
				continue
			ways += 1
			before += Navigator._tight_turns(gen, plain["legs"], body, 1.0, [])
			var left: Array = []
			after += Navigator._tight_turns(gen, way["legs"], body, 1.0, left)
			# How few there are if one looks for as long as it takes: what is left then has no other way.
			var tight: Array = []
			var best := plain
			for attempt in 15:
				if Navigator._tight_turns(gen, best["legs"], body, 1.0, tight) == 0:
					break
				best = gen.plan_route(m[0], 0.0 if m[1] else 1.0e9, m[1], f["road"], float(f["along"]), 0, Vector3i(0, 0, -1), 2, 45.0, 1.0, tight)
			least += Navigator._tight_turns(gen, best["legs"], body, 1.0, [])
			if Args.has("verbose"):
				for turn: Array in left:
					print("      a lorry is still led from %s to %s, near %s" % [turn[0], turn[2], m[3]])
	print("    %d ways of a lorry with a trailer: %d corners too tight for it without looking, %d with; the slowest took %.0f ms" % [ways, before, after, slowest])
	check(ways > 0 and after < before and after <= least, "a lorry with a trailer is led round corners it does not fit (%d of %d are left, %d have no other way)" % [after, before, least])


## The nearest city outside the piece looked at, if there is none in it: villages have no lanes to choose.
func _city(places: Places, middles: Array, reach: int) -> Array:
	if middles.any(func(m: Array) -> bool: return m[4] == 3):
		return []
	for r in range(reach + 1, reach + 12):
		for cj in range(-r, r + 1):
			for ci in range(-r, r + 1):
				if maxi(absi(ci), absi(cj)) != r or int(gen.get_place(ci, cj).get("type", 0)) != 3:
					continue
				for p: Dictionary in places.cell(Vector2i(ci, cj))["places"]:
					var arms: Array = gen.get_node(ci, cj).get("arms", [])
					if int(p["slot"]) == 0 and not arms.is_empty():
						return [[arms[0][0], bool(arms[0][1]), Vector2(float(p["x"]), float(p["z"])), p["name"], 3]]
	return []


## Asks the navigator itself, as the map does, for the way to facilities and to spots beside no road.
func _points(places: Places, middles: Array) -> void:
	var world := World.new()
	world.gen = gen
	world.places = places
	var nav := Navigator.new()
	nav.world = world
	nav.on_road = true
	var asked := 0
	var lost := 0
	var astray := 0
	var advised := 0
	var odd := 0
	for m: Array in middles:
		var key: Vector3i = m[0]
		var middle: Vector2 = m[2]
		var d := gen.get_road(key.x, key.y, key.z)
		var roads := RoadStreamer.new()
		roads.roads[key] = {"data": d, "n": (d["points"] as PackedFloat64Array).size() / 2}
		nav.cursor.roads = roads
		nav.cursor.key = key
		nav.cursor.forward = m[1]
		nav.cursor.idx = 0.0 if m[1] else float((d["points"] as PackedFloat64Array).size() / 2 - 1)
		var points: Array = [{"x": middle.x + 640.0, "z": middle.y - 410.0}, {"x": middle.x - 520.0, "z": middle.y + 380.0, "name": "a spot"}]
		for f: Dictionary in places.facilities_near(middle.x, middle.y, 1400.0, ["fuel", "parking"]).slice(0, 6):
			points.append({"x": f["x"], "z": f["z"], "name": f["name"], "kind": f["kind"], "road": f["road"], "along": f["along"], "side": f["side"]})
		for p: Dictionary in points:
			asked += 1
			nav.go_to_point(p)
			WorkerThreadPool.wait_for_task_completion(nav._task)
			nav._task = -1
			var way := nav._result
			if way.has("error") or not way.has("legs"):
				lost += 1
				continue
			var goal: Vector3i = p["road"] if p.has("road") else gen.nearest_road(float(p["x"]), float(p["z"]), 3000.0)["key"]
			var legs: Array = way["legs"]
			if legs[-1]["key"] != goal or not _joined(way) or String(way["steps"][-1]["text"]) == "":
				astray += 1
			for step: Dictionary in way["steps"]:
				var advice: Array = step.get("lanes", [])
				if advice.is_empty():
					continue
				advised += 1
				var good := 0
				for l: Dictionary in advice:
					if l["good"]:
						good += 1
						if int(step["way"]) != 3 and not (l["ways"] as Array).has(int(step["way"])):
							odd += 1
				if good == 0 or good == advice.size() or advice.size() != int(legs[int(step["leg"])]["lanes"]):
					odd += 1
		nav.cursor.roads = null
		roads.free()
	check(asked > 0 and lost == 0, "the way to a chosen point is found (%d of %d are not)" % [lost, asked])
	check(astray == 0, "and ends on the road beside that point (%d do not)" % astray)
	check(advised > 0 and odd == 0, "lanes are advised where it matters (%d times, %d of them odd)" % [advised, odd])
	nav.free()
	world.free()
