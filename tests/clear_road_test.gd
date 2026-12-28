extends SceneTree
## Does anything the towns put up stand on the road? Draws up the tarmac of whole settlements from the
## triangles that are really there, junctions and roundabouts with it, and lays everything else over it:
## walls, posts, trees, bins, signs and parked cars, and also whatever is only drawn and has no body.
##   godot --headless --path . -s tests/clear_road_test.gd [-- --seed=7 --only=village --at=644,1275 --list]

const GRID := 0.5 # metres between the points of tarmac that are looked at
const SIDE := int(TownPlan.TILE / GRID)
const NONE := -1e9
const LOW := 0.25 # what lies lower than this can be driven over
const HIGH := 3.6 # and under what hangs higher than this a van can pass

var failures := 0
var ended := false
var gen: WorldGen
var tar := {} # square -> height of the tarmac at each point, NONE beside it
var nodes: Array = [] # the junctions of the cell
var lines: Array = [] # and its roads
var found := {} # what stands on tarmac -> where
var seen := {} # what was looked at -> how many


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	var seeds: Array = [int(Args.number("seed", 0.0))] if Args.has("seed") else [20261224, 7, 90210]
	for s: int in seeds:
		gen = WorldGen.new()
		gen.set_seed(s)
		var places := Places.new(gen)
		var cells := {}
		if s == 20261224 and not Args.has("only"):
			cells[Vector2i(floori(8730.0 / Places.CELL), floori(1051.0 / Places.CELL))] = "the big roundabout"
		if Args.has("at"):
			var at := Args.text("at", "").split_floats(",")
			cells = {Vector2i(floori(at[0] / Places.CELL), floori(at[1] / Places.CELL)): "the place asked for"}
		for type: int in [3, 2, 1]:
			if Args.has("at"):
				break
			if Args.has("only") and Args.text("only", "") != ["", "village", "town", "city"][type]:
				continue
			for reach: float in [6000.0, 12000.0, 24000.0]:
				var near: Array = places.places_near(0.0, 0.0, reach).filter(func(p: Dictionary) -> bool: return int(p["type"]) == type)
				if not near.is_empty():
					cells.get_or_add(Vector2i(floori(float(near[0]["x"]) / Places.CELL), floori(float(near[0]["z"]) / Places.CELL)), near[0]["name"])
					break
		for cell: Vector2i in cells:
			_cell(places, cell, "%d, %s" % [s, cells[cell]])
	ended = true
	print("CLEAR ROAD TEST PASSED" if failures == 0 else "CLEAR ROAD TEST FAILED (%d)" % failures)
	quit(0 if failures == 0 else 1)


## Only reached if a script error broke off the test above.
func _process(_dt: float) -> bool:
	if not ended:
		print("CLEAR ROAD TEST FAILED: it did not come to its end")
		quit(1)
	return true


func _cell(places: Places, cell: Vector2i, name: String) -> void:
	var t := Time.get_ticks_msec()
	var d := places.cell(cell)
	var from := Time.get_ticks_usec()
	gen.get_cell(cell.x, cell.y)
	var again := (Time.get_ticks_usec() - from) / 1000.0
	var roads := {}
	for n: int in d["roads"]:
		roads[Vector3i(cell.x, cell.y, n)] = gen.get_road(cell.x, cell.y, n)
		roads[Vector3i(cell.x, cell.y, n)]["name_of"] = n
	lines = roads.values().filter(func(r: Dictionary) -> bool: return r.get("exists", false))
	tar.clear()
	found.clear()
	seen.clear()
	nodes = d["nodes"]
	var tiles := gen.get_street_tiles(cell.x, cell.y)
	for i in range(0, tiles.size(), 2):
		_draw_up(gen.build_street_tile(cell.x, cell.y, tiles[i], tiles[i + 1], 0, 1.0))
	var slips := _slip_roads(roads)
	_try_out(name, slips)
	from = Time.get_ticks_usec()
	var plan := TownPlan.sort_cell(gen, d, roads, 1.0)
	var sorted_in := (Time.get_ticks_usec() - from) / 1000.0
	for at: Vector2i in plan:
		_square(plan[at], (at.x + 0.5) * TownPlan.TILE, (at.y + 0.5) * TownPlan.TILE)
		_parked(plan[at]["spots"])
	var rounds := nodes.filter(func(n: Dictionary) -> bool: return int(n["control"]) == 3 and float(n["ring"]) > 0.0).size()
	var many := 0
	for k: String in seen:
		many += int(seen[k])
	check(tar.size() > 0 and many > 100, "%s: %d junctions, %d of them roundabouts, %d lots, and %d things looked at (%.1f s; the cell takes %.0f ms and sorting it %.0f)" % [name, nodes.size(), rounds, (d["lots"] as Array).size() + (d["facilities"] as Array).size(), many, (Time.get_ticks_msec() - t) / 1000.0, again, sorted_in])
	for k: String in seen:
		var bad: Array = found.get(k, [])
		if k.contains("points") and bad.size() < 4:
			continue # the corner of a slab, not a thing
		if bad.is_empty() and not Args.has("list"):
			continue
		check(bad.is_empty(), "%s: of %d %s none on the road%s" % [name, seen[k], k, "" if bad.is_empty() else ", but %d are, as at %s" % [bad.size(), bad.slice(0, 3)]])
		if Args.has("list"):
			for i in mini(bad.size(), 12):
				print("        ", bad[i], _why(bad[i]))


