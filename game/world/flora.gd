class_name Flora
extends RefCounted
## The plants of the world: meshes and materials for each kind of tree and
## bush, made once and shared.

const BRANCHES := "res://assets/foliage/%s_branches.png"
const BARK := {"fir": "bark_conifer", "pine": "bark_conifer", "broadleaf": "bark_broadleaf", "acacia": "bark_dry"}
const EVERGREEN := {"fir": true, "pine": true, "broadleaf": false, "acacia": false, "bush": false, "willow": false}
const TINT := {
	"fir": Color(0.62, 0.74, 0.6), "pine": Color(0.8, 0.9, 0.62), "broadleaf": Color(0.78, 0.92, 0.6),
	"acacia": Color(0.95, 0.95, 0.7), "bush": Color(0.8, 0.9, 0.66), "willow": Color(0.85, 0.92, 0.75),
}
# What the world generator's plant types are drawn as.
const TYPE_KIND := ["fir", "broadleaf", "pine", "acacia", "bush"]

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
	m.set_shader_parameter("evergreen", EVERGREEN[kind])
	m.set_shader_parameter("tint", TINT[kind])
	m.set_shader_parameter("bake", bake)
	_materials[key] = m
	return m


static func bark_material(kind: String, bake: int = 0) -> ShaderMaterial:
	var bark_name: String = BARK.get(kind, "bark_broadleaf")
	var key := "bark_%s_%d" % [bark_name, bake]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/foliage.gdshader")
	var path := "res://assets/foliage/%s_albedo.jpg" % bark_name
	if ResourceLoader.exists(path):
		m.set_shader_parameter("albedo_tex", load(path))
	m.set_shader_parameter("bark", true)
	m.set_shader_parameter("tint", Color(0.75, 0.72, 0.7))
	m.set_shader_parameter("bake", bake)
	_materials[key] = m
	return m


static func near_mesh(kind: String, variant: int, bake: int = 0) -> ArrayMesh:
	var key := "%s_%d_%d" % [kind, variant, bake]
	if _meshes.has(key):
		return _meshes[key]
	var parts := TreeBuilder.build(kind, variant)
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
