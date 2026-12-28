class_name Atmosphere
extends Node3D
## Sun, moon, sky, clouds, fog, rain and snow. Keeps the time of day and the
## weather, and tells the rest of the game how wet, snowy, windy and dark it is.

signal weather_changed(name: String)

const LATITUDE := 46.0
const MONTH := 29.53 # days from one new moon to the next
const WEATHERS := ["clear", "fair", "cloudy", "overcast", "rain", "storm", "fog", "snow"]
const WEATHER_NAMES := {"clear": "Clear", "fair": "Fair", "cloudy": "Cloudy", "overcast": "Overcast", "rain": "Rain", "storm": "Storm", "fog": "Fog", "snow": "Snow"}
# cover, dark, high cloud, fog (0..1), rain, snow, wind (m/s), turbidity
const STATES := {
	"clear": [0.08, 0.0, 0.25, 0.0, 0.0, 0.0, 2.0, 2.2],
	"fair": [0.36, 0.0, 0.4, 0.02, 0.0, 0.0, 4.0, 3.0],
	"cloudy": [0.6, 0.15, 0.5, 0.05, 0.0, 0.0, 6.0, 4.0],
	"overcast": [0.95, 0.35, 0.3, 0.12, 0.0, 0.0, 6.0, 6.0],
	"rain": [1.0, 0.6, 0.2, 0.3, 0.55, 0.0, 8.0, 8.0],
	"storm": [1.0, 0.95, 0.1, 0.42, 1.0, 0.0, 15.0, 10.0],
	"fog": [0.8, 0.2, 0.2, 1.0, 0.0, 0.0, 1.0, 9.0],
	"snow": [1.0, 0.3, 0.2, 0.36, 0.0, 0.8, 5.0, 7.0],
}
const SEASONS := {
	"spring": {"declination": 8.0, "tint": Vector3(0.95, 1.08, 0.9), "temp": 12.0},
	"summer": {"declination": 21.0, "tint": Vector3(1.0, 1.0, 1.0), "temp": 22.0},
	"autumn": {"declination": -6.0, "tint": Vector3(1.3, 0.95, 0.62), "temp": 10.0},
	"winter": {"declination": -21.0, "tint": Vector3(0.92, 0.88, 0.78), "temp": -2.0},
}

var world: Node3D
var time_hours := 9.5
var time_speed := 12.0 # game minutes per real minute
var weather := "fair"
var dynamic_weather := true
var season := "summer"
var state: Array = STATES["fair"].duplicate()
var sun_dir := Vector3.UP
var moon_dir := Vector3.DOWN
var moon_age := 11.0 # days since the new moon
var moon_lit := 1.0 # share of its face in sunlight
var aurora := 0.0 # northern lights, 0..1
var rainbow := 0.0
var mist := 0.0 # morning fog lying in the valleys, 0..1
var daylight := 1.0 # 0 night .. 1 day
var wind := Vector3.ZERO
var temperature := 20.0
var rain := 0.0
var snow := 0.0
var fog := 0.0
var flash := 0.0

var env: Environment
var sky_material: ShaderMaterial
var dome: CloudDome
var night_fill := 0.4 # light from everywhere on a night without a moon, so that a road between two lamps is not black
var enclosed := 0.0 # 1 when the camera is well inside a tunnel
var light: DirectionalLight3D
var attributes: CameraAttributesPractical
var _ssr_level := 2
var _road_wet := false
var rain_particles: GPUParticles3D
var snow_particles: GPUParticles3D
var player: Vehicle
var _cloud_offset := Vector2.ZERO
var _next_change := 240.0
var _rng := RandomNumberGenerator.new()
var _flash_wait := 6.0
var _drops := 0.0 # rain still hanging in the air after a shower
var _night := 0 # counts the nights, so that each has its own luck
var _look_wait := 0.0
var _cold := 0.0 # how northern or high the land here is
var _damp := 0.0
var _country_known := false
var _valley := 0.0 # height of the lowest ground around
var _thunder: Callable
var _sun_before := Vector3.ZERO
var _sky_mode := Sky.PROCESS_MODE_REALTIME # as the graphics options have it
var _eye_speed := 0.0 # how fast the eye gets used to light, kept while it hurries


