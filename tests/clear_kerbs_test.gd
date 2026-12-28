extends Node
## Does a kerb or a pavement stand up in the carriageway? Lays the stone of whole settlements, as it is drawn and
## felt, over the tarmac: at turning places, corners and roundabouts, and along the streets between them. The islands
## between lanes and in roundabouts belong there.
##   godot --headless --path . res://tests/clear_kerbs_test.tscn [-- --seed=7 --places=3 --list]

const STEP := 0.3 # metres between the points of a stone that are looked at
const DEEP := 0.1 # metres that a stone may lie over the edge of the tarmac
const OVER := 0.3 # and over the edge of the road as the plan has it, which is cut a little straighter at skewed corners
const FLAT := 0.25 # width of pavement under which the kerb has sunk to 2 cm or less: where two roads part it ends in a point
const NOSE := 25 # points, about 2 square metres: the corner of a pavement's nose between two mouths, beside where anybody drives
const SQUARE := 2.0
const EARTH := 0.7 # COLOR.r of the bank behind a pavement, see world_streets.cpp

var failures := 0
var gen: WorldGen
var tar := {} # square -> triangles of tarmac, each [a, b, c] on the ground
var isles := {} # square -> [from, to, half its width] of the islands between the lanes of a street
var rounds: Array = [] # [middle, radius] of the islands of roundabouts
var looked := 0
var noses := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _ready() -> void:
	var seeds: Array = [int(Args.number("seed", 0.0))] if Args.has("seed") else [20261224, 1, 2, 3, 7, 42]
	for s: int in seeds:
		gen = WorldGen.new()
		gen.set_seed(s)
		var places := Places.new(gen)
		var cells := {}
		for type: int in [3, 2, 1]:
			var near: Array = places.places_near(0.0, 0.0, 14000.0).filter(func(p: Dictionary) -> bool: return int(p["type"]) == type)
			for p: Dictionary in near.slice(0, int(Args.number("places", 1.0))):
				cells[Vector2i(floori(float(p["x"]) / Places.CELL), floori(float(p["z"]) / Places.CELL))] = p["name"]
		if s == 20261224:
			cells[Vector2i(0, 1)] = "Bell Close" # where one was found
		looked = 0
		noses = 0
		var spots: Array = []
		for cell: Vector2i in cells:
			spots.append_array(_cell(cell))
		if Args.has("list"):
			for spot: String in spots:
				print("      " + spot)
		check(looked > 1000, "World %d: stones were looked at in %s (%d points)" % [s, ", ".join(PackedStringArray(cells.values())), looked])
		check(spots.is_empty(), "no kerb stands in the carriageway (at %d places%s; %d corners of a nose stand out a little)" % [spots.size(), "" if spots.is_empty() else ", such as " + spots[0], noses])
	print("CLEAR KERBS TEST PASSED" if failures == 0 else "CLEAR KERBS TEST FAILED (%d)" % failures)
	get_tree().quit(0 if failures == 0 else 1)


## Where stone lies on tarmac in one cell, one line for each place.
func _cell(cell: Vector2i) -> Array:
	tar.clear()
	_plan_isles(cell)
	var squares := gen.get_street_tiles(cell.x, cell.y)
	var stones: Array = []
	var mid := Vector2((cell.x + 0.5) * 3000.0, (cell.y + 0.5) * 3000.0)
	for i in range(0, squares.size(), 2):
		var tile := gen.build_street_tile(cell.x, cell.y, squares[i], squares[i + 1], 0, 1.0)
		if tile.is_empty():
			continue
		var off := Vector2(float(tile["origin_x"]) - mid.x, float(tile["origin_z"]) - mid.y)
		var road: Dictionary = tile["road"]
		var v: PackedVector3Array = road["vertices"]
		var uv: PackedVector2Array = road["uvs"]
		var paint: PackedFloat32Array = road["custom"]
		var at: PackedInt32Array = road["indices"]
		for k in range(0, at.size(), 3):
			# Not the earth beside a road, and paint has no thickness.
			if maxf(uv[at[k]].x, maxf(uv[at[k + 1]].x, uv[at[k + 2]].x)) > 99.0 or paint[at[k] * 4] < -1.5:
				continue
			_put([Vector2(v[at[k]].x, v[at[k]].z) + off, Vector2(v[at[k + 1]].x, v[at[k + 1]].z) + off, Vector2(v[at[k + 2]].x, v[at[k + 2]].z) + off])
		if tile.has("stone"):
			stones.append([tile["stone"], off])
	var hits: Array = []
	for s: Array in stones:
		var v: PackedVector3Array = s[0]["vertices"]
		var kind: PackedColorArray = s[0]["colors"]
		var wide: PackedVector2Array = s[0]["uv2s"]
		var at: PackedInt32Array = s[0]["indices"]
		var off: Vector2 = s[1]
		for k in range(0, at.size(), 3):
			if maxf(kind[at[k]].r, maxf(kind[at[k + 1]].r, kind[at[k + 2]].r)) > EARTH:
				continue
			var a := Vector2(v[at[k]].x, v[at[k]].z) + off
			var ab := Vector2(v[at[k + 1]].x, v[at[k + 1]].z) + off - a
			var ac := Vector2(v[at[k + 2]].x, v[at[k + 2]].z) + off - a
			if absf(ab.cross(ac)) < 0.01:
				continue # stands upright
			var ni := ceili(ab.length() / STEP)
			var nj := ceili(ac.length() / STEP)
			for i in ni:
				for j in maxi(ceili(nj * (1.0 - (i + 0.4) / ni) - 0.4), 0):
					var f := (i + 0.33) / ni
					var g := (j + 0.33) / nj
					var p := a + ab * f + ac * g
					looked += 1
					if wide[at[k]].x * (1.0 - f - g) + wide[at[k + 1]].x * f + wide[at[k + 2]].x * g < FLAT:
						continue
					if _on_tar(p) and not _on_isle(p) and _on_tar(p + Vector2(DEEP, 0.0)) and _on_tar(p - Vector2(DEEP, 0.0)) and _on_tar(p + Vector2(0.0, DEEP)) and _on_tar(p - Vector2(0.0, DEEP)):
						hits.append(p)
	# Tarmac also runs on under a pavement at a corner: only what the plan calls road counts, and traffic drives by the plan.
	var ask := PackedFloat64Array()
	for p: Vector2 in hits:
		ask.append_array([p.x + mid.x, p.y + mid.y])
	var planned := gen.on_tarmac(ask, -OVER)
	var drawn := hits
	hits = []
	for i in drawn.size():
		if planned[i]:
			hits.append(drawn[i])
	# One line for all that lie together.
	var out: Array = []
	var groups: Array = []
	for p: Vector2 in hits:
		var known := false
		for g: Array in groups:
			if (g[0] as Vector2).distance_to(p) < 6.0:
				g[1] += 1
				known = true
				break
		if not known:
			groups.append([p, 1])
	for g: Array in groups:
		if int(g[1]) < NOSE:
			noses += 1
			if Args.has("list"):
				print("      (small: %d points at %.1f, %.1f)" % [g[1], g[0].x + mid.x, g[0].y + mid.y])
			continue
		out.append("%.1f, %.1f (%d points) near %s" % [g[0].x + mid.x, g[0].y + mid.y, g[1], _what(cell, g[0] + mid)])
	return out


