extends SceneTree
## Checks the motorways of a piece of the world: gentle enough for their speed, clear of
## the roads that cross them, joined to those by slip roads, and quicker than the old road.
##   godot --headless --path . -s tests/motorway_test.gd [-- --seed=7 --reach=8 --verbose]

const Pace := preload("res://tests/pace.gd")
var failures := 0
var gen: WorldGen
var _noted := {}


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## With --verbose: where something is wrong, once for each road.
func _note(key: Vector3i, what: String, i: int, n: int, at: Vector2) -> void:
	if Args.has("verbose") and not _noted.has([key, what.left(5)]):
		_noted[[key, what.left(5)]] = true
		print("      %s: %s at point %d of %d, %v" % [key, what, i, n, at])


func _init() -> void:
	gen = WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20261224.0)))
	var reach := int(Args.number("reach", 8.0))
	var roads := {}
	var nodes := {}
	var worst := 0.0
	var first := 0.0
	var total := 0.0
	var count := 0
	for cj in range(-reach, reach + 1):
		for ci in range(-reach, reach + 1):
			if count > 0:
				gen.motorways_ahead((ci + 0.5) * 3000.0, (cj + 0.5) * 3000.0, 3000.0) # as in the game; network_test times this too
			var t := Time.get_ticks_usec()
			var c := gen.get_cell(ci, cj)
			var ms := (Time.get_ticks_usec() - t) / 1000.0
			if count == 0:
				first = ms
			else:
				worst = maxf(worst, ms)
			total += ms
			count += 1
			for n: Dictionary in c["nodes"]:
				nodes[n["id"]] = n
			for k: int in c["roads"]:
				roads[Vector3i(ci, cj, k)] = gen.get_road(ci, cj, k)
	print("%d cells, %.1f ms each, at most %.1f" % [count, total / count, worst])
	check(worst < 300.0 * Pace.of_machine() and first < 700.0 * Pace.of_machine(), "no cell takes long to work out (the first %.0f ms, see network_test, the others %.0f)" % [first, worst])
	var length := {2: 0.0, 3: 0.0}
	var pieces := {2: 0, 3: 0}
	var steep := {2: 0.0, 3: 0.0}
	var tight := {2: INF, 3: INF}
	var where := {2: Vector2.ZERO, 3: Vector2.ZERO}
	var jump := 0.0
	var loose := 0
	var wrong := 0
	var merges := 0
	var rounds := {}
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		var kind := int(d["kind"])
		for end: String in ["a_node", "b_node"]:
			var id: Vector3i = d[end]
			if not nodes.has(id):
				continue
			var n: Dictionary = nodes[id]
			if kind == 2 or kind == 3 or int(n["control"]) == 4:
				if not (n["arms"] as Array).has([key, end == "a_node"]):
					loose += 1
			if kind == 3 and int(n["control"]) == 3:
				rounds[id] = true
			if kind == 2 or kind == 3:
				var pts: PackedFloat64Array = d["points"]
				var at := 0 if end == "a_node" else pts.size() / 2 - 1
				var y: float = (d["y"] as PackedFloat32Array)[at]
				if int(n["control"]) == 4:
					merges += 1
				elif kind == 2:
					jump = maxf(jump, absf(y - float(n["y"])))
		if kind != 2 and kind != 3:
			continue
		pieces[kind] += 1
		length[kind] += float(d["length"])
		if kind == 3 and not d["one_way"]:
			wrong += 1
		var pts: PackedFloat64Array = d["points"]
		var ys: PackedFloat32Array = d["y"]
		for i in range(2, ys.size() - 2):
			var a := Vector2(pts[i * 2 - 4], pts[i * 2 - 3])
			var b := Vector2(pts[i * 2], pts[i * 2 + 1])
			var c := Vector2(pts[i * 2 + 4], pts[i * 2 + 5])
			var grade := absf(ys[i + 1] - ys[i - 1]) / maxf(Vector2(pts[i * 2 + 2], pts[i * 2 + 3]).distance_to(Vector2(pts[i * 2 - 2], pts[i * 2 - 1])), 0.1)
			steep[kind] = maxf(steep[kind], grade)
			if grade > (0.052 if kind == 2 else 0.09):
				_note(key, "steep %.1f %%" % (grade * 100.0), i, ys.size(), b)
				if Args.has("dump"):
					var g := PackedFloat32Array()
					for q in range(maxi(i - 14, 0), mini(i + 15, ys.size())):
						g.append(snappedf(ys[q], 0.01))
					print("        ends ", nodes.get(d["a_node"], {}).get("control"), " ", nodes.get(d["b_node"], {}).get("control"), " levels ", nodes.get(d["a_node"], {}).get("y"), " ", nodes.get(d["b_node"], {}).get("y"), " length ", d["length"], " ", g)
			var turn := absf((b - a).angle_to(c - b))
			var radius := (a.distance_to(b) + b.distance_to(c)) * 0.5 / maxf(turn, 0.00001)
			if radius < (380.0 if kind == 2 else 22.0):
				_note(key, "tight %.0f m" % radius, i, ys.size(), b)
			if radius < tight[kind]:
				tight[kind] = radius
				where[kind] = b
	print("    motorways: %d pieces, %.1f km; slip roads: %d, %.1f km; %d roundabouts at their ends" % [pieces[2], length[2] / 1000.0, pieces[3], length[3] / 1000.0, rounds.size()])
	check(pieces[2] > 0 and pieces[3] > 0, "there are motorways, and ways on and off them")
	check(loose == 0, "every piece hangs together (%d ends do not)" % loose)
	check(wrong == 0, "slip roads run one way")
	check(steep[2] < 0.052, "motorways are nowhere steep (at most %.1f %%)" % (steep[2] * 100.0))
	check(steep[3] < 0.09, "slip roads can be climbed by a full lorry (at most %.1f %%)" % (steep[3] * 100.0))
	check(tight[2] > 380.0, "motorways bend gently (tightest %.0f m, at %v)" % [tight[2], where[2]])
	check(tight[3] > 22.0, "slip roads can be driven round (tightest %.0f m, at %v)" % [tight[3], where[3]])

	# Whatever crosses a motorway passes well over or under it.
	var squares := {}
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		if int(d["kind"]) != 2:
			continue
		var pts: PackedFloat64Array = d["points"]
		for i in pts.size() / 2 - 1:
			squares.get_or_add(Vector2i(int(floor(pts[i * 2] / 64.0)), int(floor(pts[i * 2 + 1] / 64.0))), []).append([key, i])
	var crossings := 0
	var low := INF
	var low_at := Vector2.ZERO
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		if int(d["kind"]) == 2 or int(d["kind"]) == 3:
			continue
		var pts: PackedFloat64Array = d["points"]
		var ys: PackedFloat32Array = d["y"]
		for i in ys.size() - 1:
			var a := Vector2(pts[i * 2], pts[i * 2 + 1])
			var b := Vector2(pts[i * 2 + 2], pts[i * 2 + 3])
			var sq := Vector2i(int(floor(a.x / 64.0)), int(floor(a.y / 64.0)))
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					for o: Array in squares.get(sq + Vector2i(dx, dz), []):
						var m: Dictionary = roads[o[0]]
						if m["a_node"] in [d["a_node"], d["b_node"]] or m["b_node"] in [d["a_node"], d["b_node"]]:
							continue # both end on the same roundabout
						var mp: PackedFloat64Array = m["points"]
						var j: int = o[1]
						var hit: Variant = Geometry2D.segment_intersects_segment(a, b, Vector2(mp[j * 2], mp[j * 2 + 1]), Vector2(mp[j * 2 + 2], mp[j * 2 + 3]))
						if hit == null:
							continue
						crossings += 1
						var gap := absf(ys[i] - (m["y"] as PackedFloat32Array)[j])
						if gap < 5.2:
							_note(key, "%.1f m from motorway %s point %d of %d, road of kind %d" % [gap, o[0], j, (m["y"] as PackedFloat32Array).size(), int(d["kind"])], i, ys.size(), hit)
						if gap < low:
							low = gap
							low_at = hit
	# Nothing of a slip road may stand up in a lane of the motorway it leaves, and beside its paving it rises no steeper than a bank.
	var pokes := 0
	var step := 0.0
	var in_lane := 0
	var looked := 0
	for key: Vector3i in roads:
		if int(roads[key]["kind"]) != 3:
			continue
		for from in range(0, (roads[key]["y"] as PackedFloat32Array).size() - 1, 32):
			var made := gen.build_road_section(key.x, key.y, key.z, from, from + 32, 1)
			if not made.has("vertices"):
				continue
			for v: Vector3 in made["vertices"]:
				var x := v.x + float(made["origin_x"])
				var z := v.z + float(made["origin_z"])
				var near: Array = []
				for q in 9:
					near.append_array(squares.get(Vector2i(int(floor(x / 64.0)) + q % 3 - 1, int(floor(z / 64.0)) + q / 3 - 1), []))
				for o: Array in near:
					var m: Dictionary = roads[o[0]]
					if int(m["kind"]) != 2:
						continue
					var mp: PackedFloat64Array = m["points"]
					var i: int = o[1]
					var a := Vector2(mp[i * 2], mp[i * 2 + 1])
					var way := Vector2(mp[i * 2 + 2], mp[i * 2 + 3]) - a
					var t := (Vector2(x, z) - a).dot(way) / way.length_squared()
					var off := (Vector2(x, z) - a).cross(way.normalized()) * -1.0
					var paved := lerpf((m["right"] if off > 0.0 else m["left"])[i], (m["right"] if off > 0.0 else m["left"])[i + 1], clampf(t, 0.0, 1.0))
					if t < 0.0 or t > 1.0 or absf(off) > paved + 2.0:
						continue
					looked += 1
					var level := lerpf(m["y"][i], m["y"][i + 1], t) + lerpf(m["bank"][i], m["bank"][i + 1], t) * off
					# At the edge of its paving a low step will do, as at a kerb. In a lane there must be none.
					if absf(off) < paved + 0.02:
						step = maxf(step, v.y - level)
					if v.y > level + (0.04 if absf(off) < float(m["half_width"]) - 0.1 else 0.16 + maxf(absf(off) - paved, 0.0) * 0.7):
						pokes += 1
						in_lane += int(absf(off) < float(m["half_width"]) - 0.1)
						if pokes % 25 == 1:
							_note(key, "%.2f m above the motorway %.1f m from its middle" % [v.y - level, off], from, (roads[key]["y"] as PackedFloat32Array).size(), Vector2(x, z))
	check(looked > 0, "slip roads were looked at where they lie against a motorway (%d points, at most %.2f m higher on its paving)" % [looked, step])
	check(pokes == 0, "no slip road stands up in a lane of the motorway or beside it (%d of %d points do, %d of them in a lane)" % [pokes, looked, in_lane])
	check(crossings > 0 and low > 5.2, "roads that cross pass well over or under (%d, the closest %.1f m, at %v)" % [crossings, low, low_at])

	# Up one slip road, along and off again.
	var used := 0
	var asked := 0
	var ends := rounds.keys()
	ends.sort()
	for i in mini(ends.size() - 1, 24):
		var from: Dictionary = nodes[ends[i]]
		var to: Vector3i = ends[(i + ends.size() / 2) % ends.size()]
		var arm: Array = []
		for a: Array in from["arms"]:
			if roads.has(a[0]) and int(roads[a[0]]["kind"]) == 0:
				arm = a
		if arm.is_empty():
			continue
		asked += 1
		var way := gen.plan_route(arm[0], 0.0 if arm[1] else 1.0e9, arm[1], Vector3i.ZERO, 0.0, 0, to, 0, 45.0, 1.0)
		for leg: Dictionary in way.get("legs", []):
			if int(leg["kind"]) == 2:
				used += 1
				break
	check(asked > 0 and used > asked / 2, "long ways go by motorway (%d of %d)" % [used, asked])
	print("MOTORWAY TEST PASSED" if failures == 0 else "MOTORWAY TEST FAILED (%d)" % failures)
	quit(1 if failures > 0 else 0)
