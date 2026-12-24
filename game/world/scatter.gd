class_name Scatter
extends Node3D
## Trees, bushes, rocks and grass. Trees and rocks are tied to the terrain
## chunks; grass grows in small squares around the camera.

var near_range := 105.0 # full tree models inside this distance, pictures beyond
const GRASS_CELL := 16.0
## Each tree changes to its far-away picture by itself (in the shader). Its square of land must
## be drawn both ways while any tree in it may be on either side of the change.
const SWAP_ROOM := 30.0
const SMALL_LAYER := 12 # visual layer number for grass, which cars do not mirror
const ROCKS := ["rock_07", "rock_09", "namaqualand_boulder_02", "stone_01"]

var world: World
var gen: WorldGen
var jobs: JobQueue
var player: Vehicle
var tree_level := 2 # 0 low .. 4 cinematic
var grass_radius := 72.0
var grass_near := 34.0
var grass_spacing_near := 0.5
var grass_spacing_far := 0.85
var grass_cells: Dictionary = {} # Vector2i -> {node, ring, state}
var grass_material: ShaderMaterial
var grass_mesh: ArrayMesh
var grass_mesh_far: ArrayMesh
var rock_meshes: Array[Mesh] = []
var rock_scale: Array[float] = []
var tree_count := 0
var _trunk_shapes: Dictionary = {}
var _grass_timer := 0.0
var _track_end: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _press_reach := -1.0
var _last_grass_cell := Vector2i(1 << 30, 0)


func _ready() -> void:
	gen = world.gen
	jobs = world.jobs
	world.terrain.chunk_ready = _on_chunk
	Flora.prepare()
	_load_rocks()
	_build_grass_mesh()
	grass_material = ShaderMaterial.new()
	grass_material.shader = load("res://game/shaders/grass.gdshader")
	grass_material.set_shader_parameter("cards", load("res://assets/foliage/grass_cards.png"))
	apply_quality()
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("graphics/"):
			apply_quality())
	world.shifted.append(_on_shift)


func set_player(v: Vehicle, _d: PlayerDriver) -> void:
	player = v


func apply_quality() -> void:
	var preset := String(Settings.v("graphics/preset"))
	var level: int = maxi(["low", "medium", "high", "ultra", "cinematic"].find(preset), 0)
	tree_level = level
	var far := float(Settings.v("graphics/draw_distance"))
	grass_radius = [0.0, 44.0, 72.0, 100.0, 130.0][level] * clampf(far, 0.6, 1.4)
	grass_near = [0.0, 24.0, 34.0, 46.0, 60.0][level]
	grass_spacing_near = [0.8, 0.62, 0.5, 0.42, 0.36][level]
	grass_spacing_far = [1.2, 1.0, 0.85, 0.7, 0.6][level]
	near_range = Args.number("near", [42.0, 58.0, 70.0, 90.0, 150.0][level])
	# Trees already standing change over at the new distance too.
	RenderingServer.global_shader_parameter_set("tree_swap", near_range)
	for mmi: Node in get_tree().get_nodes_in_group("tree_near"):
		(mmi as MultiMeshInstance3D).visibility_range_end = near_range + SWAP_ROOM
	for mmi: Node in get_tree().get_nodes_in_group("tree_far"):
		(mmi as MultiMeshInstance3D).visibility_range_begin = maxf(near_range - SWAP_ROOM, 0.0)
	if Args.has("no-grass"):
		grass_radius = 0.0
	grass_material.set_shader_parameter("fade_start", grass_radius * 0.6)
	grass_material.set_shader_parameter("fade_end", grass_radius * 0.98)
	for key: Vector2i in grass_cells.keys():
		_drop_grass(key)
	_last_grass_cell = Vector2i(1 << 30, 0)


