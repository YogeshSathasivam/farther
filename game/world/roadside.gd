class_name Roadside
extends Node3D
## What lines the open road between settlements: wooden fences round the
## fields, marker posts on the bends, and steel barriers where the ground
## falls away. The same for the same world number. Fences and posts break.

const REACH := 430.0
const STEP := 6.0
const PANEL := 3.0
const FENCE := 0
const POST := 1
const RAIL := 2

var world: World
var _built: Dictionary = {} # Vector4i(ci, cj, dir, section) -> Node3D, or null while on its way
var _timer := 0.0
var _meshes: Array[Mesh] = []
var _pieces: Array = [] # what a fence panel breaks into
var _post_pieces: Array = []


func _ready() -> void:
	_build_meshes()
	world.shifted.append(_on_shift)
	var signs: Node3D = preload("res://game/world/road_signs.gd").new()
	signs.name = "Signs"
	signs.set("world", world)
	add_child(signs)


static func _box(st: SurfaceTool, size: Vector3, at: Vector3, turn: Vector3 = Vector3.ZERO) -> void:
	var b := Basis.from_euler(turn)
	var h := size * 0.5
	for axis in 3:
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = s
			# u runs along the longer of the two other sides, so that the grain does too.
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			if size[v] > size[u]:
				var t := u
				u = v
				v = t
			var corners: Array[Vector3] = []
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p := Vector3.ZERO
				p[axis] = h[axis] * s
				p[u] = h[u] * c.x
				p[v] = h[v] * c.y
				corners.append(p)
			var order := [0, 1, 2, 0, 2, 3]
			if (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(n) > 0.0:
				order = [0, 2, 1, 0, 3, 2]
			for k: int in order:
				var p := corners[k]
				var q := at + b * p
				st.set_normal(b * n)
				st.set_uv(Vector2(p[u] + at.x, p[v] + at.y * 0.37 + axis))
				st.set_color(Color(clampf(q.y, 0.0, 1.0), 1.0, 1.0))
				st.add_vertex(q)


static func _made(parts: Array, material: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Array in parts:
		_box(st, p[0], p[1], p[2] if p.size() > 2 else Vector3.ZERO)
	st.set_material(material)
	return st.commit()


func _build_meshes() -> void:
	var wood := ShaderMaterial.new()
	wood.shader = load("res://game/shaders/timber.gdshader")
	# A panel spans x = -1.5 .. 1.5, with its post at the start.
	var post := [Vector3(0.12, 1.65, 0.12), Vector3(-PANEL * 0.5, 0.56, 0.0), Vector3(0.0, 0.05, 0.02)]
	var rails := [
		[Vector3(PANEL + 0.12, 0.11, 0.035), Vector3(0.0, 0.42, 0.075), Vector3(0.0, 0.0, 0.006)],
		[Vector3(PANEL + 0.12, 0.1, 0.035), Vector3(0.0, 0.8, 0.075), Vector3(0.0, 0.0, -0.009)],
		[Vector3(PANEL + 0.12, 0.12, 0.035), Vector3(0.0, 1.18, 0.075), Vector3(0.0, 0.0, 0.004)]]
	_meshes.append(_made([post] + rails, wood))
	_pieces = [_made([post], wood), _made([rails[0]], wood)]
	for r: Array in rails.slice(1):
		# The upper rails snap in two, not quite in the middle.
		var size: Vector3 = r[0]
		var cut := 0.4 if _pieces.size() == 2 else 0.58
		_pieces.append(_made([[Vector3(size.x * cut, size.y, size.z), (r[1] as Vector3) - Vector3(size.x * (1.0 - cut) * 0.5, 0.0, 0.0)]], wood))
		_pieces.append(_made([[Vector3(size.x * (1.0 - cut), size.y, size.z), (r[1] as Vector3) + Vector3(size.x * cut * 0.5, 0.0, 0.0)]], wood))
	# A white marker post with a dark band and a reflector facing the traffic (+z).
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.72, 0.72, 0.69)
	white.roughness = 0.55
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.03, 0.035)
	dark.roughness = 0.5
	var glass := Headlamps.sheeting(Color(0.95, 0.36, 0.05), 3.0)
	var marker := _made([[Vector3(0.11, 1.2, 0.05), Vector3(0.0, 0.4, 0.0)]], white)
	for part: Array in [[[Vector3(0.114, 0.24, 0.054), Vector3(0.0, 0.8, 0.0)], dark], [[Vector3(0.05, 0.16, 0.062), Vector3(0.0, 0.8, 0.0)], glass]]:
		marker.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _made([part[0]], part[1]).surface_get_arrays(0))
		marker.surface_set_material(marker.get_surface_count() - 1, part[1])
	_meshes.append(marker)
	_post_pieces = [marker]
	_meshes.append(_barrier())