func _ready() -> void:
	_rng.randomize()
	# A world can be asked for an hour, weather and season of its own, as the one behind the title is.
	var own: Dictionary = world.options if world != null and "options" in world else {}
	time_hours = float(own.get("time", Args.number("time", float(Settings.v("world/time")))))
	time_speed = float(own.get("time_speed", Settings.v("world/time_speed")))
	season = String(own.get("season", Settings.v("world/season")))
	if Args.has("season") and not own.has("season"):
		season = Args.text("season")
	if not SEASONS.has(season):
		season = "summer"
	var want := String(own.get("weather", Args.text("weather", String(Settings.v("world/weather")))))
	dynamic_weather = want == "dynamic"
	weather = want if STATES.has(want) else "fair"
	if want == "cloudy":
		weather = "cloudy"
	state = STATES[weather].duplicate()
	if (Args.has("time") or Args.has("shots")) and not own.has("time"):
		time_speed = Args.number("time-speed", 0.0)
		if dynamic_weather:
			dynamic_weather = false
	# The moon starts as it stands in the real sky today; pictures always get the same one.
	if not Args.has("shots") and not Args.has("time"):
		moon_age = fposmod((Time.get_unix_time_from_system() - 947182440.0) / 86400.0, MONTH)
	moon_age = Args.number("moon", moon_age)
	_night = int(_rng.randi() % 1000)
	_build_sky()
	_build_light()
	_build_particles()
	Controls.action.connect(_on_action)
	Settings.changed.connect(_on_setting)
	apply_quality()
	# Start already wet or white if that is the weather.
	if world != null:
		world.set("wetness", 1.0 if float(state[4]) > 0.3 else 0.0)
		world.set("snow_cover", 1.0 if float(state[5]) > 0.3 or (season == "winter" and Args.text("weather", "") != "clear") else 0.0)
	_update(0.0)
	if Args.has("verbose"):
		print("atmosphere: time %s, %s, sun %s, light energy %.2f colour %s visible %s, daylight %.2f" % [clock(), weather, sun_dir, light.light_energy, light.light_color, light.visible, daylight])


static var _pattern: ImageTexture


## The noise that clouds are made from. It takes a fifth of a second, so Stock makes it ahead of time.
static func cloud_pattern() -> ImageTexture:
	if _pattern != null:
		return _pattern
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.52
	noise.seed = 7
	var img := noise.get_seamless_image(512, 512, false, false, 0.2)
	img.generate_mipmaps()
	_pattern = ImageTexture.create_from_image(img)
	return _pattern


func _build_sky() -> void:
	var world_env := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = load("res://game/shaders/sky.gdshader")
	sky_material.set_shader_parameter("noise_tex", cloud_pattern())
	dome = CloudDome.new()
	dome.name = "CloudDome"
	add_child(dome)
	dome.setup(sky_material, {"noise_tex": sky_material.get_shader_parameter("noise_tex"), "cloud_tex": load("res://assets/terrain/cloud_noise.png")})
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_agx_white = 8.0
	env.tonemap_agx_contrast = 1.42
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_aerial_perspective = 0.35 # distant land takes on the colour of the sky behind it
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.12
	world_env.environment = env
	attributes = CameraAttributesPractical.new()
	attributes.auto_exposure_enabled = true
	attributes.auto_exposure_min_sensitivity = 60.0
	attributes.auto_exposure_max_sensitivity = 1600.0
	attributes.auto_exposure_speed = 1.2
	attributes.auto_exposure_scale = 0.3
	world_env.camera_attributes = attributes
	add_child(world_env)


func _build_light() -> void:
	light = DirectionalLight3D.new()
	light.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # turned every frame
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_blend_splits = true
	light.directional_shadow_max_distance = 320.0
	light.directional_shadow_split_1 = 0.06
	light.directional_shadow_split_2 = 0.18
	light.directional_shadow_split_3 = 0.45
	light.light_angular_distance = 0.6
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.6
	light.shadow_blur = 1.2
	add_child(light)