func _load_rocks() -> void:
	for rock_name: String in ROCKS:
		var path := "res://assets/rocks/%s.glb" % rock_name
		if not ResourceLoader.exists(path):
			continue
		var scene: Node = (load(path) as PackedScene).instantiate()
		var found := scene.find_children("*", "MeshInstance3D", true, false)
		if not found.is_empty():
			var mi: MeshInstance3D = found[0]
			var box := mi.mesh.get_aabb()
			rock_meshes.append(mi.mesh)
			# Scaled so that every rock is about a metre across before its own size is applied.
			rock_scale.append(1.0 / maxf(maxf(box.size.x, box.size.z), 0.01))
		scene.free()


func _build_grass_mesh() -> void:
	grass_mesh = _grass_tuft(3, 3)
	# Further off, two flat cards do.
	grass_mesh_far = _grass_tuft(2, 2)


## Crossed cards that lean outward a little, each a picture of a clump of grass.
func _grass_tuft(cards: int, rows: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for c in cards:
		var a := PI * c / cards + 0.3
		var side := Vector3(cos(a), 0.0, sin(a))
		var n := Vector3(-side.z, 0.0, side.x)
		var lean := n * (0.16 if c % 2 == 0 else -0.16)
		var start := verts.size()
		for r in rows:
			var t := float(r) / (rows - 1)
			for s: float in [-1.0, 1.0]:
				verts.append(side * (0.58 * s) + n * (0.1 * (c - 1)) + lean * (t * t) + Vector3(0.0, t, 0.0))
				normals.append(n)
				uvs.append(Vector2(0.012 + 0.976 * (s * 0.5 + 0.5), 1.0 - t * 0.985))
				colors.append(Color(t, 0.0, 0.0, 1.0))
		for r in rows - 1:
			var p0 := start + r * 2
			indices.append_array(PackedInt32Array([p0, p0 + 2, p0 + 1, p0 + 1, p0 + 2, p0 + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-0.8, 0.0, -0.8), Vector3(1.6, 1.3, 1.6))
	return mesh


# ---------- trees, bushes and rocks, per terrain chunk ----------

func _on_chunk(key: Vector3i, info: Dictionary) -> void:
	if key.x > 3:
		return
	var node: Node3D = info["node"]
	var size: float = info["size"]
	var dist: float = Vector2(float(info["ox"]) + size * 0.5 - world.focus_x, float(info["oz"]) + size * 0.5 - world.focus_z).length()
	if world.sync_loading or dist < 200.0:
		# Close by: have the trees there the moment the ground appears.
		_deliver_scatter(_work_scatter(key), key, node)
	else:
		jobs.add(dist + 300.0, _work_scatter.bind(key), _deliver_scatter.bind(key, node))


## Runs on a worker thread: sorts the generator's plants into ready-to-draw lists.
func _work_scatter(key: Vector3i) -> Dictionary:
	var raw := gen.build_scatter(key.x, key.y, key.z)
	var out := {"near": {}, "far": {}, "rocks": {}, "trunks": []}
	if raw.is_empty():
		return out
	var size := TerrainStreamer.BASE * float(1 << key.x)
	var cells := 4 if key.x == 0 else 1
	var cell_size := size / cells
	for type in 5:
		var data: PackedFloat32Array = raw[type]
		var kind: String = Flora.TYPE_KIND[type]
		var is_tree := type <= 3
		var with_near := key.x == 0 or (not is_tree and key.x <= 1)
		var with_far := is_tree and Flora.has_impostor(kind)
		for i in range(0, data.size(), 5):
			var x := data[i]
			var y := data[i + 1]
			var z := data[i + 2]
			var s := data[i + 3]
			var rot := data[i + 4]
			var h := hash(Vector2(x + key.y * 131.0, z + key.z * 71.0))
			var variant := absi(h) % TreeBuilder.VARIANTS
			var r1 := float(absi(h >> 8) % 1000) / 1000.0
			var r2 := float(absi(h >> 18) % 1000) / 1000.0
			var kind_here := kind
			if type == 4 and r1 > 0.72:
				kind_here = "willow"
			var cx := mini(int(x / cell_size), cells - 1)
			var cz := mini(int(z / cell_size), cells - 1)
			var ox := (cx + 0.5) * cell_size
			var oz := (cz + 0.5) * cell_size
			var wide := s * lerpf(0.88, 1.12, r2)
			var c := cos(rot) * wide
			var sn := sin(rot) * wide
			var row := [c, 0.0, sn, x - ox, 0.0, s, 0.0, y - 0.15, -sn, 0.0, c, z - oz, r1, r2, (variant + 0.5) / TreeBuilder.VARIANTS, 0.0]
			if with_near:
				var nk := "%s|%d|%d|%d" % [kind_here, variant, cx, cz]
				if not out["near"].has(nk):
					out["near"][nk] = []
				(out["near"][nk] as Array).append_array(row)
			if with_far:
				var fk := "%s|%d|%d" % [kind, cx, cz]
				if not out["far"].has(fk):
					out["far"][fk] = []
				(out["far"][fk] as Array).append_array(row)
			if is_tree and key.x == 0:
				(out["trunks"] as Array).append([kind, Vector3(x, y, z), s])
	# Rocks.
	if key.x <= 1 and not rock_meshes.is_empty():
		var data: PackedFloat32Array = raw[5]
		for i in range(0, data.size(), 5):
			var h := absi(hash(Vector2(data[i] * 3.1 + key.y, data[i + 2] * 1.7 + key.z)))
			var which := h % rock_meshes.size()
			var s := data[i + 3] * 1.3 * rock_scale[which]
			var basis := Basis.from_euler(Vector3(float(h % 97) * 0.004, data[i + 4], float(h % 61) * 0.005)).scaled(Vector3(s, s * lerpf(0.7, 1.1, float(h % 13) / 13.0), s))
			var o := Vector3(data[i] - size * 0.5, data[i + 1] - 0.12 * data[i + 3], data[i + 2] - size * 0.5)
			if not out["rocks"].has(which):
				out["rocks"][which] = []
			(out["rocks"][which] as Array).append_array([basis.x.x, basis.y.x, basis.z.x, o.x, basis.x.y, basis.y.y, basis.z.y, o.y, basis.x.z, basis.y.z, basis.z.z, o.z])
			if key.x == 0 and data[i + 3] > 1.1:
				(out["trunks"] as Array).append(["rock", Vector3(data[i], data[i + 1], data[i + 2]), data[i + 3]])
	# Lists were gathered as plain arrays (which grow in place); pack them for drawing.
	for group: String in ["near", "far", "rocks"]:
		var d: Dictionary = out[group]
		for k: Variant in d.keys():
			d[k] = PackedFloat32Array(d[k] as Array)
	return out


static func _multimesh(buffer: PackedFloat32Array, mesh: Mesh, custom: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = buffer.size() / (16 if custom else 12)
	mm.buffer = buffer
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return mmi


func _deliver_scatter(result: Dictionary, key: Vector3i, target: Variant) -> void:
	# The ground it was for may have been unloaded (or the game closed) while this was being worked out.
	if not is_instance_valid(target):
		return
	var node: Node3D = target
	var size := TerrainStreamer.BASE * float(1 << key.x)
	var cells := 4 if key.x == 0 else 1
	var cell_size := size / cells
	var holder := Node3D.new()
	holder.name = "Plants"
	var count := 0
	var bushes: Array = []
	var near: Dictionary = result["near"]
	for nk: String in near:
		var parts := nk.split("|")
		var mesh := Flora.near_mesh(parts[0], int(parts[1]))
		var mmi := _multimesh(near[nk], mesh, true)
		mmi.position = Vector3((int(parts[2]) + 0.5) * cell_size, 0.0, (int(parts[3]) + 0.5) * cell_size)
		var is_tree: bool = float(TreeBuilder.TRUNK_RADIUS[parts[0]]) > 0.0
		if is_tree and Flora.has_impostor(parts[0]):
			mmi.visibility_range_end = near_range + SWAP_ROOM
			mmi.add_to_group("tree_near")
		elif not is_tree:
			mmi.visibility_range_end = 260.0
			bushes.append([mmi, near[nk]])
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if tree_level < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		holder.add_child(mmi)
		count += mmi.multimesh.instance_count
	var far: Dictionary = result["far"]
	for fk: String in far:
		var parts := fk.split("|")
		var mmi := _multimesh(far[fk], Flora.impostor(parts[0]), true)
		mmi.position = Vector3((int(parts[1]) + 0.5) * cell_size, 0.0, (int(parts[2]) + 0.5) * cell_size)
		if key.x == 0:
			mmi.visibility_range_begin = maxf(near_range - SWAP_ROOM, 0.0)
			mmi.add_to_group("tree_far")
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.x <= 1 and tree_level >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mmi)
		if key.x > 0:
			count += mmi.multimesh.instance_count
	var rocks: Dictionary = result["rocks"]
	for which: int in rocks:
		var mmi := _multimesh(rocks[which], rock_meshes[which], false)
		mmi.position = Vector3(size * 0.5, 0.0, size * 0.5)
		mmi.visibility_range_end = 420.0
		holder.add_child(mmi)
	# Solid trunks and boulders close by.
	var trunks: Array = result["trunks"]
	if not trunks.is_empty():
		var body := StaticBody3D.new()
		body.collision_layer = 4
		body.collision_mask = 0
		body.set_meta("surface", 0)
		for t: Array in trunks:
			var kind: String = t[0]
			var pos: Vector3 = t[1]
			var s: float = t[2]
			var shape: Shape3D
			var xf: Transform3D
			# Shapes come in a few fixed sizes: the physics engine cannot stretch them.
			var step := snappedf(s, 0.25)
			if kind == "rock":
				shape = _shape("rock", 0.55 * step, 1.0)
				xf = Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 0.15 * s, 0.0))
			else:
				shape = _shape(kind, float(TreeBuilder.TRUNK_RADIUS[kind]) * step, 5.0)
				xf = Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 2.3, 0.0))
			PhysicsServer3D.body_add_shape(body.get_rid(), shape.get_rid(), xf)
		holder.add_child(body)
	tree_count += count
	holder.tree_exiting.connect(func() -> void: tree_count -= count)
	node.add_child(holder)
	if key.x == 0:
		for b in bushes:
			world.knock.add_bushes(b[0], b[1])


