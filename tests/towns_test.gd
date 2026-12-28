extends SceneTree
## Checks how a city, a town and the villages around it are shared out among squares and built: every lot
## is there once, everything near and middle has the same walls to bump into, cars at home stand in the same
## place at every distance, nothing takes long and nothing is far too heavy.
##   godot --headless --path . -s tests/towns_test.gd [-- --seed=7 --speed]

const Pace := preload("res://tests/pace.gd")
var failures := 0
var finished := 0
var ended := false


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	var gen := WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20261224.0)))
	var places := Places.new(gen)
	if Args.has("speed"):
		_speed()
	# The nearest city, town and village to the middle of the world.
	for type: int in [3, 2, 1]:
		var found: Array = []
		for reach: float in [6000.0, 12000.0, 24000.0]:
			if found.is_empty():
				found = places.places_near(0.0, 0.0, reach).filter(func(p: Dictionary) -> bool: return int(p["type"]) == type)
		if not found.is_empty():
			print("%s, at %.0f, %.0f" % [found[0]["name"], float(found[0]["x"]), float(found[0]["z"])])
			_cell(gen, places, Vector2i(int(floor(float(found[0]["x"]) / Places.CELL)), int(floor(float(found[0]["z"]) / Places.CELL))))
	check(finished == 3, "%d of 3 places were tried to the end" % finished)
	ended = true
	print("%s" % ["PASSED" if failures == 0 else "FAILED (%d)" % failures])
	quit(0 if failures == 0 else 1)


## Only reached if a script error broke off the test above.
func _process(_dt: float) -> bool:
	if ended:
		return true
	print("FAILED: the test did not come to its end")
	quit(1)
	return true


## Whether a point lies where cars drive. rings: middle of a roundabout, and how far out the lane round it runs.
func _on_street(gen: WorldGen, x: float, z: float, rings: Array) -> bool:
	for r: Array in rings:
		if absf(Vector2(x - float(r[0]), z - float(r[1])).length() - float(r[2])) < 3.4:
			return true
	var s := gen.surface_at(x, z)
	return s[0] == 0.0 and s[1] >= 0.0 and s[7] < 0.7 and s[4] < s[3] - 0.2


