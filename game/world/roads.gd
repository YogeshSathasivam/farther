class_name RoadStreamer
extends Node3D
## Draws the roads near the player and keeps the road network's data on hand
## for everything else that needs it (traffic, autodrive, the map).

const SECTION := 32 # road points per mesh section (192 m)
const CELL := 3000.0
const LOD_DIST := [520.0, 1150.0, 2100.0]
const LOD_STRIDE := [1, 2, 4]
const DI := [1, 0, 1, 1]
const DJ := [0, 1, 1, -1]

var gen: WorldGen
var world: World
var jobs: JobQueue
var material: ShaderMaterial
var junction_material: ShaderMaterial
var roads: Dictionary = {} # Vector3i(ci, cj, dir) -> road record
var cells: Dictionary = {} # Vector2i -> 0 loading, 1 ready
var nodes: Dictionary = {} # Vector2i -> node info Dictionary
var _junction_nodes: Dictionary = {}
var _timer := 0.0
var road_added: Callable
var road_removed: Callable


func _ready() -> void:
	material = Surfaces.road_material(false)
	junction_material = Surfaces.road_material(true)


func _load_cell(cell: Vector2i) -> Dictionary:
	var out := {"roads": {}, "node": gen.get_node(cell.x, cell.y)}
	for dir in 4:
		if gen.has_road(cell.x, cell.y, dir):
			var d := gen.get_road(cell.x, cell.y, dir)
			if d.get("exists", false):
				out["roads"][dir] = d
	return out


func _accept_cell(result: Dictionary, cell: Vector2i) -> void:
	if not cells.has(cell):
		return
	cells[cell] = 1
	nodes[cell] = result["node"]
	for dir: int in result["roads"]:
		var d: Dictionary = result["roads"][dir]
		var pts: PackedFloat64Array = d["points"]
		var n := pts.size() / 2
		var count := int(ceil(float(n - 1) / SECTION))
		var mids := PackedFloat64Array()
		for s in count:
			var m := mini(s * SECTION + SECTION / 2, n - 1)
			mids.append(pts[m * 2])
			mids.append(pts[m * 2 + 1])
		var key := Vector3i(cell.x, cell.y, dir)
		roads[key] = {"data": d, "n": n, "count": count, "mids": mids, "sections": {}}
		if road_added.is_valid():
			road_added.call(key, d)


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
	_update_junctions(fx, fz)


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
	# Forget cells that are far behind.
	var drop: Array[Vector2i] = []
	for cell: Vector2i in cells:
		if absi(cell.x - c0.x) > 3 or absi(cell.y - c0.y) > 3:
			drop.append(cell)
	for cell in drop:
		cells.erase(cell)
		nodes.erase(cell)
		if _junction_nodes.has(cell):
			_junction_nodes[cell].queue_free()
			_junction_nodes.erase(cell)
		for dir in 4:
			var key := Vector3i(cell.x, cell.y, dir)
			if roads.has(key):
				for s: int in roads[key]["sections"]:
					var sec: Dictionary = roads[key]["sections"][s]
					if sec.get("node") != null:
						sec["node"].queue_free()
				roads.erase(key)
				if road_removed.is_valid():
					road_removed.call(key)
	_update_sections(fx, fz, false)
	_update_junctions(fx, fz)


func _update_sections(fx: float, fz: float, now: bool) -> void:
	for key: Vector3i in roads:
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
			if want == current or sec.get("pending", -2) == want:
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
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var out := {"mesh": mesh, "ox": d["origin_x"], "oz": d["origin_z"]}
	if lod == 0:
		var verts: PackedVector3Array = d["vertices"]
		var inds: PackedInt32Array = d["indices"]
		var faces := PackedVector3Array()
		faces.resize(inds.size())
		for i in inds.size():
			faces[i] = verts[inds[i]]
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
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