func _particles(amount: int, life: float, quad: Vector2, color: Color) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-40, -30, -40), Vector3(80, 60, 80))
	p.emitting = false
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mesh := QuadMesh.new()
	mesh.size = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = true
	mat.disable_receive_shadows = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = false
	# Drops right in front of the lens would be drawn as thick bars.
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 1.2
	mat.distance_fade_max_distance = 6.0
	mesh.material = mat
	p.draw_pass_1 = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _build_particles() -> void:
	rain_particles = _particles(9000, 1.1, Vector2(0.012, 0.55), Color(0.75, 0.8, 0.88, 0.28))
	rain_particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var rm := ParticleProcessMaterial.new()
	rm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rm.emission_box_extents = Vector3(22.0, 1.0, 22.0)
	rm.direction = Vector3(0.0, -1.0, 0.0)
	rm.spread = 3.0
	rm.initial_velocity_min = 15.0
	rm.initial_velocity_max = 19.0
	rm.gravity = Vector3(0.0, -4.0, 0.0)
	rain_particles.process_material = rm
	snow_particles = _particles(7000, 6.0, Vector2(0.035, 0.035), Color(0.95, 0.96, 1.0, 0.8))
	snow_particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sm.emission_box_extents = Vector3(24.0, 7.0, 24.0)
	sm.direction = Vector3(0.0, -1.0, 0.0)
	sm.spread = 25.0
	sm.initial_velocity_min = 1.2
	sm.initial_velocity_max = 2.4
	sm.gravity = Vector3(0.0, -0.4, 0.0)
	sm.turbulence_enabled = true
	sm.turbulence_noise_strength = 0.6
	sm.turbulence_noise_scale = 3.0
	snow_particles.process_material = sm


func set_player(v: Vehicle, _d: PlayerDriver) -> void:
	player = v


## Graphics options that belong to the sky and light.
func apply_quality() -> void:
	var preset := String(Settings.v("graphics/preset"))
	var level: int = maxi(["low", "medium", "high", "ultra", "cinematic"].find(preset), 0)
	var far := float(Settings.v("graphics/draw_distance"))
	light.directional_shadow_max_distance = [140.0, 200.0, 250.0, 300.0, 520.0][level] * clampf(far, 0.6, 1.5)
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if level == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	RenderingServer.directional_shadow_atlas_set_size([2048, 2048, 4096, 4096, 8192][level], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][level])
	env.ssao_enabled = level >= 1
	RenderingServer.environment_set_ssao_quality([0, 1, 2, 2, 3][level], level <= 3, 0.5, 2, 60.0, 300.0)
	env.ssao_radius = 1.8
	env.ssao_intensity = 2.0
	env.ssao_light_affect = 0.15
	env.ssao_power = 1.4
	env.ssil_enabled = level >= 3
	# Reflections on the road only show when it is wet, so High and Ultra save them for rain.
	_ssr_level = level
	env.ssr_enabled = level >= 4 or (level >= 2 and _road_wet)
	env.ssr_max_steps = [32, 32, 48, 80, 128][level]
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.4
	env.glow_enabled = level >= 1
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.3
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if level < 2 else Environment.GLOW_BLEND_MODE_ADDITIVE
	if level >= 2:
		env.glow_intensity = 0.22
	env.sdfgi_enabled = false
	env.volumetric_fog_enabled = level >= 3
	env.volumetric_fog_length = 220.0
	env.volumetric_fog_detail_spread = 2.4
	env.volumetric_fog_gi_inject = 0.0
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_sky_affect = 0.0
	dome.set_quality([1024, 1536, 2048, 2048, 2048][level], [56, 72, 96, 112, 144][level])
	var sky: Sky = env.sky
	sky.process_mode = Sky.PROCESS_MODE_REALTIME if level >= 3 else Sky.PROCESS_MODE_INCREMENTAL
	rain_particles.amount = [3500, 6000, 9000, 14000, 20000][level]
	snow_particles.amount = [2500, 4500, 7000, 10000, 14000][level]
	attributes.dof_blur_far_enabled = false
	# Switches for finding out what costs what.
	if Args.has("no-ssr"):
		env.ssr_enabled = false
	if Args.has("no-ssao"):
		env.ssao_enabled = false
	if Args.has("no-glow"):
		env.glow_enabled = false
	if Args.has("no-shadow"):
		light.shadow_enabled = false
	if Args.has("soft"):
		RenderingServer.directional_soft_shadow_filter_set_quality(int(Args.number("soft", 2)))
	if Args.has("splits2"):
		light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if Args.has("atlas"):
		RenderingServer.directional_shadow_atlas_set_size(int(Args.number("atlas", 4096)), true)
	if Args.has("shadow-dist"):
		light.directional_shadow_max_distance = Args.number("shadow-dist", 320.0)
	if Args.has("sky-inc"):
		sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_sky_mode = sky.process_mode


