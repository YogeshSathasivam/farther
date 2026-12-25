class_name Flora
extends RefCounted
## The plants of the world: meshes and materials for each kind of tree and
## bush, made once and shared.

const FAR_ALBEDO := "res://assets/foliage/far_albedo.webp"
const FAR_NORMAL := "res://assets/foliage/far_normal.webp"
const EVERGREEN := ["fir", "pine", "olive", "cypress", "palm", "acacia", "heather", "gorse", "reed", "log", "stump"]
const TINT := {
	"fir": Vector3(0.8, 0.95, 0.85), "pine": Vector3(0.9, 0.9, 0.85), "broadleaf": Vector3(0.7, 0.98, 1.3), "acacia": Vector3(0.75, 0.8, 0.75),
	"birch": Vector3(0.92, 1.12, 1.1), "olive": Vector3(0.85, 0.9, 0.9), "cypress": Vector3(0.55, 0.68, 0.55), "palm": Vector3(0.72, 0.8, 0.7),
	"poplar": Vector3(0.72, 1.0, 1.15), "snag": Vector3(0.7, 0.68, 0.66),
	"bush": Vector3(0.6, 0.72, 0.6), "willow": Vector3(0.7, 0.85, 0.65), "fern": Vector3(0.42, 0.62, 0.34), "heather": Vector3(0.7, 0.62, 0.62),
	"reed": Vector3(0.75, 0.8, 0.7), "gorse": Vector3(0.7, 0.75, 0.6), "log": Vector3(0.6, 0.55, 0.5), "stump": Vector3.ONE, "vine": Vector3(0.62, 0.95, 0.9),
}
## The groups WorldGen.build_scatter() sorts plants into, as the kind each is closest to.
const TYPE_KIND := ["fir", "broadleaf", "pine", "acacia", "bush"]
## The sheet of far-away pictures: a column for each kind of tree and two more for leafless
## ones, a row for each shape seen from the front and from the side.
const FAR_COLS := 12
const FAR_BARE := ["broadleaf", "birch"]

static var _parts: Dictionary = {} # worked out but not yet made into meshes
static var _meshes: Dictionary = {}
static var _shades: Dictionary = {}
static var _impostors: Dictionary = {}
static var _materials: Dictionary = {}


## One material does the whole plant, leaves and wood. bake: 1 colour, 2 direction, for the far-away
## pictures; 3 and 4 the same without leaves.
static func material(kind: String, bake: int = 0) -> ShaderMaterial:
	var key := "%s_%d" % [kind, bake]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/foliage.gdshader")
	m.set_shader_parameter("leaf_tex", load("res://assets/foliage/leaves.webp"))
	m.set_shader_parameter("detail_tex", load("res://assets/foliage/leaves_detail.webp"))
	m.set_shader_parameter("bark_tex", load("res://assets/foliage/bark.jpg"))
	m.set_shader_parameter("swaps", bake == 0 and has_impostor(kind))
	m.set_shader_parameter("evergreen", EVERGREEN.has(kind))
	# In winter the leaves of these are swapped for bare twigs.
	var place: int = TreeBuilder.LEAF[kind]
	var bare: int = TreeBuilder.LEAF["snag"]
	m.set_shader_parameter("to_bare", Vector2(bare % 4 - place % 4, bare / 4 - place / 4) * 0.25)
	m.set_shader_parameter("tint", TINT[kind])
	m.set_shader_parameter("bake", bake)
	_materials[key] = m
	return m


static func near_mesh(kind: String, variant: int) -> ArrayMesh:
	var key := "%s_%d" % [kind, variant]
	if _meshes.has(key):
		return _meshes[key]
	var arrays: Array = _parts.get(key, [])
	if arrays.is_empty():
		arrays = TreeBuilder.build(kind, variant)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material(kind))
	var size: Vector2 = TreeBuilder.SIZE[kind]
	mesh.custom_aabb = AABB(Vector3(-size.y, -1.0, -size.y), Vector3(size.y * 2.0, size.x * 1.25 + 1.0, size.y * 2.0))
	_meshes[key] = mesh
	return mesh


## What throws a near tree's shadow: its trunk and every other branch, a little larger. A shadow
## shows no more than that, and shadows are drawn several times over.
static func shade_mesh(kind: String, variant: int) -> ArrayMesh:
	var key := "%s_%d" % [kind, variant]
	if _shades.has(key):
		return _shades[key]
	var near := near_mesh(kind, variant)
	if kind == "palm" or kind == "snag":
		_shades[key] = near
		return near
	var arrays := near.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var barks: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var from: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var indices := PackedInt32Array()
	var card := 0
	var i := 0
	while i < from.size():
		if barks[from[i]].x > -0.5:
			if from[i] < 72 and from[i + 1] < 72 and from[i + 2] < 72: # the trunk is made first; limbs follow
				indices.append_array(from.slice(i, i + 3))
			i += 3
			continue
		card += 1
		if card % 2 == 1:
			var a := from[i]
			var middle := (verts[a] + verts[a + 1] + verts[a + 2] + verts[a + 3]) * 0.25
			for k in 4:
				verts[a + k] = middle + (verts[a + k] - middle) * 1.32
			indices.append_array(from.slice(i, i + 6))
		i += 6
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material(kind))
	mesh.custom_aabb = near.custom_aabb
	_shades[key] = mesh
	return mesh


## Works out every tree and bush on all processor cores and readies them for drawing.
## Done while a drive loads, so that the first tree of a kind never holds up a frame.
static func prepare() -> void:
	if _meshes.has("fir_0"):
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
	for k in TreeBuilder.TREES * TreeBuilder.VARIANTS:
		shade_mesh(todo[k][0], todo[k][1])
	impostor("")
	_parts.clear()


static func has_impostor(kind: String) -> bool:
	var i := TreeBuilder.KINDS.find(kind)
	return i >= 0 and i < TreeBuilder.TREES and ResourceLoader.exists(FAR_ALBEDO)


## The far-away version, or null when its pictures have not been made. For one kind of tree, whose
## rows give the shape as (shape + 0.5) / 4 in their third value, or, with an empty name, for rows
## of all kinds mixed, which give (kind * 4 + shape + 0.5) / 64.
static func impostor(kind: String) -> ArrayMesh:
	if _impostors.has(kind):
		return _impostors[kind]
	var mesh: ArrayMesh = null
	if ResourceLoader.exists(FAR_ALBEDO) and (kind == "" or has_impostor(kind)):
		mesh = TreeBuilder.far_card(Vector2(12.0, 18.0) if kind == "" else TreeBuilder.far_size(kind))
		var m := ShaderMaterial.new()
		m.shader = load("res://game/shaders/impostor.gdshader")
		m.set_shader_parameter("albedo_tex", load(FAR_ALBEDO))
		m.set_shader_parameter("normal_tex", load(FAR_NORMAL))
		m.set_shader_parameter("first", 0 if kind == "" else TreeBuilder.KINDS.find(kind) * TreeBuilder.VARIANTS)
		m.set_shader_parameter("shapes", 64.0 if kind == "" else float(TreeBuilder.VARIANTS))
		var sizes := PackedVector2Array()
		var green := PackedFloat32Array()
		for k in TreeBuilder.TREES:
			sizes.append(TreeBuilder.far_size(TreeBuilder.KINDS[k]))
			green.append(1.0 if EVERGREEN.has(TreeBuilder.KINDS[k]) else 0.0)
		m.set_shader_parameter("sizes", sizes)
		m.set_shader_parameter("evergreen", green)
		mesh.surface_set_material(0, m)
	_impostors[kind] = mesh
	return mesh