func _update_junctions(fx: float, fz: float) -> void:
	_update_squares(fx, fz)
	for cell: Vector2i in nodes:
		var info: Dictionary = nodes[cell]
		if not info.get("exists", false):
			continue
		var d := Vector2(float(info["x"]) - fx, float(info["z"]) - fz).length()
		var has: bool = _junction_nodes.has(cell)
		if d < 2200.0 and not has:
			_junction_nodes[cell] = _make_junction(info)
		elif d > 2500.0 and has:
			_junction_nodes[cell].queue_free()
			_junction_nodes.erase(cell)


## Tells the land where the nearest town and city middles are, so it can lay asphalt there.
func _update_squares(fx: float, fz: float) -> void:
	if world.terrain == null or world.terrain.material == null:
		return
	var found: Array = []
	for cell: Vector2i in nodes:
		var info: Dictionary = nodes[cell]
		if not info.get("exists", false) or int(info["type"]) < 2 or int(info["type"]) > 3:
			continue
		var d := Vector2(float(info["x"]) - fx, float(info["z"]) - fz).length()
		if d < 3500.0:
			found.append([d, Vector4(float(info["x"]), float(info["z"]), float(info["radius"]) + 16.0, 0.0)])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var list: Array = []
	for i in 6:
		list.append(found[i][1] if i < found.size() else Vector4.ZERO)
	world.terrain.material.set_shader_parameter("town_squares", list)
	material.set_shader_parameter("town_squares", list)
	junction_material.set_shader_parameter("town_squares", list)


func _make_junction(info: Dictionary) -> Node3D:
	var radius: float = float(info["radius"]) + 1.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 40
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		for ring in [[0.0, 1.0, 0.0, 0.0], [1.0, 1.25, 0.0, -0.24]]:
			var r0: float = radius * ring[0]
			var r1: float = radius * ring[1]
			var p00 := Vector3(cos(a0) * r0, ring[2], sin(a0) * r0)
			var p01 := Vector3(cos(a1) * r0, ring[2], sin(a1) * r0)
			var p10 := Vector3(cos(a0) * r1, ring[3], sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, ring[3], sin(a1) * r1)
			for p: Vector3 in [p00, p11, p10, p00, p01, p11]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(Vector2(p.x, p.z).length(), 0.0))
				st.set_uv2(Vector2(radius, 1.0))
				st.set_color(Color(0.0, 0.0, 0.0, 1.0))
				st.add_vertex(p)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = junction_material
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_meta("wx", float(info["x"]))
	node.set_meta("wz", float(info["z"]))
	node.position = Vector3(float(info["x"]) - world.origin_x, float(info["y"]) - 0.015, float(info["z"]) - world.origin_z)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", 0)
	body.set_meta("road", true)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 1.0
	col.shape = shape
	col.position.y = -0.5
	body.add_child(col)
	node.add_child(body)
	add_child(node)
	return node


func shift_origin() -> void:
	for key: Vector3i in roads:
		var sections: Dictionary = roads[key]["sections"]
		for s: int in sections:
			var sec: Dictionary = sections[s]
			if sec.get("node") != null:
				sec["node"].position = Vector3(sec["ox"] - world.origin_x, 0.0, sec["oz"] - world.origin_z)
	for cell: Vector2i in _junction_nodes:
		var n: Node3D = _junction_nodes[cell]
		n.position = Vector3(float(n.get_meta("wx")) - world.origin_x, n.position.y, float(n.get_meta("wz")) - world.origin_z)


# --- Road data for other systems ---

func get_data(key: Vector3i) -> Dictionary:
	if roads.has(key):
		return roads[key]["data"]
	return {}


## Roads that meet at a node, as [[key, starts_here], ...].
func roads_at(cell: Vector2i) -> Array:
	var out: Array = []
	for dir in 4:
		var k := Vector3i(cell.x, cell.y, dir)
		if roads.has(k):
			out.append([k, true])
		var from := Vector3i(cell.x - DI[dir], cell.y - DJ[dir], dir)
		if roads.has(from):
			out.append([from, false])
	return out


func end_cell(key: Vector3i) -> Vector2i:
	return Vector2i(key.x + DI[key.z], key.y + DJ[key.z])
