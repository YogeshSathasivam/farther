extends Node
## Checks the road network and the settlements of a piece of the world: every road
## ends at the junctions that know of it, everything can be reached by road, streets
## are not too steep, buildings stand clear of roads and of each other, and every
## city has what it needs.
##   godot --headless --path . res://tests/network_test.tscn [-- --seed=7 --reach=4]

const Pace := preload("res://tests/pace.gd")
const CITY_NEEDS := ["hospital", "bus_depot", "depot", "fuel", "parking", "bus_stop", "taxi_rank"]

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _corners(l: Dictionary, trim: float) -> PackedVector2Array:
	var yaw := float(l["yaw"])
	var f := Vector2(sin(yaw), cos(yaw)) * (float(l["d"]) * 0.5 - trim)
	var s := Vector2(cos(yaw), -sin(yaw)) * (float(l["w"]) * 0.5 - trim)
	var c := Vector2(float(l["x"]), float(l["z"]))
	return PackedVector2Array([c + f + s, c + f - s, c - f - s, c - f + s])


func _apart(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for pair: Array in [[a, b], [b, a]]:
		var p: PackedVector2Array = pair[0]
		var q: PackedVector2Array = pair[1]
		for i in 2:
			var axis := (p[i + 1] - p[i]).normalized()
			var lo0 := INF
			var hi0 := -INF
			var lo1 := INF
			var hi1 := -INF
			for k in 4:
				lo0 = minf(lo0, axis.dot(p[k]))
				hi0 = maxf(hi0, axis.dot(p[k]))
				lo1 = minf(lo1, axis.dot(q[k]))
				hi1 = maxf(hi1, axis.dot(q[k]))
			if hi0 <= lo1 or hi1 <= lo0:
				return true
	return false


func _ready() -> void:
	var world_seed := int(Args.number("seed", 20261224.0))
	var reach := int(Args.number("reach", 4.0))
	var gen := WorldGen.new()
	gen.set_seed(world_seed)
	var places := Places.new(gen)
	var cells := {}
	var roads := {}
	var nodes := {}
	var worst := 0.0
	var total := 0.0
	var ahead := 0.0
	var first := 0.0
	for cj in range(-reach, reach + 1):
		for ci in range(-reach, reach + 1):
			# In the game this is done long before, in its own time: see RoadStreamer.update.
			var t := Time.get_ticks_usec()
			gen.motorways_ahead((ci + 0.5) * 3000.0, (cj + 0.5) * 3000.0, 3000.0)
			ahead = maxf(ahead, (Time.get_ticks_usec() - t) / 1000.0)
			t = Time.get_ticks_usec()
			var c := places.cell(Vector2i(ci, cj))
			var ms := (Time.get_ticks_usec() - t) / 1000.0
			if cells.is_empty():
				first = ms
			else:
				worst = maxf(worst, ms)
			total += ms
			cells[Vector2i(ci, cj)] = c
			for n: Dictionary in c["nodes"]:
				nodes[n["id"]] = n
			for k: int in c["roads"]:
				roads[Vector3i(ci, cj, k)] = gen.get_road(ci, cj, k)
	print("World %d: %d roads, %d junctions; a cell takes %.1f ms, at most %.1f, the very first %.1f, and motorways before a cell at most %.1f" % [world_seed, roads.size(), nodes.size(), total / cells.size(), worst, first, ahead])
	check(worst < 300.0 * Pace.of_machine(), "no cell takes long to work out")
	# With nothing known yet it has the hubs and the lines of all roads round about to lay out as well. That only happens
	# behind the loading screen or in the dark of a jump, and on another thread.
	check(first + ahead < 700.0 * Pace.of_machine(), "the very first cell of a world, with its motorways, does not take too long either (%.0f ms)" % (first + ahead))

	# Ends and arms agree.
	var bad_ends := 0
	var unnamed := 0
	var links := {}
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		for end: String in ["a_node", "b_node"]:
			var id: Vector3i = d[end]
			if not nodes.has(id):
				continue # in a cell outside the piece looked at
			if int(nodes[id]["district"]) > 0 and int(d["a_type" if end == "a_node" else "b_type"]) < 1:
				unnamed += 1
			if not (nodes[id]["arms"] as Array).has([key, end == "a_node"]):
				bad_ends += 1
			links.get_or_add(id, []).append([d["b_node" if end == "a_node" else "a_node"], key])
	for id: Vector3i in nodes:
		for arm: Array in nodes[id]["arms"]:
			var k: Vector3i = arm[0]
			if cells.has(Vector2i(k.x, k.y)) and not roads.has(k):
				bad_ends += 1
	check(unnamed == 0, "every road says what kind of place it leads into (%d do not)" % unnamed)
	check(bad_ends == 0, "every road and its junctions know each other (%d do not)" % bad_ends)

	# How much hangs together: from the biggest place outwards. Places at the edge may hang on outside roads.
	var seen := {}
	var parts: Array = []
	for start: Vector3i in links:
		if seen.has(start):
			continue
		var size := 0
		var queue: Array[Vector3i] = [start]
		seen[start] = parts.size()
		while not queue.is_empty():
			var id: Vector3i = queue.pop_back()
			size += 1
			for link: Array in links.get(id, []):
				if not seen.has(link[0]):
					seen[link[0]] = parts.size()
					queue.append(link[0])
		parts.append(size)
	var cut := 0
	for c: Vector2i in cells:
		for p: Dictionary in cells[c]["places"]:
			# Every street of a place hangs together.
			var part: int = seen.get(p["node"], -1)
			for n: Dictionary in cells[c]["nodes"]:
				if (n["id"] as Vector3i).z / 8192 == int(p["slot"]) and n["exists"] and not (n["arms"] as Array).is_empty() and int(n["district"]) > 0 and seen.get(n["id"], -2) != part:
					cut += 1
	check(cut == 0, "no street is cut off from its town (%d are)" % cut)
	parts.sort()
	print("    %d separate networks, the largest with %d of %d junctions" % [parts.size(), parts[-1] if not parts.is_empty() else 0, links.size()])

	# Grades.
	var steep := [0, 0]
	var count := [0, 0]
	var top := 0.0
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		var ys: PackedFloat32Array = d["y"]
		var pts: PackedFloat64Array = d["points"]
		var which := 1 if d["in_town"] else 0
		count[which] += 1
		var most := 0.0
		for i in range(2, ys.size() - 2):
			var run := Vector2(pts[i * 2 + 2] - pts[i * 2 - 2], pts[i * 2 + 3] - pts[i * 2 - 1]).length()
			if run > 4.0:
				most = maxf(most, absf(ys[i + 1] - ys[i - 1]) / run)
		if most > 0.14:
			steep[which] += 1
		if which == 1:
			top = maxf(top, most)
	print("    steeper than 14%%: %d of %d open roads, %d of %d streets (worst %.0f%%)" % [steep[0], count[0], steep[1], count[1], top * 100.0])
	check(steep[1] <= count[1] / 50, "streets are not too steep")

	# Lots stand clear.
	var lots := 0
	var on_road := 0
	var on_lot := 0
	for c: Vector2i in cells:
		var grid := {}
		for l: Dictionary in (cells[c]["lots"] as Array) + (cells[c]["facilities"] as Array):
			if l["use"] in [LotUse.BUS_STOP, LotUse.TAXI_RANK]:
				continue
			lots += 1
			var shape := _corners(l, 0.6)
			for p in shape:
				var hit := gen.nearest_road(p.x, p.y, 12.0)
				if hit.get("found", false) and roads.has(hit["key"]) and float(hit["dist"]) < float(roads[hit["key"]]["half_width"]):
					on_road += 1
					break
			var at := Vector2i(int(floor(float(l["x"]) / 150.0)), int(floor(float(l["z"]) / 150.0)))
			for dj in range(-1, 2):
				for di in range(-1, 2):
					for o: PackedVector2Array in grid.get(at + Vector2i(di, dj), []):
						if not _apart(shape, o):
							on_lot += 1
			grid.get_or_add(at, []).append(shape)
	check(on_road <= lots / 500, "buildings stand clear of roads (%d of %d do not)" % [on_road, lots])
	check(on_lot <= lots / 500, "and of each other (%d do not)" % on_lot)

	# What every city has, and that its facilities are on roads that are there.
	var lost := 0
	var kinds := {}
	for c: Vector2i in cells:
		var have := {}
		for f: Dictionary in cells[c]["facilities"]:
			kinds[f["kind"]] = int(kinds.get(f["kind"], 0)) + 1
			if (f["id"] as Vector3i).z < 8192:
				have[f["kind"]] = true
			var k: Vector3i = f["road"]
			if cells.has(Vector2i(k.x, k.y)) and (not roads.has(k) or float(f["along"]) < -1.0 or float(f["along"]) > float(roads[k]["length"]) + 1.0):
				lost += 1
				print("    not on a road: %s %s along %.1f of %s" % [f["kind"], f["id"], f["along"], [k, roads[k]["length"]] if roads.has(k) else [k, "missing"]])
		var place: Dictionary = cells[c]["place"]
		if not place.is_empty() and int(place["type"]) == 3:
			for need: String in CITY_NEEDS:
				check(have.has(need), "%s has a %s" % [place["name"], need.replace("_", " ")])
			var stadium := false
			for l: Dictionary in cells[c]["lots"]:
				stadium = stadium or int(l["use"]) == LotUse.STADIUM
			check(stadium, "%s has a stadium" % place["name"])
	check(lost == 0, "every facility is on a road (%d are not)" % lost)
	print("    ", kinds)
	print("NETWORK TEST PASSED" if failures == 0 else "NETWORK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
