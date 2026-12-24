class_name Flora
extends RefCounted
## The plants of the world: meshes and materials for each kind of tree and
## bush, made once and shared.

const BRANCHES := "res://assets/foliage/%s_branches.png"
const DETAIL := "res://assets/foliage/%s_detail.png"
const BARK := {"fir": "bark_conifer", "pine": "bark_conifer", "broadleaf": "bark_broadleaf", "acacia": "bark_dry"}
const EVERGREEN := {"fir": true, "pine": true, "broadleaf": false, "acacia": false, "bush": false, "willow": false}
const TINT := {
	"fir": Vector3(0.8, 0.95, 0.85), "pine": Vector3(0.9, 0.9, 0.85), "broadleaf": Vector3(0.7, 0.98, 1.3),
	"acacia": Vector3(0.75, 0.8, 0.75), "bush": Vector3(0.6, 0.72, 0.6), "willow": Vector3(0.7, 0.85, 0.65),
}
# What the world generator's plant types are drawn as.
const TYPE_KIND := ["fir", "broadleaf", "pine", "acacia", "bush"]

static var _parts: Dictionary = {} # worked out but not yet made into meshes
static var _meshes: Dictionary = {}
static var _impostors: Dictionary = {}
static var _materials: Dictionary = {}


static func leaf_material(kind: String, bake: int = 0) -> ShaderMaterial:
	var key := "leaf_%s_%d" % [kind, bake]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/foliage.gdshader")
	if ResourceLoader.exists(BRANCHES % kind):
		m.set_shader_parameter("albedo_tex", load(BRANCHES % kind))
		m.set_shader_parameter("detail_tex", load(DETAIL % kind))
	m.set_shader_parameter("swaps", bake == 0 and has_impostor(kind))
	m.set_shader_parameter("evergreen", EVERGREEN[kind])
	m.set_shader_parameter("tint", TINT[kind])
	m.set_shader_parameter("bake", bake)
	_materials[key] = m
	return m


static func bark_material(kind: String, bake: int = 0) -> ShaderMaterial:
	var bark_name: String = BARK.get(kind, "bark_broadleaf")
	var key := "bark_%s_%d_%s" % [bark_name, bake, has_impostor(kind)]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/foliage.gdshader")
	var path := "res://assets/foliage/%s_albedo.jpg" % bark_name
	if ResourceLoader.exists(path):
		m.set_shader_parameter("albedo_tex", load(path))
	m.set_shader_parameter("bark", true)
	m.set_shader_parameter("tint", Vector3(0.62, 0.6, 0.58))
	m.set_shader_parameter("swaps", bake == 0 and has_impostor(kind))
	m.set_shader_parameter("bake", bake)
	_materials[key] = m
	return m


static func near_mesh(kind: String, variant: int, bake: int = 0) -> ArrayMesh:
	var key := "%s_%d_%d" % [kind, variant, bake]
	if _meshes.has(key):
		return _meshes[key]
	var parts: Array = _parts.get("%s_%d" % [kind, variant], [])
	if parts.is_empty():
		parts = TreeBuilder.build(kind, variant)
	var mesh := ArrayMesh.new()
	if not (parts[0] as Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[0])
		mesh.surface_set_material(mesh.get_surface_count() - 1, bark_material(kind, bake))
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[1])
	mesh.surface_set_material(mesh.get_surface_count() - 1, leaf_material(kind, bake))
	var size: Vector2 = TreeBuilder.SIZE[kind]
	mesh.custom_aabb = AABB(Vector3(-size.y, -1.0, -size.y), Vector3(size.y * 2.0, size.x * 1.25 + 1.0, size.y * 2.0))
	_meshes[key] = mesh
	return mesh


## Works out every tree and bush on all processor cores and readies them for drawing.
## Done while a drive loads, so that the first tree of a kind never holds up a frame.
static func prepare() -> void:
	if _meshes.has("fir_0_0"):
		return
	var todo: Array = []
	for kind: String in TreeBuilder.KINDS:
		for v in TreeBuilder.VARIANTS:
			todo.append([kind, v])
	var made: Array = []
	made.resize(todo.size())
	# One of each kind by itself first: see JobQueue for why new code must not start on many threads at once.
	var rest: PackedInt32Array = []
	for i in todo.size():
		if i % TreeBuilder.VARIANTS == 0:
			made[i] = TreeBuilder.build(todo[i][0], todo[i][1])
		else:
			rest.append(i)
	var task := WorkerThreadPool.add_group_task(func(k: int) -> void: made[rest[k]] = TreeBuilder.build(todo[rest[k]][0], todo[rest[k]][1]), rest.size(), -1, true)
	WorkerThreadPool.wait_for_group_task_completion(task)
	for i in todo.size():
		_parts["%s_%d" % todo[i]] = made[i]
		near_mesh(todo[i][0], todo[i][1])
		impostor(todo[i][0])
	_parts.clear()


static func has_impostor(kind: String) -> bool:
	return ResourceLoader.exists("res://assets/foliage/impostor_%s_albedo.png" % kind)


## The far-away version, or null when its pictures have not been made.
static func impostor(kind: String) -> ArrayMesh:
	if _impostors.has(kind):
		return _impostors[kind]
	var mesh: ArrayMesh = null
	if has_impostor(kind):
		mesh = TreeBuilder.impostor_mesh(kind)
		var m := ShaderMaterial.new()
		m.shader = load("res://game/shaders/impostor.gdshader")
		m.set_shader_parameter("albedo_tex", load("res://assets/foliage/impostor_%s_albedo.png" % kind))
		m.set_shader_parameter("normal_tex", load("res://assets/foliage/impostor_%s_normal.png" % kind))
		m.set_shader_parameter("evergreen", EVERGREEN[kind])
		m.set_shader_parameter("variants", float(TreeBuilder.VARIANTS))
		mesh.surface_set_material(0, m)
	_impostors[kind] = mesh
	return mesh