func _shape(kind: String, radius: float, height: float) -> Shape3D:
	var key := "%s|%.2f" % [kind, radius]
	if not _trunk_shapes.has(key):
		if kind == "rock":
			var sphere := SphereShape3D.new()
			sphere.radius = radius
			_trunk_shapes[key] = sphere
		else:
			var cyl := CylinderShape3D.new()
			cyl.radius = radius * 0.9
			cyl.height = height
			_trunk_shapes[key] = cyl
	return _trunk_shapes[key]


# ---------- grass ----------

## Tells the grass where the player's wheels press it down, and where they were
## a moment ago, so that a track stays behind the car and then springs back.
func _press_grass(dt: float) -> void:
	var reach := 0.0
	if player != null and is_instance_valid(player) and grass_radius > 0.0:
		reach = 45.0
		var list := PackedVector4Array()
		for i in 4:
			# The first and the last axle: what is between them runs in the same track.
			var at: Vector3 = player.wheel_contact_pos[i if i < 2 else player.wheel_count - 4 + i]
			var on := 1.0 if player.to_local(at).length() < 9.0 else 0.0
			var old: Vector3 = _track_end[i]
			# The far end follows at the speed the grass gets up again, and never more than 16 m behind.
			old = at + (old - at) * exp(-dt / 1.6)
			if old.distance_to(at) > 16.0:
				old = at + (old - at).normalized() * 16.0
			_track_end[i] = old
			list.append(Vector4(at.x, at.y, at.z, on))
			list.append(Vector4(old.x, old.y, old.z, on * 0.5))
		grass_material.set_shader_parameter("pushers", list)
	if reach != _press_reach:
		_press_reach = reach
		grass_material.set_shader_parameter("push_reach", reach)