func barrier_mesh() -> Mesh:
	return _meshes[RAIL]


## A four-metre length of steel barrier, its folded face towards the road (+z), on one post.
func _barrier() -> ArrayMesh:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.5, 0.52, 0.53)
	steel.metallic = 0.85
	steel.roughness = 0.42
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(st, Vector3(0.09, 1.3, 0.14), Vector3(0.0, 0.05, -0.12))
	var face := [Vector2(0.44, -0.01), Vector2(0.47, 0.03), Vector2(0.53, 0.05), Vector2(0.58, 0.0), Vector2(0.605, -0.025), Vector2(0.63, 0.0), Vector2(0.68, 0.05), Vector2(0.74, 0.03), Vector2(0.77, -0.01)]
	for k in face.size() - 1:
		var a: Vector2 = face[k]
		var b: Vector2 = face[k + 1]
		var n := Vector3(0.0, -(b.y - a.y), b.x - a.x).normalized()
		var p := [Vector3(-2.03, a.x, a.y), Vector3(2.03, a.x, a.y), Vector3(2.03, b.x, b.y), Vector3(-2.03, b.x, b.y)]
		for order: Array in [[0, 2, 1, 0, 3, 2, 1.0], [0, 1, 2, 0, 2, 3, -1.0]]:
			for j in 6:
				st.set_normal(n * float(order[6]))
				st.set_uv(Vector2.ZERO)
				st.set_color(Color.WHITE)
				st.add_vertex(p[order[j]] - Vector3(0.0, 0.0, 0.004 if j >= 0 and float(order[6]) < 0.0 else 0.0))
	st.set_material(steel)
	return st.commit()


