extends SceneTree
## Checks that every place can be reached by road: cars to every facility of the
## settlements in a piece of the world, buses and lorries to theirs without
## squeezing through lanes, and long ways across country, which must be quick to find.
##   godot --headless --path . -s tests/route_test.gd [-- --seed=7 --reach=2]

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


func _init() -> void:
	gen = WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20261224.0)))
	var reach := int(Args.number("reach", 2.0))
	var places := Places.new(gen)
	var asked := [0, 0, 0]
	var lost := [0, 0, 0]
	var narrow := [0, 0, 0]
	var broken := 0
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
	check(broken == 0, "the roads of a way follow on from each other (%d do not)" % broken)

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
					check(ms < 60.0, "finding a long way again is quick")
	print("ROUTE TEST PASSED" if failures == 0 else "ROUTE TEST FAILED (%d)" % failures)
	quit(1 if failures > 0 else 0)
