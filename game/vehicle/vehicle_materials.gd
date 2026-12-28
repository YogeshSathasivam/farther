class_name VehicleMaterials
extends RefCounted
## Every surface of a vehicle, by the name it has in the model files.

const PAINT := preload("res://game/shaders/car_paint.gdshader")
const TYRE := preload("res://game/shaders/tyre.gdshader")
const GRILLE := preload("res://game/shaders/grille.gdshader")
const SHINY := preload("res://game/shaders/car_shiny.gdshader")
const GLASS := preload("res://game/shaders/car_glass.gdshader")

## Lamps and what they glow with. Each vehicle gets its own copies.
const LAMPS := {
	"headlight": [Color(0.75, 0.78, 0.82), Color(1.0, 0.97, 0.9)], "drl": [Color(0.75, 0.77, 0.8), Color(0.92, 0.96, 1.0)],
	"taillight": [Color(0.32, 0.01, 0.012), Color(1.0, 0.035, 0.02)], "brake": [Color(0.32, 0.012, 0.012), Color(1.0, 0.03, 0.015)],
	"reverse": [Color(0.7, 0.7, 0.7), Color(1.0, 0.98, 0.94)], "ind_l": [Color(0.55, 0.26, 0.05), Color(1.0, 0.42, 0.03)], "ind_r": [Color(0.55, 0.26, 0.05), Color(1.0, 0.42, 0.03)],
}

static var _shared := {}
static var _textures := {}


