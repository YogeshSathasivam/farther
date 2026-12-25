class_name TarmacRuler
extends RefCounted
## How far a place is from the tarmac that is really there, for tests that ask whether a wheel left the road.
## The ground's own answer goes by the nearest middle line, which is not enough where roads meet: a wide junction,
## the rounded corner of a street and the wider of two roads side by side all lie "past the edge" of some road.
## So the road's edges are asked first, then the triangles of the streets and junctions as they are drawn.

const SQUARE := 8.0

var world: World
var gen: WorldGen
var _tiles: Dictionary = {} # Vector4i -> {square of ground: [triangle corners]}


func _init(w: World) -> void:
	world = w
	gen = w.gen if w != null else null


## Metres past the edge of the nearest tarmac at a place in the world, 0 on it. The strip for parked cars is tarmac,
## the pavement is not. Second is the key of the road that was nearest.
func past(x: float, z: float) -> Array:
	var s := gen.surface_at(x, z)
	if s[1] >= 0.0 and s[4] <= s[3]:
		return [0.0, Vector3i.ZERO]
	var here := _roads_edge(x, z)
	if here[0] > 0.0:
		here[0] = minf(here[0], _drawn_edge(x, z, here[0]))
	return here


func _roads_edge(x: float, z: float) -> Array:
	var best := INF
	var which := Vector3i.ZERO
	var at := Vector2(x, z)
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		var pts: PackedFloat64Array = d["points"]
		var n := pts.size() / 2
		var length := float(d["length"])
		if at.distance_to(Vector2(pts[n - (n % 2)], pts[n - (n % 2) + 1])) > length + 80.0:
			continue
		var half := float(d["half_width"]) + float(d["park"])
		for i in n - 1:
			var a := Vector2(pts[i * 2], pts[i * 2 + 1])
			if absf(a.x - x) > 90.0 or absf(a.y - z) > 90.0:
				continue
			var far := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, Vector2(pts[i * 2 + 2], pts[i * 2 + 3]))) - half
			if far < best:
				best = far
				which = key
	return [maxf(best, 0.0), which]


## The same for the streets and junctions, as far out as is worth looking.
func _drawn_edge(x: float, z: float, most: float) -> float:
	var best := most
	var p := Vector2(x, z)
	var tile := Vector2i(floori(x / RoadStreamer.TILE), floori(z / RoadStreamer.TILE))
	var cell := Vector2i(floori(x / RoadStreamer.CELL), floori(z / RoadStreamer.CELL))
	for ci in range(cell.x - 1, cell.x + 2):
		for cj in range(cell.y - 1, cell.y + 2):
			if not world.roads.cells.has(Vector2i(ci, cj)):
				continue
			for tx in range(tile.x - 1, tile.x + 2):
				for tz in range(tile.y - 1, tile.y + 2):
					var squares := _squares(Vector4i(ci, cj, tx, tz))
					var r := ceili(minf(best, 24.0) / SQUARE)
					var mid := Vector2i(floori(x / SQUARE), floori(z / SQUARE))
					for sx in range(mid.x - r, mid.x + r + 1):
						for sz in range(mid.y - r, mid.y + r + 1):
							var list: PackedVector2Array = squares.get(Vector2i(sx, sz), PackedVector2Array())
							for i in range(0, list.size(), 3):
								if Geometry2D.point_is_inside_triangle(p, list[i], list[i + 1], list[i + 2]):
									return 0.0
								for k in 3:
									best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, list[i + k], list[i + (k + 1) % 3])))
	return best


func _squares(id: Vector4i) -> Dictionary:
	if _tiles.has(id):
		return _tiles[id]
	var out := {}
	var d: Dictionary = gen.build_street_tile(id.x, id.y, id.z, id.w, 0, RoadCursor.side) if _has_tile(id) else {}
	if d.has("road"):
		var v: PackedVector3Array = d["road"]["vertices"]
		var ind: PackedInt32Array = d["road"]["indices"]
		var o := Vector2(d["origin_x"], d["origin_z"])
		for i in range(0, ind.size(), 3):
			var a := o + Vector2(v[ind[i]].x, v[ind[i]].z)
			var b := o + Vector2(v[ind[i + 1]].x, v[ind[i + 1]].z)
			var c := o + Vector2(v[ind[i + 2]].x, v[ind[i + 2]].z)
			var low := (a.min(b).min(c) / SQUARE).floor()
			var high := (a.max(b).max(c) / SQUARE).floor()
			for sx in range(int(low.x), int(high.x) + 1):
				for sz in range(int(low.y), int(high.y) + 1):
					var key := Vector2i(sx, sz)
					var list: PackedVector2Array = out.get(key, PackedVector2Array())
					list.append_array(PackedVector2Array([a, b, c]))
					out[key] = list
	_tiles[id] = out
	return out


func _has_tile(id: Vector4i) -> bool:
	var tiles := gen.get_street_tiles(id.x, id.y)
	for i in range(0, tiles.size(), 2):
		if tiles[i] == id.z and tiles[i + 1] == id.w:
			return true
	return false


## Whether a place lies on a street or a junction as it is drawn, for cell ci, cj.
func drawn(ci: int, cj: int, x: float, z: float) -> bool:
	var tile := Vector2i(floori(x / RoadStreamer.TILE), floori(z / RoadStreamer.TILE))
	var at := Vector2i(floori(x / SQUARE), floori(z / SQUARE))
	for tx in range(tile.x - 1, tile.x + 2):
		for tz in range(tile.y - 1, tile.y + 2):
			var list: PackedVector2Array = _squares(Vector4i(ci, cj, tx, tz)).get(at, PackedVector2Array())
			for i in range(0, list.size(), 3):
				if Geometry2D.point_is_inside_triangle(Vector2(x, z), list[i], list[i + 1], list[i + 2]):
					return true
	return false