## What is near a place, to find out how something came to stand there.
func _why(at: Variant) -> String:
	var p := Vector2(at.x, at.z) if at is Vector3 else at as Vector2
	var out := ""
	for d: Dictionary in lines:
		var far := _far_from(p, d)
		if far < 6.0:
			out += "; %.1f m past the kerb of %s (half %.1f, park %.1f, pave %.1f, %d m)" % [far, d["name_of"], d["half_width"], d["park"], d["pave"], d["length"]]
	for n: Dictionary in nodes:
		var far := p.distance_to(Vector2(float(n["x"]), float(n["z"])))
		if far < float(n["radius"]) + 15.0:
			out += "; %.1f m from junction %s (radius %.1f, core %.1f, ring %.1f, %d arms)" % [far, n["id"], n["radius"], n["core"], n["ring"], (n["arms"] as Array).size()]
	return out


## A test that finds nothing proves little unless it finds what is there: a post in every junction.
func _try_out(name: String, slips: PackedVector3Array) -> void:
	var missed: Array = []
	var tried := 0
	for n: Dictionary in nodes:
		if int(n["control"]) == 4:
			continue # where a slip road meets a motorway: see below
		tried += 1
		var out := Vector2.RIGHT * (float(n["ring"]) if int(n["control"]) == 3 else 0.0)
		if not _look("trial", float(n["x"]) + out.x, float(n["z"]) + out.y, float(n["y"]) - 0.5, float(n["y"]) + 2.0):
			missed.append(Vector2(float(n["x"]), float(n["z"])).round())
	for p in slips:
		tried += 1
		if not _look("trial", p.x, p.z, p.y - 0.5, p.y + 2.0):
			missed.append(Vector2(p.x, p.z).round())
	found.clear()
	check(missed.size() * 20 <= tried, "%s: a post in the middle of a junction is noticed, but for %d of %d, and %d of them beside motorways %s" % [name, missed.size(), tried, slips.size(), missed.slice(0, 4)])


## Draws up the motorways and slip roads near where they meet, which no square of streets does. Gives back for each such
## junction places in the middle of a carriageway, 30 metres along every road there, whatever cell it belongs to.
func _slip_roads(roads: Dictionary) -> PackedVector3Array:
	var posts := PackedVector3Array()
	var done := {}
	for n: Dictionary in nodes:
		if int(n["control"]) != 4:
			continue
		for arm: Array in n["arms"]:
			var key: Vector3i = arm[0]
			var d := gen.get_road(key.x, key.y, key.z)
			if not d.get("exists", false) or not int(d["kind"]) in [2, 3]:
				continue
			if not roads.has(key) and not done.has(key):
				d["name_of"] = key
				lines.append(d)
			var pts: PackedFloat64Array = d["points"]
			var ys: PackedFloat32Array = d["y"]
			var count := ys.size()
			var step := float(d["length"]) / (count - 1)
			var near := mini(int(30.0 / step), count - 1)
			var at := near if arm[1] else count - 1 - near
			posts.append(Vector3(pts[at * 2], ys[at], pts[at * 2 + 1]))
			for i in range(0, count - 1, 40):
				if done.has([key, i]) or Vector2(pts[i * 2] - float(n["x"]), pts[i * 2 + 1] - float(n["z"])).length() > 400.0:
					continue
				done[[key, i]] = true
				var c := gen.build_road_section(key.x, key.y, key.z, i, mini(i + 40, count - 1), 1)
				if not c.is_empty():
					_draw_up({"road": c, "origin_x": c["origin_x"], "origin_z": c["origin_z"]})
			done[key] = true
	return posts


