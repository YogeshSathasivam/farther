extends Node
## Does whoever looks for a door or a bench close by find it, wherever it stands? Things are listed under the square of
## the map that their plot belongs to, but may stand beyond its edge, and a town may reach into the next cell. Goes to
## the edges and asks for every door and bench from half a metre beside it.
##   godot --headless --path . res://tests/near_search_test.tscn [-- --seed=7]

var failures := 0
var world: World
var farthest := 0.0 # metres that anything stood beyond the square it is listed under


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	var over := 0
	for s: int in [int(Args.number("seed", 0.0))] if Args.has("seed") else [20261224, 7]:
		world = World.new()
		world.options = {"seed": s, "start": 7, "own_place": true, "without": ["traffic", "atmosphere"]}
		world.sync_loading = true
		add_child(world)
		world.get_spawn()
		for spot: Array in _spots():
			over += await _look(s, spot[0], spot[1])
		world.queue_free()
		await get_tree().process_frame
	check(over >= 10, "%d of them stood beyond the edge of the squares that they are listed under" % over)
	check(farthest < Towns.SPILL * 0.8, "the farthest %.0f m, well within the %.0f m that the search allows" % [farthest, Towns.SPILL])
	print("NEAR SEARCH TEST PASSED" if failures == 0 else "NEAR SEARCH TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The plots that lie farthest over the edge of the cell they belong to, and the middle of a city.
func _spots() -> Array:
	var over := []
	for cj in range(-4, 5):
		for ci in range(-4, 5):
			for lot: Dictionary in world.gen.get_cell(ci, cj)["lots"]:
				var p := Vector2(float(lot["x"]), float(lot["z"]))
				var out := p.distance_to(p.clamp(Vector2(ci, cj) * 3000.0, Vector2(ci + 1, cj + 1) * 3000.0))
				if out > 1.0:
					over.append([out, p])
	over.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var list := []
	for o: Array in over:
		if list.size() < 2 and not list.any(func(l: Array) -> bool: return (l[1] as Vector2).distance_to(o[1]) < 1500.0):
			list.append(["%.0f m over the edge of its cell" % o[0], o[1]])
	check(not list.is_empty(), "there are towns that reach over the edge of their cell")
	for p: Dictionary in world.places.places_near(0.0, 0.0, 14000.0):
		if int(p["type"]) == 3:
			list.append(["the middle of a city", Vector2(float(p["x"]), float(p["z"]))])
			break
	return list


func _look(number: int, name: String, at: Vector2) -> int:
	world.teleport(at.x, at.y, Vector3.ZERO, 0.0)
	for i in 4:
		world.settle()
		world.towns._timer = 0.0
		await get_tree().process_frame
	world.jobs.drain()
	var over := 0
	for sort: String in ["doors", "benches"]:
		var many := 0
		var missed := []
		for id: Vector4i in world.towns.groups:
			var group: Dictionary = world.towns.groups[id]
			for sq: Vector2i in group["squares"]:
				var square: Dictionary = group["squares"][sq]
				if int(square["lod"]) != 0:
					continue
				var spots: PackedFloat32Array = square[sort]
				for i in range(0, spots.size(), 4):
					var p := Vector2(float(square["x"]) + spots[i], float(square["z"]) + spots[i + 2])
					many += 1
					var beyond := Towns._away(group["x"], group["z"], TownPlan.TILE * Towns.GROUP, p.x, p.y)
					farthest = maxf(farthest, Towns._away(sq.x * TownPlan.TILE, sq.y * TownPlan.TILE, TownPlan.TILE, p.x, p.y))
					if beyond > 1.0:
						over += 1
					var found: Array = world.towns.doors_near(p.x + 0.5, p.y, 1.0) if sort == "doors" else world.towns.benches_near(p.x + 0.5, p.y, 1.0)
					if not found.any(func(f: Array) -> bool: return absf(float(f[0]) - p.x) < 0.01 and absf(float(f[2]) - p.y) < 0.01):
						missed.append(p.snapped(Vector2(0.1, 0.1)))
		check(missed.is_empty() and (many > 0 or sort == "benches"), "%d, %s (%.0f, %.0f): %d %s, %s" % [number, name, at.x, at.y, many, sort, "all found from beside them" if missed.is_empty() else "%d of them not found from beside them, as at %s" % [missed.size(), missed.slice(0, 3)]])
	return over