func _cell(gen: WorldGen, places: Places, cell: Vector2i) -> void:
	var d := places.cell(cell)
	var roads := {}
	for n: int in d["roads"]:
		roads[Vector3i(cell.x, cell.y, n)] = gen.get_road(cell.x, cell.y, n)
	var t := Time.get_ticks_usec()
	var tiles := TownPlan.sort_cell(gen, d, roads, 1.0)
	var sorted_in := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	var again := TownPlan.sort_cell(gen, d, roads, 1.0)
	var lots := 0
	var farms := 0
	var joined := 0
	var pieces := 0
	for at: Vector2i in tiles:
		for l: Dictionary in tiles[at]["lots"]:
			if l.has("foot"):
				farms += 1
			else:
				lots += 1
			if l["left"] or l["right"]:
				joined += 1
		pieces += (tiles[at]["streets"] as Array).size()
	var want := (d["lots"] as Array).size() + (d["facilities"] as Array).size()
	for f: Dictionary in d["facilities"]:
		want += int(f.has("platforms")) # these are a lot of their own beside the station building
	check(lots == want and var_to_str(tiles) == var_to_str(again), "%s: %d lots of %d on %d squares, %d wall to wall, %d farm buildings, %d stretches of street, sorted in %.0f ms" % [cell, lots, want, tiles.size(), joined, farms, pieces, sorted_in])
	var worst := [0.0, 0.0, 0.0]
	var sum := [0.0, 0.0, 0.0]
	var tris := [0, 0, 0]
	var most := [0, 0, 0]
	var moved: Array = []
	var walls: Array = []
	var bad: Array = []
	var seats := 0
	var ghosts: Array = []
	var in_the_way: Array = []
	var yards: Array = []
	for group: String in ["lots", "facilities"]:
		for l: Dictionary in d.get(group, []):
			if TownPlan.NAMES[int(l["use"])] in TownPlan.NO_TREES:
				yards.append([Vector2(float(l["x"]), float(l["z"])), float(l["yaw"]), float(l["w"]) * 0.5, float(l["d"]) * 0.5])
	var rings: Array = []
	for key: Vector3i in roads:
		for end: String in ["a_node", "b_node"]:
			if roads[key].get("exists", false):
				var id: Vector3i = roads[key][end]
				var node := gen.get_node(id.x, id.y, id.z)
				var ring := [node.get("x", 0.0), node.get("z", 0.0), node.get("ring", 0.0)]
				if float(ring[2]) > 0.0 and not ring in rings:
					rings.append(ring)
	for at: Vector2i in tiles:
		var ox := (at.x + 0.5) * TownPlan.TILE
		var oz := (at.y + 0.5) * TownPlan.TILE
		var made: Array = []
		for lod in 3:
			t = Time.get_ticks_usec()
			var r := TownPieces.build([tiles[at]], ox, oz, lod)
			var ms := (Time.get_ticks_usec() - t) / 1000.0
			worst[lod] = maxf(worst[lod], ms)
			sum[lod] += ms
			tris[lod] += int(r["tris"])
			most[lod] = maxi(most[lod], int(r["tris"]))
			made.append(r)
			if r["solid"] != null and not (r["solid"] as ArrayMesh).get_aabb().is_finite():
				bad.append([at, lod])
		# Trunks, posts and walls stand beside the streets, never on them or in the ring of a roundabout.
		var near_trees: PackedFloat32Array = made[0]["trees"]
		for i in range(0, near_trees.size(), 5):
			if _on_street(gen, ox + near_trees[i], oz + near_trees[i + 2], rings):
				in_the_way.append("tree %.0f, %.0f" % [ox + near_trees[i], oz + near_trees[i + 2]])
		# Those that the plan puts on this square itself have no business on a paved lot.
		var own: PackedFloat64Array = tiles[at]["trees"]
		for i in range(0, own.size(), 4):
			if TownPlan._on_lot(Vector2(own[i] - ox, own[i + 2] - oz), yards.map(func(l: Array) -> Array: return [(l[0] as Vector2) - Vector2(ox, oz), l[1], l[2], l[3]])):
				in_the_way.append("tree in a yard %.0f, %.0f" % [own[i], own[i + 2]])
		var boxes: PackedFloat32Array = made[0]["boxes"]
		for i in range(0, boxes.size(), 7):
			if _on_street(gen, ox + boxes[i], oz + boxes[i + 2], rings):
				in_the_way.append("box of %.1f x %.1f m %.0f, %.0f" % [boxes[i + 4], boxes[i + 6], ox + boxes[i], oz + boxes[i + 2]])
		seats += (made[0]["benches"] as PackedFloat32Array).size() / 4
		if not (made[1]["benches"] as PackedFloat32Array).is_empty() or not (made[2]["benches"] as PackedFloat32Array).is_empty():
			ghosts.append(at) # a bench to sit on that is not drawn
		if made[0]["cars"] != made[1]["cars"]:
			moved.append(at)
		# What stops a car must not come and go with distance: the big boxes are the same.
		if _big(made[0]["boxes"]) != _big(made[1]["boxes"]):
			walls.append(at)
	var n := maxi(tiles.size(), 1)
	check(bad.is_empty() and most[0] < 260000 and most[1] < 60000 and most[2] < 12000 and sum[0] / n < 40.0 * Pace.of_machine(), "a square takes %.1f, %.1f and %.1f ms (at most %.0f, %.0f, %.0f) and has %d, %d and %d triangles (at most %d, %d, %d) %s" % [sum[0] / n, sum[1] / n, sum[2] / n, worst[0], worst[1], worst[2], tris[0] / n, tris[1] / n, tris[2] / n, most[0], most[1], most[2], bad.slice(0, 4)])
	check(ghosts.is_empty(), "%d benches to sit on, only where they are drawn %s" % [seats, ghosts.slice(0, 4)])
	check(in_the_way.is_empty(), "%d things stand in the way in yards, on the streets and in the %d roundabouts %s" % [in_the_way.size(), rings.size(), in_the_way.slice(0, 6)])
	check(moved.is_empty(), "cars at home stand in the same place near and far %s" % [moved.slice(0, 4)])
	check(walls.is_empty(), "the same walls stand near and far %s" % [walls.slice(0, 4)])
	finished += 1


func _big(boxes: PackedFloat32Array) -> Array:
	var list: Array = []
	for i in range(0, boxes.size(), 7):
		if boxes[i + 4] > 3.0 and boxes[i + 6] > 3.0 and boxes[i + 5] > 2.0:
			list.append([snappedf(boxes[i], 0.1), snappedf(boxes[i + 2], 0.1), snappedf(boxes[i + 4], 0.1), snappedf(boxes[i + 6], 0.1)])
	list.sort()
	return list


## The same amount of mesh work in the game's own language and in the native library.
func _speed() -> void:
	var kit := BuildingKit.new()
	var lot := {"w": 24.0, "d": 20.0, "use": kit.use_names().find("office"), "seed": 5}
	var t := Time.get_ticks_usec()
	var made := 0
	for i in 200:
		lot["seed"] = i
		made += int(kit.build(lot, i % 6, 0)["tris"])
	var native := float(Time.get_ticks_usec() - t)
	t = Time.get_ticks_usec()
	var quads := made / 2 / 20 # a twentieth of the work
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var cus := PackedByteArray()
	var idx := PackedInt32Array()
	for q in quads:
		var a := Vector3(q, 0.0, 0.0)
		var b := a + Vector3.RIGHT
		var c := b + Vector3.UP
		var e := a + Vector3.UP
		var n := (c - a).cross(b - a).normalized()
		var first := pos.size()
		for p: Vector3 in [a, b, c, e]:
			pos.append(p)
			nrm.append(n)
			uv.append(Vector2(p.x, p.y))
			uv2.append(Vector2.ZERO)
			col.append(Color.WHITE)
			cus.append_array([1, 2, 3, 4])
		idx.append_array([first, first + 2, first + 1, first, first + 3, first + 2])
	var script := float(Time.get_ticks_usec() - t) * 20.0
	print("  speed: %d triangles of 200 offices: %.1f ms with the native kit, %.1f ms for the bare quads alone in GDScript (%.0f times as long)" % [made, native / 1000.0, script / 1000.0, script / native])