## Marks where a square of streets has tarmac, and how high it lies.
func _draw_up(d: Dictionary) -> void:
	if not d.has("road"):
		return
	var v: PackedVector3Array = d["road"]["vertices"]
	var ind: PackedInt32Array = d["road"]["indices"]
	var ox := float(d["origin_x"])
	var oz := float(d["origin_z"])
	var sheets := {} # taken out of the table while they are written to
	for i in range(0, ind.size(), 3):
		var a := v[ind[i]]
		var b := v[ind[i + 1]]
		var c := v[ind[i + 2]]
		var area := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
		if absf(area) < 1e-4:
			continue
		var x0 := ceili((minf(a.x, minf(b.x, c.x)) + ox) / GRID)
		var x1 := floori((maxf(a.x, maxf(b.x, c.x)) + ox) / GRID)
		var z0 := ceili((minf(a.z, minf(b.z, c.z)) + oz) / GRID)
		var z1 := floori((maxf(a.z, maxf(b.z, c.z)) + oz) / GRID)
		for gz in range(z0, z1 + 1):
			var z := gz * GRID - oz
			for gx in range(x0, x1 + 1):
				var x := gx * GRID - ox
				var u := ((b.x - x) * (c.z - z) - (c.x - x) * (b.z - z)) / area
				var w := ((c.x - x) * (a.z - z) - (a.x - x) * (c.z - z)) / area
				if u >= 0.0 and w >= 0.0 and u + w <= 1.0:
					var id := Vector2i(floori(float(gx) / SIDE), floori(float(gz) / SIDE))
					if not sheets.has(id):
						sheets[id] = Sheet.new(tar.get(id, PackedFloat32Array()))
					(sheets[id] as Sheet).points[(gz - id.y * SIDE) * SIDE + gx - id.x * SIDE] = a.y * u + b.y * w + c.y * (1.0 - u - w)
	for id: Vector2i in sheets:
		tar[id] = (sheets[id] as Sheet).points


class Sheet:
	var points: PackedFloat32Array

	func _init(from: PackedFloat32Array) -> void:
		points = from
		if points.is_empty():
			points.resize(SIDE * SIDE)
			points.fill(NONE)


func _tar(gx: int, gz: int) -> float:
	var id := Vector2i(floori(float(gx) / SIDE), floori(float(gz) / SIDE))
	if not tar.has(id):
		return NONE
	return (tar[id] as PackedFloat32Array)[(gz - id.y * SIDE) * SIDE + gx - id.x * SIDE]


## How high the tarmac is at a place, NONE if there is none or its edge is near.
func _road_at(x: float, z: float) -> float:
	var gx := roundi(x / GRID)
	var gz := roundi(z / GRID)
	var y := _tar(gx, gz)
	if y == NONE or _tar(gx - 1, gz) == NONE or _tar(gx + 1, gz) == NONE or _tar(gx, gz - 1) == NONE or _tar(gx, gz + 1) == NONE:
		return NONE
	return y


func _look(what: String, x: float, z: float, low: float, high: float) -> bool:
	var y := _road_at(x, z)
	if y == NONE or high < y + LOW or low > y + HIGH or _on_verge(Vector2(x, z)):
		return false
	if not found.has(what):
		found[what] = []
	(found[what] as Array).append(Vector3(snappedf(x, 0.1), snappedf(low - y, 0.1), snappedf(z, 0.1)))
	return true


## Lanes without pavements are drawn a little wider than they are, with a gravelly edge: that is no road to drive on.
func _on_verge(p: Vector2) -> bool:
	var lane := false
	for n: Dictionary in nodes:
		var round_ := int(n["control"]) == 3 and float(n["ring"]) > 0.0
		if p.distance_to(Vector2(float(n["x"]), float(n["z"]))) < (float(n["ring"]) + 3.8 if round_ else float(n["core"])):
			return false
	for d: Dictionary in lines:
		var far := _far_from(p, d)
		if far < 0.0:
			return false
		lane = lane or far < 1.5 and float(d["pave"]) < 0.05
	return lane


## Metres past the kerb of a road, INF if it is nowhere near.
func _far_from(p: Vector2, d: Dictionary) -> float:
	var pts: PackedFloat64Array = d["points"]
	var last := pts.size() - 2
	var best := INF
	if p.distance_to(Vector2(pts[0], pts[1])) + p.distance_to(Vector2(pts[last], pts[last + 1])) > float(d["length"]) + 40.0:
		return best
	for i in range(0, last, 2):
		var a := Vector2(pts[i], pts[i + 1])
		if absf(a.x - p.x) < 24.0 and absf(a.y - p.y) < 24.0:
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, Vector2(pts[i + 2], pts[i + 3]))))
	return best - float(d["half_width"]) - (float(d["park"]) if d["in_town"] else 0.0)


func _count(what: String, more: int) -> void:
	seen[what] = int(seen.get(what, 0)) + more