## The islands of the plan: stone belongs there.
func _plan_isles(cell: Vector2i) -> void:
	isles.clear()
	rounds.clear()
	var mid := Vector2((cell.x + 0.5) * 3000.0, (cell.y + 0.5) * 3000.0)
	var plan := gen.get_cell(cell.x, cell.y)
	for n: Dictionary in plan["nodes"]:
		if int(n["control"]) == 3:
			rounds.append([Vector2(float(n["x"]), float(n["z"])) - mid, float(n["ring"]) - 3.6])
	for number: int in plan["roads"]:
		var r := gen.get_road(cell.x, cell.y, number)
		if float(r["median"]) <= 1.0:
			continue
		var p: PackedFloat64Array = r["points"]
		for k in range(0, p.size() - 2, 2):
			var a := Vector2(p[k] - mid.x, p[k + 1] - mid.y)
			var b := Vector2(p[k + 2] - mid.x, p[k + 3] - mid.y)
			var low := a.min(b) - Vector2(4.0, 4.0)
			var high := a.max(b) + Vector2(4.0, 4.0)
			for j in range(floori(low.y / 8.0), floori(high.y / 8.0) + 1):
				for i in range(floori(low.x / 8.0), floori(high.x / 8.0) + 1):
					isles.get_or_add(Vector2i(i, j), []).append([a, b, float(r["median"]) * 0.5])


func _on_isle(p: Vector2) -> bool:
	for c: Array in rounds:
		if p.distance_to(c[0]) < float(c[1]) + 0.05:
			return true
	for l: Array in isles.get(Vector2i(floori(p.x / 8.0), floori(p.y / 8.0)), []):
		if Geometry2D.get_closest_point_to_segment(p, l[0], l[1]).distance_to(p) < l[2]:
			return true
	return false


func _put(tri: Array) -> void:
	var low := (tri[0] as Vector2).min(tri[1]).min(tri[2]) / SQUARE
	var high := (tri[0] as Vector2).max(tri[1]).max(tri[2]) / SQUARE
	for j in range(floori(low.y), floori(high.y) + 1):
		for i in range(floori(low.x), floori(high.x) + 1):
			tar.get_or_add(Vector2i(i, j), []).append(tri)


func _on_tar(p: Vector2) -> bool:
	for t: Array in tar.get(Vector2i(floori(p.x / SQUARE), floori(p.y / SQUARE)), []):
		if Geometry2D.point_is_inside_triangle(p, t[0], t[1], t[2]):
			return true
	return false


## The kind of junction nearest to a place, and how far off it is.
func _what(cell: Vector2i, p: Vector2) -> String:
	var best := 1e9
	var name := ""
	for n: Dictionary in gen.get_cell(cell.x, cell.y)["nodes"]:
		var far := Vector2(float(n["x"]), float(n["z"])).distance_to(p)
		if far < best:
			best = far
			name = "%s with %d roads, %.0f m away" % [{0: "a give way", 1: "a give way", 2: "lights", 3: "a roundabout"}.get(int(n["control"]), "a junction") if (n["arms"] as Array).size() > 1 else "a dead end", (n["arms"] as Array).size(), best]
	return name