func _on_setting(key: String) -> void:
	if key.begins_with("graphics/"):
		apply_quality()
	elif key == "world/time_speed":
		time_speed = float(Settings.v(key))
	elif key == "world/time":
		time_hours = float(Settings.v(key))
	elif key == "world/season":
		season = String(Settings.v(key))
	elif key == "world/weather":
		var want := String(Settings.v(key))
		dynamic_weather = want == "dynamic"
		if STATES.has(want):
			set_weather(want)


func _on_action(action_name: String) -> void:
	if action_name == "time_forward":
		time_hours = fposmod(time_hours + 1.5, 24.0)
	elif action_name == "weather_next":
		dynamic_weather = false
		set_weather(WEATHERS[(WEATHERS.find(weather) + 1) % WEATHERS.size()])


func set_weather(weather_name: String) -> void:
	if not STATES.has(weather_name) or weather_name == weather:
		return
	weather = weather_name
	weather_changed.emit(weather_name)


func describe() -> String:
	return String(WEATHER_NAMES.get(weather, weather))


func clock() -> String:
	return "%02d:%02d" % [int(time_hours), int(fposmod(time_hours, 1.0) * 60.0)]


func is_dark() -> bool:
	return daylight < 0.35 or fog > 0.6 or rain > 0.6


static func sun_direction(hours: float, declination_deg: float) -> Vector3:
	var h := deg_to_rad((hours - 12.0) * 15.0)
	var lat := deg_to_rad(LATITUDE)
	var dec := deg_to_rad(declination_deg)
	var east := -cos(dec) * sin(h)
	var up := sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(h)
	var north := cos(lat) * sin(dec) - sin(lat) * cos(dec) * cos(h)
	return Vector3(east, up, north).normalized()


## Colour of direct sunlight after passing through the air, for a sun height.
static func sun_color(height: float, turbidity: float) -> Color:
	var zen := acos(clampf(height, 0.0, 1.0))
	var inv := 1.0 / (cos(zen) + 0.15 * pow(93.885 - rad_to_deg(zen), -1.253))
	var beta_m := 0.434 * (0.2 * turbidity * 1e-17) * 0.005
	var r := exp(-(5.8045e-6 * 2.0 * 8400.0 * inv + beta_m * 1.83999e14 * 1250.0 * inv))
	var g := exp(-(1.3563e-5 * 2.0 * 8400.0 * inv + beta_m * 2.7798e14 * 1250.0 * inv))
	var b := exp(-(3.0266e-5 * 2.0 * 8400.0 * inv + beta_m * 4.07905e14 * 1250.0 * inv))
	return Color(r, g, b)


func _choose_weather() -> void:
	var place := ""
	if world != null and player != null and world.has_method("describe"):
		place = world.describe(player.global_position)
	var odds := {"clear": 3.0, "fair": 4.0, "cloudy": 3.0, "overcast": 2.0, "rain": 2.0, "storm": 0.6, "fog": 0.8, "snow": 0.0}
	if place == "Desert":
		odds = {"clear": 6.0, "fair": 3.0, "cloudy": 1.0, "overcast": 0.3, "rain": 0.15, "storm": 0.1, "fog": 0.0, "snow": 0.0}
	elif place == "Mountains":
		odds["snow"] = 2.5
		odds["fog"] = 1.5
	elif place == "Coast":
		odds["fog"] = 1.4
		odds["rain"] = 2.6
	if season == "winter":
		odds["snow"] = float(odds["snow"]) + 3.0
		odds["rain"] = float(odds["rain"]) * 0.4
		odds["storm"] = 0.1
	if daylight < 0.3 or time_hours < 8.0:
		odds["fog"] = float(odds["fog"]) * 2.0
	# Weather moves in steps: no jumping from clear sky to a storm.
	var here := WEATHERS.find(weather)
	var total := 0.0
	for w: String in odds:
		var step_far := absi(WEATHERS.find(w) - here)
		if w == "fog" or w == "snow" or weather == "fog" or weather == "snow":
			step_far = 1
		odds[w] = float(odds[w]) / (1.0 + 1.5 * maxf(step_far - 1.0, 0.0))
		total += float(odds[w])
	var pick := _rng.randf() * total
	for w: String in odds:
		pick -= float(odds[w])
		if pick <= 0.0:
			set_weather(w)
			return


func _process(dt: float) -> void:
	_update(dt)