func _square(what: Dictionary, ox: float, oz: float) -> void:
	# The trees inside the blocks, and what belongs to the lots and to the streets.
	var trees: PackedFloat64Array = what["trees"]
	_count("trees in the blocks", trees.size() / 4)
	for i in range(0, trees.size(), 4):
		_look("trees in the blocks", trees[i], trees[i + 2], trees[i + 1], trees[i + 1] + 4.0)
	for s: Array in what["signs"]:
		_count("signs", 1)
		_look("signs", float(s[0]), float(s[2]), float(s[1]), float(s[1]) + 2.5)
	# Each lot by itself, so that what stands wrong has a name.
	for lot: Dictionary in what["lots"]:
		_made("a " + str(lot["name"]), {"lots": [lot], "streets": []}, ox, oz)
	if not (what["streets"] as Array).is_empty():
		_made("a street", {"lots": [], "streets": what["streets"]}, ox, oz)


func _made(name: String, part: Dictionary, ox: float, oz: float) -> void:
	part.merge({"trees": PackedFloat64Array(), "signs": [], "spots": []})
	var r := TownPieces.build([part], ox, oz, 0)
	var boxes: PackedFloat32Array = r["boxes"]
	_count("bodies of " + name, boxes.size() / 7)
	for i in range(0, boxes.size(), 7):
		_box("bodies of " + name, boxes, i, ox, oz)
	var trees: PackedFloat32Array = r["trees"]
	_count("trees of " + name, trees.size() / 5)
	for i in range(0, trees.size(), 5):
		_look("trees of " + name, ox + trees[i], oz + trees[i + 2], trees[i + 1], trees[i + 1] + 4.0)
	var props: PackedFloat32Array = r["props"]
	_count("loose things of " + name, props.size() / 6)
	for i in range(0, props.size(), 6):
		_look("loose things of " + name, ox + props[i + 1], oz + props[i + 3], props[i + 2], props[i + 2] + 1.0)
	var cars: PackedFloat32Array = r["cars"]
	_count("cars of " + name, cars.size() / 6)
	for i in range(0, cars.size(), 6):
		_look("cars of " + name, ox + cars[i], oz + cars[i + 2], cars[i + 1], cars[i + 1] + 1.5)
	for sort: String in ["solid", "loose", "cut", "glass"]:
		if sort == "glass" and name == "a street":
			continue # only the light the lamps throw on the road, as it is seen from far away
		var mesh: ArrayMesh = r[sort]
		if mesh != null:
			_drawn(sort + " points drawn of " + name, mesh, ox, oz)


## A body, looked at every half metre over its foot.
func _box(what: String, boxes: PackedFloat32Array, i: int, ox: float, oz: float) -> void:
	var turn := Vector2(cos(boxes[i + 3]), -sin(boxes[i + 3]))
	var side := Vector2(sin(boxes[i + 3]), cos(boxes[i + 3]))
	var w := boxes[i + 4]
	var d := boxes[i + 6]
	var nw := maxi(1, ceili(w / GRID))
	var nd := maxi(1, ceili(d / GRID))
	for a in nw + 1:
		for b in nd + 1:
			if a > 0 and a < nw and b > 0 and b < nd:
				continue
			var p := turn * (w * (float(a) / nw - 0.5)) + side * (d * (float(b) / nd - 0.5))
			if _look(what, ox + boxes[i] + p.x, oz + boxes[i + 2] + p.y, boxes[i + 1] - boxes[i + 5] * 0.5, boxes[i + 1] + boxes[i + 5] * 0.5):
				return


## Whatever is drawn, body or not.
func _drawn(what: String, mesh: ArrayMesh, ox: float, oz: float) -> void:
	for s in mesh.get_surface_count():
		var v: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		_count(what, v.size())
		for p in v:
			var gx := roundi((ox + p.x) / GRID)
			var gz := roundi((oz + p.z) / GRID)
			var y := _tar(gx, gz)
			if y != NONE and p.y > y + LOW and p.y < y + HIGH:
				_look(what, ox + p.x, oz + p.z, p.y, p.y)


## Cars at the kerb stand on tarmac, in the strip beside the lanes: never in a lane, in a junction or on a ring.
func _parked(spots: Array) -> void:
	_count("parked cars", spots.size())
	for s: Array in spots:
		var at := Vector2(float(s[0]), float(s[2]))
		if _road_at(at.x, at.y) == NONE:
			continue
		var along := Vector2((s[3] as Vector3).x, (s[3] as Vector3).z)
		var bad := false
		for end: float in [-2.2, 0.0, 2.2]:
			var p := at + along * end
			for n: Dictionary in nodes:
				var round_ := int(n["control"]) == 3 and float(n["ring"]) > 0.0
				bad = bad or p.distance_to(Vector2(float(n["x"]), float(n["z"]))) < (float(n["ring"]) + 3.8 if round_ else float(n["core"]))
			for d: Dictionary in lines:
				bad = bad or _far_from(p, d) < 0.5 - (float(d["park"]) if d["in_town"] else 0.0)
		if bad:
			found.get_or_add("parked cars", []).append(at.snapped(Vector2(0.1, 0.1)))
