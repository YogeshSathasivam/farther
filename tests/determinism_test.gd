extends SceneTree
## The same world number must always give the same world: heights, places, roads,
## trees and grass, whichever order they are asked for in. A different number
## must give a different world.
##   godot --headless --path . -s tests/determinism_test.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _fingerprint(world_seed: int, backwards: bool) -> Dictionary:
	var gen := WorldGen.new()
	gen.set_seed(world_seed)
	var out := {"heights": 0, "nodes": 0, "roads": 0, "scatter": 0, "grass": 0, "map": 0, "sites": 0, "streets": 0, "lots": 0, "street_mesh": 0, "road_count": 0}
	var cells: Array = []
	for cj in range(-3, 4):
		for ci in range(-3, 4):
			cells.append(Vector2i(ci, cj))
	if backwards:
		cells.reverse()
	var heights: Array = []
	var nodes: Array = []
	var roads: Array = []
	var sites: Array = []
	var streets: Array = []
	var lots: Array = []
	var meshes: Array = []
	for cell: Vector2i in cells:
		var n: Dictionary = gen.get_node(cell.x, cell.y)
		nodes.append([cell, n.get("exists", false), n.get("x", 0.0), n.get("z", 0.0), n.get("type", -1)])
		for dir in 4:
			if gen.has_road(cell.x, cell.y, dir):
				var r: Dictionary = gen.get_road(cell.x, cell.y, dir)
				roads.append([cell, dir, r["cls"], (r["points"] as PackedFloat64Array).to_byte_array(), (r["y"] as PackedFloat32Array).to_byte_array() if r["y"] is PackedFloat32Array else var_to_bytes(r["y"])])
				out["road_count"] += 1
				var s: Dictionary = gen.get_site(cell.x, cell.y, dir)
				if not s.is_empty():
					sites.append([cell, dir, var_to_bytes(s), gen.height(float(s["x"]) + float(s["vx"]) * 40.0, float(s["z"]) + float(s["vz"]) * 40.0)])
		var all: Dictionary = gen.get_cell(cell.x, cell.y)
		for k: int in all["roads"]:
			var r: Dictionary = gen.get_road(cell.x, cell.y, k)
			streets.append([cell, k, hash(var_to_bytes(r))])
		all.erase("roads")
		lots.append([cell, hash(var_to_bytes(all))])
		var squares: PackedInt32Array = gen.get_street_tiles(cell.x, cell.y)
		if squares.size() > 0:
			meshes.append([cell, hash(var_to_bytes(gen.build_street_tile(cell.x, cell.y, squares[0], squares[1], 1, 1.0)))])
		for k in 6:
			var x := cell.x * 3000.0 + k * 431.7
			var z := cell.y * 3000.0 + k * 277.3
			heights.append([cell, k, gen.height(x, z), gen.biome_at(x, z)])
	# Sorted, so the order of asking does not change the answer being compared.
	heights.sort()
	nodes.sort()
	roads.sort()
	sites.sort()
	streets.sort()
	lots.sort()
	meshes.sort()
	out["streets"] = hash(streets)
	out["lots"] = hash(lots)
	out["street_mesh"] = hash(meshes)
	out["sites"] = hash(sites)
	out["heights"] = hash(heights)
	out["nodes"] = hash(nodes)
	out["roads"] = hash(roads)
	var scatter: Array = []
	var grass: Array = []
	for at: Vector2i in ([Vector2i(0, 0), Vector2i(5, -3), Vector2i(-7, 9)] if not backwards else [Vector2i(-7, 9), Vector2i(5, -3), Vector2i(0, 0)]):
		scatter.append([at, hash(var_to_bytes(gen.build_scatter(0, at.x, at.y)))])
		grass.append([at, hash(gen.build_grass(at.x * 4, at.y * 4, 16.0, 0.5).to_byte_array())])
	scatter.sort()
	grass.sort()
	out["scatter"] = hash(scatter)
	out["grass"] = hash(grass)
	out["map"] = hash(gen.map_tile(0.0, 0.0, 50.0, 128))
	return out


func _init() -> void:
	var a := _fingerprint(20261224, false)
	var b := _fingerprint(20261224, true)
	var c := _fingerprint(777, false)
	print("World 20261224: %d roads among 49 cells" % a["road_count"])
	for part: String in ["heights", "nodes", "roads", "scatter", "grass", "map", "sites", "streets", "lots", "street_mesh"]:
		check(a[part] == b[part], "%s are the same each time, in any order" % part)
	for part: String in ["heights", "nodes", "roads", "map", "sites", "streets", "lots", "street_mesh"]:
		check(a[part] != c[part], "%s differ in another world" % part)
	print("DETERMINISM TEST PASSED" if failures == 0 else "DETERMINISM TEST FAILED (%d)" % failures)
	quit(1 if failures > 0 else 0)