func _process(dt: float) -> void:
	_press_grass(dt)
	_grass_timer -= dt
	if _grass_timer > 0.0 or grass_radius <= 0.0:
		return
	_grass_timer = 0.12
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var wx := cam.global_position.x + world.origin_x
	var wz := cam.global_position.z + world.origin_z
	var here := Vector2i(int(floor(wx / GRASS_CELL)), int(floor(wz / GRASS_CELL)))
	if here == _last_grass_cell:
		return
	_last_grass_cell = here
	var reach := int(ceil(grass_radius / GRASS_CELL))
	var wanted: Dictionary = {}
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var cell := here + Vector2i(dx, dz)
			var centre := Vector2((cell.x + 0.5) * GRASS_CELL, (cell.y + 0.5) * GRASS_CELL)
			var d := centre.distance_to(Vector2(wx, wz))
			if d > grass_radius + GRASS_CELL * 0.7:
				continue
			wanted[cell] = 0 if d < grass_near else 1
	for cell: Vector2i in grass_cells.keys():
		if not wanted.has(cell):
			_drop_grass(cell)
	for cell: Vector2i in wanted:
		var ring: int = wanted[cell]
		if grass_cells.has(cell):
			var have: Dictionary = grass_cells[cell]
			# Only ever upgrade to denser grass while it is in view; thinning waits until it leaves.
			if int(have["ring"]) <= ring:
				continue
		var centre := Vector2((cell.x + 0.5) * GRASS_CELL, (cell.y + 0.5) * GRASS_CELL)
		var d := centre.distance_to(Vector2(wx, wz))
		var spacing := grass_spacing_near if ring == 0 else grass_spacing_far
		if not grass_cells.has(cell):
			grass_cells[cell] = {"ring": ring, "node": null, "want": ring}
		else:
			grass_cells[cell]["want"] = ring
		if world.sync_loading:
			_deliver_grass(gen.build_grass(cell.x, cell.y, GRASS_CELL, spacing), cell, ring)
		else:
			jobs.add(d * 0.5, gen.build_grass.bind(cell.x, cell.y, GRASS_CELL, spacing), _deliver_grass.bind(cell, ring))


