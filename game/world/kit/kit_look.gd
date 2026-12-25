class_name KitLook
## The materials of the building kit, shared by every building there is.

const SHEETS := "res://assets/buildings/"

static var solid: ShaderMaterial
static var cut: ShaderMaterial
static var glass: ShaderMaterial
static var shadow: ShaderMaterial
static var solid_fade: ShaderMaterial # the same for pieces that are coming or going
static var cut_fade: ShaderMaterial
static var glass_fade: ShaderMaterial


## Loads the pictures and makes the materials. Takes a moment the first time.
static func ready_up() -> void:
	if solid != null:
		return
	shadow = _material("kit_shadow", false)
	var table := PackedVector4Array()
	for line: String in FileAccess.get_file_as_string(SHEETS + "kit_layers.txt").split("\n", false):
		var p := line.split(" ", false)
		table.append(Vector4(float(p[1]), float(p[2]), float(p[6]), float(p[4])))
	var kit := BuildingKit.new()
	var kinds := kit.window_table()
	kinds.resize(128)
	for fades: bool in [false, true]:
		var m := _material("kit", fades)
		m.set_shader_parameter("albedo_tex", load(SHEETS + "kit_albedo.jpg"))
		m.set_shader_parameter("normal_tex", load(SHEETS + "kit_normal.jpg"))
		m.set_shader_parameter("rooms_tex", load(SHEETS + "kit_rooms.jpg"))
		m.set_shader_parameter("shops_tex", load(SHEETS + "kit_shops.jpg"))
		m.set_shader_parameter("signs_tex", load(SHEETS + "kit_signs.jpg"))
		m.set_shader_parameter("adverts_tex", load(SHEETS + "kit_adverts.jpg"))
		m.set_shader_parameter("layers", table)
		m.set_shader_parameter("kinds", kinds)
		var c := _material("kit_cut", fades)
		c.set_shader_parameter("leaves_tex", load("res://assets/foliage/bush_card.webp"))
		var g := _material("kit_glass", fades)
		if fades:
			solid_fade = m
			cut_fade = c
			glass_fade = g
		else:
			solid = m
			cut = c
			glass = g


static func _material(name: String, fades: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var shader: Shader = load("res://game/shaders/%s.gdshader" % name)
	if fades:
		var other := Shader.new()
		other.code = shader.code.replace("//FADE", "#define FADE")
		shader = other
	m.shader = shader
	return m


## The material of one part ("solid", "loose", "cut" or "glass"), or the one for a piece that is coming or going.
static func of(part: String, fades: bool) -> ShaderMaterial:
	match part:
		"cut":
			return cut_fade if fades else cut
		"glass":
			return glass_fade if fades else glass
	return solid_fade if fades else solid


## The lamps that have a real light just now: place, and how strongly each shines.
static func set_lamps(list: PackedVector4Array) -> void:
	glass.set_shader_parameter("lamps", list)
	glass_fade.set_shader_parameter("lamps", list)


## night: 0 by day to 1 when it is dark. hour: which rooms are lit depends on it.
static func set_time(night: float, hour: float) -> void:
	for m: ShaderMaterial in [solid, solid_fade]:
		m.set_shader_parameter("night", night)
		m.set_shader_parameter("clock", hour)
	glass.set_shader_parameter("night", night)
	glass_fade.set_shader_parameter("night", night)