## Paint in one of the finishes offered in the garage.
static func paint(colour: Color, finish: int = 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PAINT
	set_paint(m, colour, finish)
	return m


static func set_paint(m: ShaderMaterial, colour: Color, finish: int = 0) -> void:
	# metal, flake, rough, coat, coat roughness, pearl
	var f: Array = [
		[0.62, 0.75, 0.36, 1.0, 0.015, 0.0], # metallic
		[0.0, 0.0, 0.45, 1.0, 0.012, 0.0], # gloss
		[0.45, 0.6, 0.34, 1.0, 0.015, 0.85], # pearl
		[0.45, 0.25, 0.42, 0.35, 0.32, 0.0], # satin
		[0.12, 0.0, 0.62, 0.0, 0.5, 0.0], # matte
		[1.0, 0.0, 0.07, 0.6, 0.02, 0.0], # chrome
	][clampi(finish, 0, 5)]
	m.set_shader_parameter("colour", colour if finish != 5 else colour.lerp(Color.WHITE, 0.45))
	var edge := Color.from_hsv(fposmod(colour.h + 0.035, 1.0), clampf(colour.s * 1.1 + 0.1, 0.0, 1.0), clampf(colour.v * 1.3 + 0.1, 0.0, 1.0))
	m.set_shader_parameter("edge_colour", edge)
	m.set_shader_parameter("metal", f[0])
	m.set_shader_parameter("flake", f[1])
	m.set_shader_parameter("rough", f[2])
	m.set_shader_parameter("coat", f[3])
	m.set_shader_parameter("coat_rough", f[4])
	m.set_shader_parameter("pearl", f[5])
	m.set_shader_parameter("weave", 0.0)


static func carbon() -> ShaderMaterial:
	var m := paint(Color(0.02, 0.02, 0.02), 1)
	m.set_shader_parameter("weave", 1.0)
	return m


static func plain(albedo: Color, rough: float, metal: float = 0.0, coat: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = true
	if coat > 0.0:
		m.clearcoat_enabled = true
		m.clearcoat = coat
		m.clearcoat_roughness = 0.03
	return m


## Chrome, bright metal or gloss plastic that mirrors the road.
static func shiny(colour: Color, rough: float, metal: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHINY
	m.set_shader_parameter("colour", colour)
	m.set_shader_parameter("rough", rough)
	m.set_shader_parameter("metal", metal)
	return m


## Something soft in the cabin: a grain laid on from three sides, so no part needs its own drawing.
static func soft(albedo: Color, rough: float, grain: String, size: float, depth: float) -> StandardMaterial3D:
	var m := plain(albedo, rough)
	m.metallic_specular = 0.35
	m.normal_enabled = true
	m.normal_scale = depth
	m.normal_texture = grain_texture(grain)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / size
	return m


## A pale lining under a roof: only this share of the sky's light reaches it, so it goes dark at night with the world.
static func indoors(m: StandardMaterial3D, share: float) -> StandardMaterial3D:
	var key := "share%.2f" % share
	if not _textures.has(key):
		var img := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
		img.fill(Color(share, share, share))
		_textures[key] = ImageTexture.create_from_image(img)
	m.ao_enabled = true
	m.ao_texture = _textures[key]
	m.metallic_specular = 0.06 # the only thing it could mirror is a sky that is not there
	return m


## The same for things that bend: the grain is laid on flat, so it moves with the surface.
static func worn(albedo: Color, rough: float, grain: String, size: float, depth: float) -> StandardMaterial3D:
	var m := soft(albedo, rough, grain, size, depth)
	m.uv1_triplanar = false
	return m


static func grain_texture(kind: String) -> Texture2D:
	if _textures.has(kind):
		return _textures[kind]
	var n := FastNoiseLite.new()
	n.seed = 7
	var size := 256
	match kind:
		"leather":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			n.frequency = 0.085
			n.fractal_type = FastNoiseLite.FRACTAL_FBM
			n.fractal_octaves = 2
		"suede":
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX
			n.frequency = 0.22
			n.fractal_octaves = 2
		_:
			n.noise_type = FastNoiseLite.TYPE_VALUE
			n.frequency = 0.35
			n.fractal_octaves = 1
	var img := n.get_seamless_image(size, size)
	img.convert(Image.FORMAT_RGBA8)
	img.bump_map_to_normal_map(5.0)
	img.generate_mipmaps(true)
	_textures[kind] = ImageTexture.create_from_image(img)
	return _textures[kind]


static func lamp(n: String) -> StandardMaterial3D:
	var c: Array = LAMPS[n]
	var m := StandardMaterial3D.new()
	m.albedo_color = c[0]
	m.roughness = 0.12
	m.emission_enabled = true
	m.emission = c[1]
	m.emission_energy_multiplier = 0.0
	return m


## Something that glows by itself, by as much as it is told.
static func lamp_like(cold: Color, warm: Color, energy: float) -> StandardMaterial3D:
	var m := plain(cold, 0.35)
	m.emission_enabled = true
	m.emission = warm
	m.emission_energy_multiplier = energy
	return m


## Tape that throws light back to where it came from.
static func tape(colour: Color) -> StandardMaterial3D:
	var m := plain(colour, 0.22, 0.35, 1.0)
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = 0.05
	return m


static func glass(tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GLASS
	m.set_shader_parameter("tint", tint)
	return m


static func get_shared(n: String) -> Material:
	if not _shared.has(n):
		_shared[n] = lamp(n) if LAMPS.has(n) else make(n)
	return _shared[n]


static func make(n: String) -> Material:
	var black := Color(0.045, 0.045, 0.048)
	match n:
		"paint": return paint(Color(0.06, 0.18, 0.42))
		"carbon": return carbon()
		"glass": return glass(Color(0.02, 0.03, 0.03, 0.28))
		"lens": return glass(Color(0.9, 0.93, 0.95, 0.05))
		"lens_red": return glass(Color(0.34, 0.004, 0.006, 0.62))
		"lens_smoke": return glass(Color(0.02, 0.02, 0.02, 0.5))
		"frit", "gloss_black": return shiny(Color(0.006, 0.006, 0.007), 0.05, 0.0)
		"seal", "wiper": return plain(Color(0.012, 0.012, 0.012), 0.65)
		"gap", "well": return plain(Color(0.008, 0.008, 0.008), 0.95)
		"under": return plain(Color(0.02, 0.02, 0.02), 0.9)
		"trim": return soft(Color(0.024, 0.024, 0.025), 0.58, "leather", 0.05, 0.25)
		"grille":
			var g := ShaderMaterial.new()
			g.shader = GRILLE
			return g
		"tyre":
			var t := ShaderMaterial.new()
			t.shader = TYRE
			return t
		"lamp_dark": return plain(Color(0.025, 0.025, 0.028), 0.3, 0.3)
		"chrome": return shiny(Color(0.85, 0.86, 0.88), 0.07, 1.0)
		"chrome_dark": return shiny(Color(0.42, 0.43, 0.45), 0.14, 1.0)
		"exhaust": return shiny(Color(0.62, 0.61, 0.6), 0.2, 1.0)
		"plate": return plain(Color(0.84, 0.84, 0.8), 0.4)
		"rim": return shiny(Color(0.62, 0.63, 0.65), 0.22, 1.0)
		"rim_inner": return plain(Color(0.10, 0.10, 0.105), 0.45, 0.8)
		"bolt": return plain(Color(0.35, 0.35, 0.36), 0.3, 1.0)
		"cap": return shiny(Color(0.03, 0.03, 0.032), 0.12, 0.3)
		"disc": return plain(Color(0.42, 0.42, 0.43), 0.34, 1.0)
		"caliper": return plain(Color(0.6, 0.02, 0.015), 0.35, 0.0, 1.0)
		"mirror": return plain(Color(0.85, 0.88, 0.92), 0.0, 1.0)
		# cabin
		"in_soft": return soft(black, 0.62, "leather", 0.045, 0.45)
		"leather_a": return soft(black, 0.48, "leather", 0.06, 0.55)
		"leather_b": return soft(black, 0.48, "leather", 0.06, 0.55)
		"seat_side": return soft(black, 0.46, "leather", 0.06, 0.55)
		"seat_insert": return soft(black, 0.85, "suede", 0.02, 0.5)
		"wheel_leather": return soft(black, 0.42, "leather", 0.05, 0.5)
		"wheel_grip": return soft(Color(0.03, 0.03, 0.032), 0.9, "suede", 0.02, 0.5)
		"seat_back": return plain(Color(0.014, 0.014, 0.015), 0.25, 0.0, 0.6)
		"liner": return indoors(soft(Color(0.19, 0.19, 0.19), 0.95, "suede", 0.03, 0.5), 0.80)
		"carpet": return soft(Color(0.02, 0.02, 0.021), 1.0, "cloth", 0.03, 1.2)
		"in_black": return plain(Color(0.012, 0.012, 0.013), 0.5)
		"speaker": return soft(Color(0.02, 0.02, 0.02), 0.6, "cloth", 0.012, 1.4)
		"accent": return plain(Color(0.46, 0.47, 0.49), 0.32, 1.0)
		"metal": return plain(Color(0.6, 0.6, 0.62), 0.26, 1.0)
		"metal_dark": return plain(Color(0.09, 0.09, 0.095), 0.34, 1.0)
		"pedal": return plain(Color(0.45, 0.45, 0.46), 0.35, 1.0)
		"belt": return soft(Color(0.014, 0.014, 0.015), 0.9, "cloth", 0.01, 0.8)
		"keys": return plain(Color(0.05, 0.05, 0.052), 0.45)
		"cluster", "screen": return plain(Color(0.004, 0.004, 0.005), 0.08)
		"wood": return plain(Color(0.10, 0.045, 0.02), 0.35, 0.0, 1.0)
		"red": return plain(Color(0.6, 0.02, 0.015), 0.4, 0.0, 1.0)
		"marker": return plain(Color(0.75, 0.3, 0.03), 0.2, 0.0, 1.0)
		"ind_glow": return plain(Color(0.3, 0.01, 0.01), 0.4)
		"hand_glove": return worn(Color(0.095, 0.042, 0.018), 0.46, "leather", 0.022, 0.5)
		"hand_palm": return worn(Color(0.066, 0.029, 0.013), 0.58, "leather", 0.018, 0.6)
		"hand_seam": return plain(Color(0.018, 0.008, 0.004), 0.9)
		"wheel_stitch": return plain(Color(0.16, 0.155, 0.15), 0.8)
		"hand_stitch": return plain(Color(0.40, 0.29, 0.17), 0.8)
		"hand_thread": return plain(Color(0.10, 0.11, 0.13), 0.9)
		"hand_skin": return worn(Color(0.44, 0.275, 0.195), 0.55, "suede", 0.012, 0.25)
		"hand_sleeve": return worn(Color(0.040, 0.050, 0.068), 0.96, "cloth", 0.011, 1.3)
		"driver_coat": return soft(Color(0.040, 0.050, 0.068), 0.96, "cloth", 0.011, 1.0)
		"driver_shirt": return soft(Color(0.42, 0.41, 0.39), 0.95, "cloth", 0.009, 0.6)
		"driver_jeans": return soft(Color(0.030, 0.042, 0.075), 0.95, "cloth", 0.008, 1.0)
		"driver_shoe": return soft(Color(0.05, 0.028, 0.016), 0.5, "leather", 0.03, 0.5)
		"driver_skin": return soft(Color(0.44, 0.275, 0.195), 0.55, "suede", 0.012, 0.2)
		"driver_lips": return plain(Color(0.37, 0.19, 0.145), 0.5)
		"driver_hair": return soft(Color(0.028, 0.017, 0.011), 0.62, "cloth", 0.007, 1.8)
		"driver_glasses": return plain(Color(0.006, 0.006, 0.007), 0.05, 0.0, 1.0)
		"display": return LedBoard.route(Vector2i(128, 16), "", "")
		"meter": return LedBoard.meter(Vector2i(48, 11), "", "")
		"taxi_sign": return lamp_like(Color(0.86, 0.85, 0.80), Color(1.0, 0.93, 0.74), 0.0)
		"canvas": return soft(Color(0.40, 0.42, 0.41), 0.9, "cloth", 0.02, 0.7)
		"tape_red": return tape(Color(0.55, 0.01, 0.01))
		"tape_white": return tape(Color(0.75, 0.75, 0.73))
		"tape_yellow": return tape(Color(0.72, 0.50, 0.02))
		"galvanised": return plain(Color(0.50, 0.51, 0.52), 0.42, 0.85)
		"steel": return shiny(Color(0.70, 0.71, 0.72), 0.16, 1.0)
		"grease": return plain(Color(0.055, 0.050, 0.045), 0.32, 0.6)
		"hose_red": return plain(Color(0.50, 0.03, 0.02), 0.45)
		"hose_yellow": return plain(Color(0.62, 0.42, 0.03), 0.45)
		"hose_black": return plain(Color(0.015, 0.015, 0.016), 0.5)
		"worktop": return indoors(plain(Color(0.34, 0.24, 0.15), 0.4, 0.0, 0.5), 0.45)
		"cupboard": return indoors(plain(Color(0.60, 0.58, 0.53), 0.5), 0.45)
		"bedding": return indoors(soft(Color(0.33, 0.38, 0.39), 0.95, "suede", 0.03, 0.8), 0.45)
		"pillow": return indoors(soft(Color(0.62, 0.60, 0.55), 0.95, "suede", 0.03, 0.6), 0.45)
		"curtain": return soft(Color(0.09, 0.085, 0.08), 0.95, "cloth", 0.03, 0.9)
		"bus_floor": return indoors(soft(Color(0.095, 0.10, 0.11), 0.75, "cloth", 0.05, 0.5), 0.50)
		"bus_panel": return indoors(plain(Color(0.46, 0.47, 0.47), 0.55), 0.40)
		"bus_ceiling": return indoors(plain(Color(0.76, 0.76, 0.75), 0.6), 0.40)
		"cab_lining": return indoors(soft(Color(0.46, 0.44, 0.41), 0.95, "suede", 0.03, 0.5), 0.40)
		"seat_shell": return plain(Color(0.10, 0.11, 0.12), 0.45)
		"moquette": return indoors(soft(Color(0.045, 0.10, 0.19), 0.95, "cloth", 0.02, 0.9), 0.60)
		"pole": return plain(Color(0.86, 0.56, 0.04), 0.3, 0.0, 0.8)
		"bell": return lamp_like(Color(0.62, 0.03, 0.02), Color(1.0, 0.1, 0.05), 0.25)
		"tube_light": return lamp_like(Color(0.8, 0.8, 0.78), Color(0.95, 0.97, 1.0), 0.0)
		"timber": return soft(Color(0.50, 0.34, 0.19), 0.85, "suede", 0.03, 0.5)
		"pipe": return plain(Color(0.10, 0.25, 0.34), 0.5, 0.0, 0.2)
		"straw": return soft(Color(0.52, 0.40, 0.17), 1.0, "cloth", 0.05, 2.0)
		"machine": return shiny(Color(0.72, 0.43, 0.02), 0.32, 0.0)
		"tank": return shiny(Color(0.74, 0.75, 0.77), 0.11, 1.0)
		"box": return plain(Color(0.72, 0.72, 0.70), 0.42, 0.0, 0.3)
		"bed": return soft(Color(0.018, 0.018, 0.019), 0.85, "leather", 0.03, 0.8)
		"frame": return plain(Color(0.02, 0.02, 0.022), 0.6, 0.3)
	return plain(Color(0.4, 0.4, 0.4), 0.5)
