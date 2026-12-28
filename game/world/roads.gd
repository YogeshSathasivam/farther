class_name RoadStreamer
extends Node3D
## Draws the roads near the player and keeps the road network's data on hand
## for everything else that needs it (traffic, autodrive, the map).

const SECTION := 32 # road points per mesh section (192 m)
const CELL := 3000.0
const LOD_DIST := [520.0, 1150.0, 2100.0]
const LOD_STRIDE := [1, 2, 4]
const TILE := 256.0 # streets and junctions are merged into squares of this size (WorldGen::TILE)
const TILE_DIST := [260.0, 700.0, 2300.0] # from the nearest edge of what a square covers; only the first is solid
const MERGE := 4 # the kind of junction that is only a place where lanes part or come together, with no surface of its own
const CUSTOM := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

var gen: WorldGen
var world: World
var jobs: JobQueue
var material: ShaderMaterial
var junction_material: ShaderMaterial
var pavement_material: ShaderMaterial
var roads: Dictionary = {} # road key -> road record
var cells: Dictionary = {} # Vector2i -> 0 loading, 1 ready
var nodes: Dictionary = {} # node id -> node, see get_node in world_gen.cpp
var owned: Dictionary = {} # Vector2i -> what get_cell gave, with "keys" of its roads and "ids" of its nodes
var _open: Dictionary = {} # keys of the roads that are drawn in sections
var _tiles: Dictionary = {} # Vector4i(cell, square) -> how it is drawn now
var _timer := 0.0
var _ahead := Vector2i(1 << 30, 0) # the cell round which the motorways have been asked for
var cell_added: Callable # told of each cell that arrives, and what it holds
var cell_removed: Callable
var revision := 0 # goes up whenever roads or junctions come or go


func _ready() -> void:
	material = Surfaces.road_material(false)
	junction_material = Surfaces.road_material(true)
	pavement_material = Surfaces.pavement_material()


func _load_cell(cell: Vector2i) -> Dictionary:
	var out := world.places.cell(cell).duplicate()
	var keys: Array[Vector3i] = []
	var records: Array = []
	for n: int in out["roads"]:
		var d := gen.get_road(cell.x, cell.y, n)
		if not d.get("exists", false):
			continue
		var pts: PackedFloat64Array = d["points"]
		var count := pts.size() / 2
		var sections := 0 if d["in_town"] else int(ceil(float(count - 1) / SECTION))
		var mids := PackedFloat64Array()
		for s in sections:
			var m := mini(s * SECTION + SECTION / 2, count - 1)
			mids.append(pts[m * 2])
			mids.append(pts[m * 2 + 1])
		keys.append(Vector3i(cell.x, cell.y, n))
		records.append({"data": d, "n": count, "count": sections, "mids": mids, "sections": {}})
	var ids: Array[Vector3i] = []
	for node: Dictionary in out["nodes"]:
		ids.append(node["id"])
	out["keys"] = keys
	out["records"] = records
	out["ids"] = ids
	out["tiles"] = _tiles_of(cell, records)
	return out


## The squares of streets of a cell, each with the ground it really covers: a street belongs to the square
## of its middle, and a long one reaches well out of it.
func _tiles_of(cell: Vector2i, records: Array) -> Dictionary:
	var out := {}
	var squares := gen.get_street_tiles(cell.x, cell.y)
	for i in range(0, squares.size(), 2):
		out[Vector4i(cell.x, cell.y, squares[i], squares[i + 1])] = Rect2(squares[i] * TILE, squares[i + 1] * TILE, TILE, TILE)
	for record: Dictionary in records:
		if not record["data"]["in_town"]:
			continue
		var pts: PackedFloat64Array = record["data"]["points"]
		var mid := int(record["n"]) / 2
		var id := Vector4i(cell.x, cell.y, floori(pts[mid * 2] / TILE), floori(pts[mid * 2 + 1] / TILE))
		if not out.has(id):
			continue
		var area: Rect2 = out[id]
		for k in int(record["n"]):
			area = area.expand(Vector2(pts[k * 2], pts[k * 2 + 1]))
		out[id] = area
	return out