func _update(dt: float) -> void:
	var days := dt * time_speed / 86400.0
	moon_age = fposmod(moon_age + days, MONTH)
	if time_hours < 12.0 and time_hours + days * 24.0 >= 12.0:
		_night += 1
	time_hours = fposmod(time_hours + days * 24.0, 24.0)
	if dynamic_weather:
		_next_change -= dt
		if _next_change <= 0.0:
			_next_change = _rng.randf_range(150.0, 420.0)
			_choose_weather()

	# Ease towards the chosen weather.
	var target: Array = STATES[weather]
	var k := 1.0 - exp(-dt / 14.0) if dt > 0.0 else 1.0
	for i in state.size():
		state[i] = lerpf(float(state[i]), float(target[i]), k)
	var cover: float = state[0]
	var dark: float = state[1]
	fog = state[3]
	rain = state[4]
	snow = state[5]
	var season_info: Dictionary = SEASONS[season]
	temperature = float(season_info["temp"]) + 6.0 * sin((time_hours - 9.0) / 24.0 * TAU) - 4.0 * cover
	if snow > 0.2:
		temperature = minf(temperature, -1.0)

	sun_dir = sun_direction(time_hours, float(season_info["declination"]))
	if _sun_before != Vector3.ZERO and _sun_before.angle_to(sun_dir) > 0.05:
		_hurry_eye()
	_sun_before = sun_dir
	# The moon runs behind the sun by its age, and where the sun will stand at that time of year.
	var behind := moon_age / MONTH
	var sun_at := asin(clampf(float(season_info["declination"]) / 23.44, -1.0, 1.0))
	if season == "autumn":
		sun_at = PI - sun_at
	moon_dir = sun_direction(time_hours - behind * 24.0, 23.44 * sin(sun_at + behind * TAU) + 4.0)
	moon_lit = 0.5 - 0.5 * cos(behind * TAU)
	daylight = smoothstep(-0.1, 0.12, sun_dir.y)
	var moonlight := smoothstep(-0.05, 0.15, moon_dir.y) * lerpf(0.12, 1.0, moon_lit) * (1.0 - smoothstep(-0.14, -0.04, sun_dir.y))

	# One light serves as the sun by day and the moon by night.
	var sun_part := smoothstep(-0.035, 0.06, sun_dir.y)
	var through := (1.0 - smoothstep(0.45, 1.0, cover) * lerpf(0.72, 0.97, dark)) * (1.0 - fog * 0.8)
	var col := sun_color(maxf(sun_dir.y, 0.0), float(state[7]))
	var peak := maxf(col.r, maxf(col.g, col.b))
	if sun_part > 0.001:
		light.light_color = Color(col.r / peak, col.g / peak, col.b / peak).lerp(Color(1.0, 0.9, 0.78), 0.45)
		# Cloud spreads the light and takes the colour of a low sun out of it.
		light.light_color = light.light_color.lerp(Color(0.92, 0.95, 1.0), 0.85 * smoothstep(0.65, 1.0, cover))
		light.light_energy = 3.4 * sun_part * through * clampf(pow(peak, 0.6) * 1.25, 0.05, 1.0)
		light.look_at_from_position(Vector3.ZERO, -sun_dir, Vector3.UP if absf(sun_dir.y) < 0.99 else Vector3.RIGHT)
	else:
		light.light_color = Color(0.62, 0.72, 1.0)
		light.light_energy = 0.16 * moonlight * (1.0 - smoothstep(0.4, 1.0, cover) * 0.9) * (1.0 - fog * 0.8)
		light.look_at_from_position(Vector3.ZERO, -moon_dir, Vector3.UP if absf(moon_dir.y) < 0.99 else Vector3.RIGHT)
	light.shadow_enabled = light.light_energy > 0.02 and not Args.has("no-shadow")
	var wet_now: bool = float(world.wetness) > 0.08
	if wet_now != _road_wet:
		_road_wet = wet_now
		if not Args.has("no-ssr"):
			env.ssr_enabled = _ssr_level >= 4 or (_ssr_level >= 2 and _road_wet)
	light.visible = light.light_energy > 0.002

	# Lightning.
	flash = maxf(flash - dt * 5.0, 0.0)
	if weather == "storm" and float(state[4]) > 0.8:
		_flash_wait -= dt
		if _flash_wait <= 0.0:
			_flash_wait = _rng.randf_range(4.0, 16.0)
			flash = _rng.randf_range(0.6, 1.4)
			if _thunder.is_valid():
				_thunder.call(flash)

	# Wind and clouds.
	var gust := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.0007) + 0.12 * sin(Time.get_ticks_msec() * 0.0031)
	var speed: float = float(state[6]) * gust
	wind = Vector3(0.78, 0.0, 0.62) * speed
	_cloud_offset += Vector2(wind.x, wind.z) * dt * 0.00045
	RenderingServer.global_shader_parameter_set("wind_vector", Vector3(wind.x, speed * 0.1, wind.z))
	RenderingServer.global_shader_parameter_set("season_tint", season_info["tint"])
	RenderingServer.global_shader_parameter_set("season_now", float(SEASONS.keys().find(season)))

	_update_wonders(dt, cover, through)

	# Sky.
	var fog_light := Color(0.62, 0.68, 0.76) * (0.03 + 1.05 * daylight) * lerpf(1.0, 0.45, dark)
	if daylight < 1.0:
		var dusk := Color(col.r / peak, col.g / peak, col.b / peak)
		fog_light = fog_light.lerp(dusk * (0.05 + 0.5 * daylight), 0.35 * (1.0 - absf(daylight * 2.0 - 1.0)))
	fog_light += Color(0.5, 0.55, 0.7) * flash * 0.5
	# What lies behind thick fog must fade to the very colour of the sky above it, or the edge of
	# the land shows as a line. The engine darkens its fog colour on the way in; the sky does not.
	var land_fog := fog_light.srgb_to_linear()
	var thick := clampf(fog + 0.4 * (rain + snow), 0.0, 1.0)
	var shared := fog_light * lerpf(0.4, 0.85, daylight)
	land_fog = land_fog.lerp(shared, thick)
	fog_light = fog_light.lerp(shared, thick)
	_sky("sun_dir", sun_dir)
	_sky("moon_dir", moon_dir)
	_sky("turbidity", float(state[7]))
	_sky("cloud_cover", cover)
	_sky("cloud_dark", dark)
	sky_material.set_shader_parameter("high_cloud", float(state[2]))
	sky_material.set_shader_parameter("cloud_offset", _cloud_offset)
	_sky("cloud_shift", _cloud_offset * 9000.0)
	_sky("haze", clampf(fog * 0.9 + rain * 0.25, 0.0, 1.0))
	sky_material.set_shader_parameter("haze_color", Vector3(fog_light.r, fog_light.g, fog_light.b))
	sky_material.set_shader_parameter("flash", flash)
	_sky("moon_glow", lerpf(0.15, 1.0, moon_lit))
	sky_material.set_shader_parameter("moon_lit", moon_lit)
	sky_material.set_shader_parameter("aurora", aurora)
	sky_material.set_shader_parameter("rainbow", rainbow)
	var pole := Vector3(0.0, sin(deg_to_rad(LATITUDE)), cos(deg_to_rad(LATITUDE)))
	sky_material.set_shader_parameter("star_turn", Basis(pole, time_hours / 24.0 * TAU))

	# Fog: thin haze on a clear day, thick in fog and heavy rain.
	env.fog_light_color = land_fog.linear_to_srgb()
	env.fog_light_energy = 1.0
	env.fog_density = 0.00006 + 0.00016 * float(state[7]) / 10.0 + fog * fog * 0.012 + rain * 0.0012 + snow * 0.002
	env.fog_sun_scatter = 0.25 * (1.0 - cover)
	# From above, morning fog fills the valleys; down in it, it is an ordinary thin fog.
	var above := 0.0
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null:
		above = camera.global_position.y - env.fog_height
	env.fog_height = lerpf(env.fog_height, _valley + 34.0, 1.0 if dt <= 0.0 else 1.0 - exp(-dt / 12.0))
	env.fog_height_density = 0.03 * mist * smoothstep(12.0, 70.0, above)
	env.fog_density += 0.0024 * mist * (1.0 - smoothstep(-10.0, 45.0, above))
	env.volumetric_fog_density = 0.0015 + fog * 0.03 + rain * 0.004
	env.volumetric_fog_albedo = Color(0.9, 0.92, 0.95)
	env.volumetric_fog_sky_affect = thick * 0.9 # lit mist hides the sky too
	# In a tunnel the open sky no longer lights the car, and nothing falls on it.
	var eye := get_viewport().get_camera_3d() if is_inside_tree() else null
	# Not before there is a car: the roads round any other place would have to be made here and now.
	if world != null and eye != null and world.has_method("space_at") and world.get("player") != null:
		enclosed = world.space_at(eye.global_position)
	env.ambient_light_energy = float(world.options.get("fill", 1.0)) * (1.0 + flash * 2.0) * lerpf(1.0, 0.07, enclosed)
	rain_particles.visible = enclosed < 0.6
	snow_particles.visible = enclosed < 0.6
	# Nights are kept a little brighter than real, so driving stays possible.
	# Light bounced off sunlit ground and walls takes some of the blue out of the shade.
	env.ambient_light_sky_contribution = 0.72
	env.ambient_light_color = Color(0.5, 0.46, 0.4) * (daylight * lerpf(1.0, 0.45, dark)) + Color(0.75, 0.85, 1.1) * (night_fill * (1.0 - daylight) * (1.0 - 0.6 * moonlight))
	attributes.exposure_multiplier = lerpf(0.75, 1.0, daylight)
	# The brightest a point may count for: a glint of the sun on the car must not turn a sunny street dark. Snow is that bright.
	var snowed: float = clampf(world.snow_cover, 0.0, 1.0) if world != null and "snow_cover" in world else 0.0
	attributes.auto_exposure_max_sensitivity = lerpf(420.0, lerpf(lerpf(230.0, 330.0, smoothstep(0.02, 0.45, sun_dir.y)), 1600.0, snowed), daylight)
	# And the darkest: a street by night stays darker than the same street in the afternoon.
	attributes.auto_exposure_min_sensitivity = lerpf(lerpf(85.0, 60.0, daylight), 60.0, maxf(snowed, enclosed))

	# Ground state: rain soaks the road, then it dries; snow settles and melts.
	if world != null and dt > 0.0:
		var wet: float = world.get("wetness")
		var white: float = world.get("snow_cover")
		if rain > 0.05:
			wet = minf(1.0, wet + dt * rain / 35.0)
		else:
			wet = maxf(0.0, wet - dt / lerpf(160.0, 420.0, cover) * (0.5 + temperature / 20.0))
		if snow > 0.05:
			white = minf(1.0, white + dt * snow / 70.0)
		elif temperature > 1.0:
			white = maxf(0.0, white - dt / 240.0 * clampf(temperature / 8.0, 0.2, 2.0))
		if white > 0.5:
			wet = minf(wet, 1.0 - white)
		world.set("wetness", wet)
		world.set("snow_cover", white)
	if world != null:
		RenderingServer.global_shader_parameter_set("wetness", float(world.get("wetness")))
		RenderingServer.global_shader_parameter_set("snow_cover", float(world.get("snow_cover")))
		if world is World:
			(world as World).water.set_weather(rain, season == "winter", temperature, dt)
	if player != null and is_instance_valid(player):
		player.wind = wind
		player.air_temp = temperature

	# Rain and snow fall around the camera, a little ahead of where it is going.
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var lead := Vector3.ZERO
		if player != null and is_instance_valid(player):
			lead = player.linear_velocity * 0.55
			lead.y = 0.0
		# Drops and flakes are only as bright as the sky behind them.
		var lit := lerpf(0.15, 1.0, daylight)
		for p: GPUParticles3D in [rain_particles, snow_particles]:
			var look: StandardMaterial3D = (p.draw_pass_1 as QuadMesh).material
			look.albedo_color = Color(0.75 * lit, 0.8 * lit, 0.88 * lit, look.albedo_color.a) if p == rain_particles else Color(0.95 * lit, 0.96 * lit, lit, look.albedo_color.a)
		rain_particles.emitting = rain > 0.03
		if rain > 0.03:
			rain_particles.amount_ratio = clampf(rain, 0.05, 1.0)
			rain_particles.global_position = cam.global_position + lead + Vector3(0.0, 11.0, 0.0) - wind * 0.3
			var rm: ParticleProcessMaterial = rain_particles.process_material
			rm.direction = (Vector3(0.0, -1.0, 0.0) + wind * 0.035).normalized()
		snow_particles.emitting = snow > 0.03
		if snow > 0.03:
			snow_particles.amount_ratio = clampf(snow, 0.05, 1.0)
			snow_particles.global_position = cam.global_position + lead * 1.6 + Vector3(0.0, 5.0, 0.0)
			var sm: ParticleProcessMaterial = snow_particles.process_material
			sm.gravity = Vector3(wind.x * 0.25, -0.4, wind.z * 0.25)