func _process(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0 and not world.sync_loading:
		return
	_timer = 0.4
	var here := Vector2(world.focus_x, world.focus_z)
	var wanted: Dictionary = {}
	for key: Vector3i in world.roads.roads:
		var road: Dictionary = world.roads.roads[key]
		var mids: PackedFloat64Array = road["mids"]
		for s: int in road["count"]:
			var d := Vector2(mids[s * 2] - here.x, mids[s * 2 + 1] - here.y).length()
			var id := Vector4i(key.x, key.y, key.z, s)
			if d < REACH + 60.0:
				wanted[id] = true
			if d < REACH and not _built.has(id):
				_built[id] = null
				var i0 := s * RoadStreamer.SECTION
				world.jobs.add(d + 150.0, _work.bind(road["data"], key, i0, mini(i0 + RoadStreamer.SECTION, int(road["n"]) - 1)), _deliver.bind(id))
	for id: Vector4i in _built.keys():
		if not wanted.has(id):
			if _built[id] != null:
				(_built[id] as Node).queue_free()
			_built.erase(id)


## Runs on a worker: where everything stands along one stretch.
func _work(d: Dictionary, key: Vector3i, i0: int, i1: int) -> Dictionary:
	var gen := world.gen
	var pts: PackedFloat64Array = d["points"]
	var built: PackedByteArray = d["built"]
	var bridge: PackedByteArray = d["bridge"]
	var tunnel: PackedByteArray = d.get("tunnel", PackedByteArray())
	var hw := float(d["half_width"])
	var n := pts.size() / 2
	var ox := pts[i0 * 2]
	var oz := pts[i0 * 2 + 1]
	var out: Array = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	var cls := int(d["cls"])
	if int(d.get("kind", 0)) >= 2:
		_fast(d, i0, i1, ox, oz, out[RAIL])
		return {"ox": ox, "oz": oz, "lists": out}
	for side: float in [-1.0, 1.0]:
		var drops: PackedFloat32Array = d["drop_r"] if side > 0.0 else d["drop_l"]
		# Whole fields are fenced or not, a few hundred metres at a time.
		var h := absi(hash(Vector4i(key.x * 4 + key.z, key.y, i0 / 96, int(side) + gen.get_seed() % 9973)))
		var want_fence := h % 100 < 62
		var offset := hw + 4.6 + float(h / 100 % 10) * 0.12
		var last := Vector3.INF
		for i in range(i0, i1):
			var open := built[i] == 0 and bridge[i] == 0 and bridge[i + 1] == 0 and i > 6 and i < n - 8 and (tunnel.is_empty() or (tunnel[i] == 0 and tunnel[i + 1] == 0))
			if not open:
				last = Vector3.INF
				continue
			var mid := TownBuilder.road_at(d, i + 0.5)
			var fields := gen.biome_at(float(mid["x"]) + -float(mid["tz"]) * side * 14.0, float(mid["z"]) + float(mid["tx"]) * side * 14.0) if i % 4 == 0 or last == Vector3.INF else PackedFloat32Array()
			var steep := drops[i] < -3.2 and drops[i + 1] < -3.2
			# Nothing across the way into an airfield, a quarry or a circuit.
			var by := gen.surface_at(float(mid["x"]) - float(mid["tz"]) * side * (hw + 3.0), float(mid["z"]) + float(mid["tx"]) * side * (hw + 3.0))
			if by[11] < 7.0:
				last = Vector3.INF
				continue
			if steep and cls != 2:
				# Three posts of barrier for every two samples of road.
				for k in 2:
					var a := _beside(gen, d, i + k * 0.5, side * (hw + 0.95), ox, oz, true)
					var b := _beside(gen, d, i + (k + 1) * 0.5, side * (hw + 0.95), ox, oz, true)
					_place(out[RAIL], a, b, 4.0, -side)
				last = Vector3.INF
				continue
			if not fields.is_empty():
				want_fence = h % 100 < 62 and fields[8] > 0.25 and fields[7] < 0.6 and cls != 0 or h % 100 < 14 and fields[4] > -0.1 and fields[6] < 0.3 and fields[2] < 0.3
			if want_fence:
				for k in 2:
					var a := last
					if a == Vector3.INF:
						a = _beside(gen, d, i + k * 0.5, side * offset, ox, oz, false)
					var b := _beside(gen, d, i + (k + 1) * 0.5, side * offset, ox, oz, false)
					last = b
					# Not across another road, nor through deep cuttings and water.
					var s := gen.surface_at(b.x + ox, b.z + oz)
					if absf(b.y - a.y) > 1.4 or s[4] < offset - 0.6 or s[6] < 0.8 or s[9] > 0.5 or int(s[0]) == 7:
						last = Vector3.INF
						continue
					_place(out[FENCE], a, b, PANEL, -side)
			else:
				last = Vector3.INF
			# Marker posts: close together on bends, far apart on the straight.
			if cls != 2:
				var before := TownBuilder.road_at(d, i - 2.5)
				var after := TownBuilder.road_at(d, i + 3.5)
				var turn := absf(float(before["tx"]) * float(after["tz"]) - float(before["tz"]) * float(after["tx"]))
				if i % (3 if turn > 0.18 else (6 if turn > 0.08 else 16)) == 0:
					var p := _beside(gen, d, i, side * (hw + 1.35), ox, oz, false)
					var t := Vector3(float(mid["tx"]), 0.0, float(mid["tz"]))
					_place(out[POST], p - Vector3(-t.z, 0.0, t.x) * 0.5, p + Vector3(-t.z, 0.0, t.x) * 0.5, 1.0, 1.0)
	return {"ox": ox, "oz": oz, "lists": out}


## A motorway or a slip road: steel barriers back to back down the middle, and along each side
## where the ground falls away or a bridge carries it, but never where two roads run together, nor
## into a roundabout: the road's own line goes on to the middle of that.
func _fast(d: Dictionary, i0: int, i1: int, ox: float, oz: float, rails: PackedFloat32Array) -> void:
	var bridge: PackedByteArray = d["bridge"]
	var beside: PackedByteArray = d["beside"]
	var gen := world.gen
	var keep_out: Array[Vector3] = [] # x, z and how far around
	var lanes := others(gen, d, i0, i1)
	for end: String in ["a_node", "b_node"]:
		var id: Vector3i = d[end]
		var node := gen.get_node(id.x, id.y, id.z)
		if int(node.get("control", RoadStreamer.MERGE)) != RoadStreamer.MERGE and (node["arms"] as Array).size() > 2:
			keep_out.append(Vector3(float(node["x"]), float(node["z"]), float(node["radius"]) + 2.0))
	for i in range(i0, i1):
		for k in 2:
			var f := i + k * 0.5
			var here := TownBuilder.road_at(d, f + 0.25)
			if keep_out.any(func(c: Vector3) -> bool: return Vector2(float(here["x"]) - c.x, float(here["z"]) - c.y).length() < c.z):
				continue
			if float(d["median"]) > 1.0:
				for face: float in [-1.0, 1.0]:
					_place(rails, _beside(gen, d, f, face * 0.12, ox, oz, true), _beside(gen, d, f + 0.5, face * 0.12, ox, oz, true), 4.0, face)
			for side: float in [-1.0, 1.0]:
				if beside[i] == 1 or beside[i + 1] == 1:
					continue
				var edge: PackedFloat32Array = d["right"] if side > 0.0 else d["left"]
				var drops: PackedFloat32Array = d["drop_r"] if side > 0.0 else d["drop_l"]
				var up := bridge[i] == 1 or bridge[i + 1] == 1
				if up or (drops[i] < -2.0 and drops[i + 1] < -2.0):
					var out := side * (lerpf(edge[i], edge[i + 1], k * 0.5 + 0.25) + (0.25 if up else 0.8))
					if on_lane(lanes, _beside(gen, d, f, out, 0.0, 0.0, true)) or on_lane(lanes, _beside(gen, d, f + 0.5, out, 0.0, 0.0, true)):
						continue
					_place(rails, _beside(gen, d, f, out, ox, oz, true), _beside(gen, d, f + 0.5, out, ox, oz, true), 4.0, -side)


## The roads at the ends of a motorway or a slip road and at the ends of those, near one stretch of it: pieces of
## [from, to, half the width, height, paving to the left, paving to the right]. A slip road may run beside a motorway that it only meets further on.
static func others(gen: WorldGen, d: Dictionary, i0: int, i1: int) -> Array:
	var pts: PackedFloat64Array = d["points"]
	var middle := Vector2(pts[i0 * 2] + pts[i1 * 2], pts[i0 * 2 + 1] + pts[i1 * 2 + 1]) * 0.5
	var reach := (i1 - i0) * 3.0 + 60.0
	var out: Array = []
	var seen := {}
	var ends: Array = [d["a_node"], d["b_node"]]
	for hop in 2:
		var beyond: Array = []
		for id: Vector3i in ends:
			for arm: Array in gen.get_node(id.x, id.y, id.z).get("arms", []):
				if seen.has(arm[0]):
					continue
				seen[arm[0]] = true
				var o := gen.get_road(arm[0].x, arm[0].y, arm[0].z)
				if o.is_empty() or o["points"] == pts:
					continue
				if hop == 0:
					beyond.append(o["a_node"])
					beyond.append(o["b_node"])
				var line: PackedFloat64Array = o["points"]
				var ys: PackedFloat32Array = o["y"]
				var half := float(o["half_width"])
				var left: PackedFloat32Array = o.get("left", PackedFloat32Array())
				var right: PackedFloat32Array = o.get("right", PackedFloat32Array())
				for i in line.size() / 2 - 1:
					var a := Vector2(line[i * 2], line[i * 2 + 1])
					if a.distance_to(middle) < reach:
						out.append([a, Vector2(line[i * 2 + 2], line[i * 2 + 3]), half, ys[i], minf(left[i], left[i + 1]) if left.size() > i + 1 else half, minf(right[i], right[i + 1]) if right.size() > i + 1 else half])
		ends = beyond
	return out


## Whether something would stand on the lanes or the paving of one of them.
static func on_lane(lanes: Array, p: Vector3) -> bool:
	var at := Vector2(p.x, p.z)
	for piece: Array in lanes:
		var on_right := ((piece[1] as Vector2) - (piece[0] as Vector2)).cross(at - (piece[0] as Vector2)) > 0.0
		var wide := maxf(float(piece[2]) + 0.3, float(piece[5] if on_right else piece[4]))
		if Geometry2D.get_closest_point_to_segment(at, piece[0], piece[1]).distance_to(at) < wide and absf(p.y - float(piece[3])) < 3.0:
			return true
	return false


## A point beside the road, on the ground or level with the road's own edge.
static func _beside(gen: WorldGen, d: Dictionary, f: float, lateral: float, ox: float, oz: float, with_road: bool) -> Vector3:
	var r := TownBuilder.road_at(d, f)
	var x := float(r["x"]) - float(r["tz"]) * lateral
	var z := float(r["z"]) + float(r["tx"]) * lateral
	var y := float(r["y"]) + float(r["bank"]) * lateral - 0.1 if with_road else gen.height(x, z)
	return Vector3(x - ox, y, z - oz)


## One instance between two points: stretched along the line and sheared to the slope, upright all the same.
static func _place(list: PackedFloat32Array, a: Vector3, b: Vector3, length: float, face: float) -> void:
	var along := (b - a) / length
	var side := Vector3(-along.z, 0.0, along.x).normalized() * face
	if face < 0.0:
		along = -along
		side = Vector3(-along.z, 0.0, along.x).normalized()
	var mid := (a + b) * 0.5
	list.append_array([along.x, 0.0, side.x, mid.x, along.y, 1.0, 0.0, mid.y, along.z, 0.0, side.z, mid.z])


func _deliver(result: Dictionary, id: Vector4i) -> void:
	if not _built.has(id):
		return
	var node := Node3D.new()
	node.set_meta("wx", result["ox"])
	node.set_meta("wz", result["oz"])
	node.position = Vector3(float(result["ox"]) - world.origin_x, 0.0, float(result["oz"]) - world.origin_z)
	add_child(node)
	_built[id] = node
	var lists: Array = result["lists"]
	for what in 3:
		var buffer: PackedFloat32Array = lists[what]
		if buffer.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[what]
		mm.instance_count = buffer.size() / 12
		mm.buffer = buffer
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		Fades.far(mmi, [REACH, 260.0, REACH][what], 50.0)
		mmi.layers = 1 << (Scatter.SMALL_LAYER - 1)
		node.add_child(mmi)
		if what == FENCE:
			world.knock.add_panels(mmi, buffer, PANEL * 0.5, 1.3, 34.0, _pieces)
		elif what == POST:
			world.knock.add_panels(mmi, buffer, 0.05, 1.0, 5.0, _post_pieces)
		else:
			_solid(node, buffer)


## Barriers hold a car back.
func _solid(node: Node3D, buffer: PackedFloat32Array) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	var mat := PhysicsMaterial.new()
	mat.friction = 0.15 # cars slide along it
	body.physics_material_override = mat
	node.add_child(body)
	var faces := PackedVector3Array()
	for i in range(0, buffer.size(), 12):
		var along := Vector3(buffer[i], buffer[i + 4], buffer[i + 8]) * 2.0
		var mid := Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11])
		var a := mid - along
		var b := mid + along
		var up := Vector3(0.0, 0.95, 0.0)
		faces.append_array([a, b, b + up, a, b + up, a + up])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)


func _on_shift(_delta: Vector3) -> void:
	for id: Vector4i in _built:
		var node: Node3D = _built[id]
		if node != null:
			node.position = Vector3(float(node.get_meta("wx")) - world.origin_x, 0.0, float(node.get_meta("wz")) - world.origin_z)