func _accept_cell(result: Dictionary, cell: Vector2i) -> void:
	if int(cells.get(cell, 1)) == 1: # gone again, or already here
		return
	cells[cell] = 1
	revision += 1
	for node: Dictionary in result["nodes"]:
		nodes[node["id"]] = node
	var keys: Array[Vector3i] = result["keys"]
	var records: Array = result["records"]
	result.erase("records")
	owned[cell] = result
	for i in keys.size():
		roads[keys[i]] = records[i]
		if int(records[i]["count"]) > 0:
			_open[keys[i]] = true
	var squares: Dictionary = result["tiles"]
	for id: Vector4i in squares:
		_tiles[id] = {"lod": -1, "node": null, "area": squares[id]}
	if cell_added.is_valid():
		cell_added.call(cell, result)


## Asks for the roads round a place before anything else.
func ask(fx: float, fz: float) -> void:
	var c0 := Vector2i(int(floor(fx / CELL)), int(floor(fz / CELL)))
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var cell := c0 + Vector2i(di, dj)
			if cells.get(cell, 0) != 1:
				cells[cell] = 0
				jobs.add(-2e8 + absi(di) + absi(dj), _load_cell.bind(cell), _accept_cell.bind(cell))


## Whether the roads round a place are known.
func has_near(fx: float, fz: float) -> bool:
	var c0 := Vector2i(int(floor(fx / CELL)), int(floor(fz / CELL)))
	for dj in range(-1, 2):
		for di in range(-1, 2):
			if cells.get(c0 + Vector2i(di, dj), 0) != 1:
				return false
	return true


## Loads road data around a point straight away. For spawning and loading screens.
func prime(fx: float, fz: float) -> void:
	var c0 := Vector2i(int(floor(fx / CELL)), int(floor(fz / CELL)))
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var cell := c0 + Vector2i(di, dj)
			if cells.get(cell, 0) != 1:
				cells[cell] = 0
				_accept_cell(_load_cell(cell), cell)
	_update_sections(fx, fz, true)
	_update_tiles(fx, fz, true)


## How many of the cells of roads round the player are known.
func ready_share() -> float:
	if cells.is_empty():
		return 0.0
	var n := 0
	for cell: Vector2i in cells:
		if int(cells[cell]) == 1:
			n += 1
	return float(n) / cells.size()


## Whether every road and street within reach of a place is drawn as it should be from there.
func finished(fx: float, fz: float, reach: float) -> bool:
	if not has_near(fx, fz):
		return false
	var at := Vector2(fx, fz)
	for key: Vector3i in _open:
		var road: Dictionary = roads[key]
		var mids: PackedFloat64Array = road["mids"]
		for s: int in road["count"]:
			if Vector2(mids[s * 2], mids[s * 2 + 1]).distance_to(at) < reach + 100.0: # half a section
				var sec: Dictionary = (road["sections"] as Dictionary).get(s, {})
				if int(sec.get("lod", -1)) < 0 or sec.has("pending"):
					return false
	for id: Vector4i in _tiles:
		var tile: Dictionary = _tiles[id]
		if (tile["area"] as Rect2).grow(reach).has_point(at) and (int(tile["lod"]) < 0 or tile.has("pending")):
			return false
	return true