## Things only seen now and then: northern lights, rainbows, and fog lying in the valleys.
func _update_wonders(dt: float, cover: float, through: float) -> void:
	_look_wait -= dt
	if _look_wait <= 0.0 and world is World and is_inside_tree() and (world as World).player != null:
		_look_wait = 4.0
		var eye := get_viewport().get_camera_3d()
		if eye != null:
			_look_around((world as World), eye.global_position)
		else:
			_look_wait = 0.0
	# Northern lights: dark, clear nights in cold country, on some of them.
	var luck := fposmod(float(_night) * 0.618034, 1.0)
	var often: float = {"winter": 0.7, "autumn": 0.4, "spring": 0.3}.get(season, 0.0)
	var want := smoothstep(0.35, 0.6, _cold) * (1.0 if luck < often else 0.0) * lerpf(1.0, 0.7, moon_lit)
	want *= 0.75 + 0.25 * sin(time_hours * 5.0 + luck * 20.0)
	aurora = Args.number("aurora", want) * (1.0 - smoothstep(0.45, 0.85, cover)) * (1.0 - fog)
	# A rainbow needs the sun behind and drops still in the air ahead.
	_drops = maxf(rain, _drops - dt / 150.0)
	var low := smoothstep(0.03, 0.12, sun_dir.y) * (1.0 - smoothstep(0.55, 0.68, sun_dir.y))
	rainbow = Args.number("rainbow", smoothstep(0.1, 0.5, _drops) * smoothstep(0.3, 0.75, through)) * low * (1.0 - fog)
	# Mist gathers in damp valleys on still nights and lifts in the morning.
	var early := smoothstep(2.5, 5.0, time_hours) * (1.0 - smoothstep(7.5, 10.0, time_hours))
	var calm := 1.0 - smoothstep(4.5, 7.0, float(state[6]))
	mist = Args.number("mist", early * calm * _damp * (1.0 if season != "summer" else 0.6) * (0.4 + 0.6 * fposmod(luck * 7.0, 1.0)))