func _drop_grass(cell: Vector2i) -> void:
	var c: Dictionary = grass_cells[cell]
	if c["node"] != null:
		(c["node"] as Node).queue_free()
	grass_cells.erase(cell)


func _deliver_grass(buffer: PackedFloat32Array, cell: Vector2i, ring: int) -> void:
	if not grass_cells.has(cell):
		return
	var c: Dictionary = grass_cells[cell]
	if int(c["want"]) != ring:
		return
	if c["node"] != null:
		(c["node"] as Node).queue_free()
		c["node"] = null
	c["ring"] = ring
	if buffer.is_empty():
		return
	var mmi := _multimesh(buffer, grass_mesh if ring == 0 else grass_mesh_far, true)
	mmi.material_override = grass_material
	mmi.layers = 1 << (SMALL_LAYER - 1)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.position = Vector3(cell.x * GRASS_CELL - world.origin_x, 0.0, cell.y * GRASS_CELL - world.origin_z)
	mmi.custom_aabb = AABB(Vector3(-1.0, -500.0, -1.0), Vector3(GRASS_CELL + 2.0, 6000.0, GRASS_CELL + 2.0))
	add_child(mmi)
	c["node"] = mmi


func _on_shift(_delta: Vector3) -> void:
	for cell: Vector2i in grass_cells:
		var node: Node3D = grass_cells[cell]["node"]
		if node != null:
			node.position = Vector3(cell.x * GRASS_CELL - world.origin_x, 0.0, cell.y * GRASS_CELL - world.origin_z)
