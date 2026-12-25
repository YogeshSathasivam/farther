class_name Surfaces
extends RefCounted
## Builds the ground and road materials, using the scanned textures when they
## are present and plain colours when they are not.

## What the ground is, as WorldGen.surface_at says in its first number. The same order as SURF_ in world_gen.h.
enum { ASPHALT, GRAVEL, GRASS, DIRT, SAND, SNOW, ROCK, WATER }

const TERRAIN := "res://assets/terrain/terrain_%s.jpg"
const ROAD := "res://assets/road/%s_%s.jpg"


static func _linear(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


static var _means := {} # picture -> its average colour, which takes long to work out


static func _mean_of(tex: Texture2D) -> Vector3:
	if not _means.has(tex.resource_path):
		_means[tex.resource_path] = _work_mean(tex)
	return _means[tex.resource_path]


static func _work_mean(tex: Texture2D) -> Vector3:
	var img := tex.get_image()
	if img == null:
		return Vector3(0.3, 0.3, 0.3)
	if img.is_compressed():
		img.decompress()
	img.resize(1, 1, Image.INTERPOLATE_LANCZOS)
	return _linear(img.get_pixel(0, 0))


static func terrain_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/terrain.gdshader")
	if not ResourceLoader.exists(TERRAIN % "albedo"):
		return m
	m.set_shader_parameter("tex_albedo", load(TERRAIN % "albedo"))
	m.set_shader_parameter("tex_normal", load(TERRAIN % "normal"))
	var means: Array[Vector3] = []
	var f := FileAccess.open("res://assets/terrain/layers.txt", FileAccess.READ)
	while f != null and not f.eof_reached():
		var parts := f.get_line().split(" ", false)
		if parts.size() == 4:
			means.append(_linear(Color8(int(parts[1]), int(parts[2]), int(parts[3]))))
	while means.size() < 8:
		means.append(Vector3(0.3, 0.3, 0.3))
	m.set_shader_parameter("layer_mean", means)
	m.set_shader_parameter("use_textures", true)
	return m


static func road_material(junction: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/road.gdshader")
	m.set_shader_parameter("junction", junction)
	if not ResourceLoader.exists(ROAD % ["asphalt_a", "albedo"]):
		return m
	for set_name: String in ["asphalt_a", "asphalt_b", "gravel"]:
		var albedo: Texture2D = load(ROAD % [set_name, "albedo"])
		m.set_shader_parameter(set_name + "_albedo", albedo)
		m.set_shader_parameter(set_name + "_normal", load(ROAD % [set_name, "normal"]))
		m.set_shader_parameter(set_name + "_mean", _mean_of(albedo))
	m.set_shader_parameter("asphalt_a_arm", load(ROAD % ["asphalt_a", "arm"]))
	m.set_shader_parameter("use_textures", true)
	return m


static func pavement_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/pavement.gdshader")
	if not ResourceLoader.exists("res://assets/buildings/roofs_albedo.jpg"):
		return m
	m.set_shader_parameter("albedo_tex", load("res://assets/buildings/roofs_albedo.jpg"))
	m.set_shader_parameter("normal_tex", load("res://assets/buildings/roofs_normal.jpg"))
	m.set_shader_parameter("turf_tex", load(ROAD % ["gravel", "albedo"]))
	m.set_shader_parameter("use_textures", true)
	return m