## After a jump in time the light on the land, what cars mirror and the eye follow at once, not little by little.
func _hurry_eye() -> void:
	if _eye_speed > 0.0 or not is_inside_tree():
		return
	_eye_speed = attributes.auto_exposure_speed
	attributes.auto_exposure_speed = 40.0
	env.sky.process_mode = Sky.PROCESS_MODE_REALTIME
	if CarProbe.live != null:
		CarProbe.live.process_mode = Node.PROCESS_MODE_ALWAYS # also while the world stands still for a photo
	get_tree().create_timer(0.5, true, false, true).timeout.connect(func() -> void:
		attributes.auto_exposure_speed = _eye_speed
		_eye_speed = 0.0
		env.sky.process_mode = _sky_mode
		if CarProbe.live != null:
			CarProbe.live.process_mode = Node.PROCESS_MODE_INHERIT)


func _look_around(w: World, eye: Vector3) -> void:
	w.jobs.add(200.0, _country_round.bind(w.gen, eye.x + w.origin_x, eye.z + w.origin_z), _know_country)


## What the land is like round a place, on a thread: how cold, how damp, and how low its low ground lies.
static func _country_round(gen: WorldGen, x: float, z: float) -> Vector3:
	var here: PackedFloat32Array = gen.biome_at(x, z)
	var cold := clampf(1.0 - here[5] + smoothstep(0.3, 0.8, here[2]) * 0.4, 0.0, 1.0)
	var damp := smoothstep(0.25, 0.5, here[4]) * (1.0 - here[6])
	var heights := PackedFloat32Array()
	for ring in 3:
		for k in 8:
			var turn := TAU * (k + ring * 0.33) / 8.0
			var far := 450.0 + 650.0 * ring
			heights.append(gen.base_height(x + cos(turn) * far, z + sin(turn) * far))
	heights.sort()
	return Vector3(cold, damp, maxf(heights[3], 0.0))


func _know_country(it: Vector3) -> void:
	_cold = it.x
	_damp = it.y
	_valley = it.z
	if not _country_known: # the first time at once, later little by little
		_country_known = true
		env.fog_height = _valley + 34.0


## A value that both the sky and the pictures of its clouds need.
func _sky(key: String, value: Variant) -> void:
	sky_material.set_shader_parameter(key, value)
	dome.set_value(key, value)