func update(fx: float, fz: float, dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 0.35
	var c0 := Vector2i(int(floor(fx / CELL)), int(floor(fz / CELL)))
	for dj in range(-2, 3):
		for di in range(-2, 3):
			var cell := c0 + Vector2i(di, dj)
			if not cells.has(cell):
				cells[cell] = 0
				var far := Vector2((cell.x + 0.5) * CELL - fx, (cell.y + 0.5) * CELL - fz).length()
				jobs.add(far * 0.5, _load_cell.bind(cell), _accept_cell.bind(cell))
	if c0 != _ahead:
		# A motorway takes longer to lay out than all else in a cell, so that is done well before one needs it.
		_ahead = c0
		jobs.add(1.0e6, gen.motorways_ahead.bind((c0.x + 0.5) * CELL, (c0.y + 0.5) * CELL, CELL * 4.0), world.laid_ahead)
	# Forget cells that are far behind.
	var drop: Array[Vector2i] = []
	for cell: Vector2i in cells:
		if absi(cell.x - c0.x) > 3 or absi(cell.y - c0.y) > 3:
			drop.append(cell)
	for cell in drop:
		cells.erase(cell)
		if not owned.has(cell):
			continue
		revision += 1
		for id: Vector3i in owned[cell]["ids"]:
			nodes.erase(id)
		for key: Vector3i in owned[cell]["keys"]:
			for s: int in roads[key]["sections"]:
				var sec: Dictionary = roads[key]["sections"][s]
				if sec.get("node") != null:
					sec["node"].queue_free()
			roads.erase(key)
			_open.erase(key)
		if cell_removed.is_valid():
			cell_removed.call(cell)
		for id: Vector4i in owned[cell]["tiles"]:
			if _tiles[id].get("node") != null:
				_tiles[id]["node"].queue_free()
			_tiles.erase(id)
		owned.erase(cell)
	_update_sections(fx, fz, false)
	_update_tiles(fx, fz, false)


func _update_sections(fx: float, fz: float, now: bool) -> void:
	for key: Vector3i in _open:
		var road: Dictionary = roads[key]
		var mids: PackedFloat64Array = road["mids"]
		var sections: Dictionary = road["sections"]
		for s: int in road["count"]:
			var d := Vector2(mids[s * 2] - fx, mids[s * 2 + 1] - fz).length()
			var sec: Dictionary = sections.get(s, {})
			var current: int = sec.get("lod", -1)
			var want := -1
			for l in 3:
				# A section keeps its level a little past the boundary so it does not flicker.
				var limit: float = LOD_DIST[l] * (1.12 if current >= 0 and current <= l else 1.0)
				if d < limit:
					want = l
					break
			if want == current:
				sec.erase("pending") # it came back before the other one was made
				continue
			if sec.get("pending", -2) == want and not now:
				continue
			if want < 0:
				if sec.get("node") != null:
					sec["node"].queue_free()
				sections.erase(s)
				continue
			if sec.is_empty():
				sec = {"lod": -1, "node": null}
				sections[s] = sec
			sec["pending"] = want
			var i0 := s * SECTION
			var i1 := mini(i0 + SECTION, int(road["n"]) - 1)
			if now:
				_accept_section(_build_section(key, i0, i1, want), key, s, want)
			else:
				jobs.add(d - (2000.0 if want == 0 else 0.0), _build_section.bind(key, i0, i1, want), _accept_section.bind(key, s, want))


func _build_section(key: Vector3i, i0: int, i1: int, lod: int) -> Dictionary:
	var d := gen.build_road_section(key.x, key.y, key.z, i0, i1, LOD_STRIDE[lod])
	if d.is_empty():
		return {}
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = d["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = d["uvs"]
	arrays[Mesh.ARRAY_TEX_UV2] = d["uv2s"]
	arrays[Mesh.ARRAY_COLOR] = d["colors"]
	arrays[Mesh.ARRAY_INDEX] = d["indices"]
	var mesh := ArrayMesh.new()
	if d.has("custom"):
		arrays[Mesh.ARRAY_CUSTOM0] = d["custom"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOM)
	else:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var out := {"mesh": mesh, "ox": d["origin_x"], "oz": d["origin_z"]}
	if d.has("faces"):
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(d["faces"])
		out["shape"] = shape
	return out


func _accept_section(result: Dictionary, key: Vector3i, s: int, lod: int) -> void:
	if not roads.has(key):
		return
	var sections: Dictionary = roads[key]["sections"]
	if not sections.has(s):
		return
	var sec: Dictionary = sections[s]
	if sec.get("pending", -2) != lod:
		return
	sec.erase("pending")
	if result.is_empty():
		sec["lod"] = lod # nothing to draw, and no need to ask again
		return
	if sec.get("node") != null:
		sec["node"].queue_free()
	var node := MeshInstance3D.new()
	node.mesh = result["mesh"]
	node.material_override = material
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sec["ox"] = result["ox"]
	sec["oz"] = result["oz"]
	node.position = Vector3(sec["ox"] - world.origin_x, 0.0, sec["oz"] - world.origin_z)
	if result.has("shape"):
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("road", true)
		# Gravel roads are sealed where they run through a town or city, as they are drawn.
		var gravel: bool = int(roads[key]["data"]["cls"]) == 2
		if gravel:
			var built: PackedByteArray = roads[key]["data"]["built"]
			var mid := clampi(s * SECTION + SECTION / 2, 0, built.size() - 1)
			if built[mid] >= 2 and built[mid] <= 3:
				gravel = false
		body.set_meta("surface", 1 if gravel else 0)
		var col := CollisionShape3D.new()
		col.shape = result["shape"]
		body.add_child(col)
		node.add_child(body)
	add_child(node)
	sec["node"] = node
	sec["lod"] = lod


func _update_tiles(fx: float, fz: float, now: bool) -> void:
	for id: Vector4i in _tiles:
		var tile: Dictionary = _tiles[id]
		var area: Rect2 = tile["area"]
		var dx := maxf(maxf(area.position.x - fx, fx - area.end.x), 0.0)
		var dz := maxf(maxf(area.position.y - fz, fz - area.end.y), 0.0)
		var d := sqrt(dx * dx + dz * dz)
		var current: int = tile["lod"]
		var want := -1
		for l in 3:
			if d < float(TILE_DIST[l]) * (1.12 if current >= 0 and current <= l else 1.0):
				want = l
				break
		if want == current:
			tile.erase("pending") # it came back before the other one was made
			continue
		# What was asked for on a thread is not waited for when it must be there at once.
		if tile.get("pending", -2) == want and not (now and want < 2 and d < 400.0):
			continue
		if want < 0:
			if tile["node"] != null:
				tile["node"].queue_free()
			_tiles[id] = {"lod": -1, "node": null, "area": area}
			continue
		tile["pending"] = want
		if now and want < 2 and d < 400.0:
			_accept_tile(_build_tile(id, want, RoadCursor.side), id, want)
		else:
			jobs.add(d - (2000.0 if want == 0 else 0.0), _build_tile.bind(id, want, RoadCursor.side), _accept_tile.bind(id, want))


static func _surface(d: Dictionary) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = d["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = d["uvs"]
	arrays[Mesh.ARRAY_TEX_UV2] = d["uv2s"]
	arrays[Mesh.ARRAY_COLOR] = d["colors"]
	arrays[Mesh.ARRAY_CUSTOM0] = d["custom"]
	arrays[Mesh.ARRAY_INDEX] = d["indices"]
	return arrays


func _build_tile(id: Vector4i, lod: int, drive_side: float) -> Dictionary:
	var d := gen.build_street_tile(id.x, id.y, id.z, id.w, lod, drive_side)
	if d.is_empty():
		return {}
	var mesh := ArrayMesh.new()
	var materials: Array[Material] = []
	for part: String in ["road", "stone"]:
		if d.has(part) and not (d[part]["indices"] as PackedInt32Array).is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _surface(d[part]), [], {}, CUSTOM)
			materials.append(material if part == "road" else pavement_material)
	for i in materials.size():
		mesh.surface_set_material(i, materials[i])
	var out := {"mesh": mesh, "ox": d["origin_x"], "oz": d["origin_z"]}
	if d.has("faces"):
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(d["faces"])
		out["shape"] = shape
	return out


func _accept_tile(result: Dictionary, id: Vector4i, lod: int) -> void:
	if not _tiles.has(id):
		return
	var tile: Dictionary = _tiles[id]
	if tile.get("pending", -2) != lod:
		return
	tile.erase("pending")
	tile["lod"] = lod
	if tile["node"] != null:
		tile["node"].queue_free()
		tile["node"] = null
	if result.is_empty():
		return
	var node := MeshInstance3D.new()
	node.mesh = result["mesh"]
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile["ox"] = result["ox"]
	tile["oz"] = result["oz"]
	node.position = Vector3(float(tile["ox"]) - world.origin_x, 0.0, float(tile["oz"]) - world.origin_z)
	if result.has("shape"):
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("road", true)
		body.set_meta("surface", 0)
		var col := CollisionShape3D.new()
		col.shape = result["shape"]
		body.add_child(col)
		node.add_child(body)
	add_child(node)
	tile["node"] = node


func shift_origin() -> void:
	for key: Vector3i in _open:
		var sections: Dictionary = roads[key]["sections"]
		for s: int in sections:
			var sec: Dictionary = sections[s]
			if sec.get("node") != null:
				sec["node"].position = Vector3(sec["ox"] - world.origin_x, 0.0, sec["oz"] - world.origin_z)
	for id: Vector4i in _tiles:
		var tile: Dictionary = _tiles[id]
		if tile["node"] != null:
			tile["node"].position = Vector3(float(tile["ox"]) - world.origin_x, 0.0, float(tile["oz"]) - world.origin_z)


# --- Road data for other systems ---

func get_data(key: Vector3i) -> Dictionary:
	if roads.has(key):
		return roads[key]["data"]
	return {}


## The roads that meet at a node and are on hand, as [[key, starts_here], ...].
func roads_at(id: Vector3i) -> Array:
	var out: Array = []
	for arm: Array in (nodes[id] as Dictionary).get("arms", []) if nodes.has(id) else []:
		if roads.has(arm[0]):
			out.append(arm)
	return out


## The node a road comes to at its last point, or at its first.
func end_node(key: Vector3i, last: bool = true) -> Vector3i:
	return get_data(key).get("b_node" if last else "a_node", Vector3i.ZERO)
