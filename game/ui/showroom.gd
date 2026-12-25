class_name Showroom
extends Node3D
## The scene behind the menus: the chosen vehicle on a wet road in a dark studio,
## under gates of light that run away to a line of dawn. Menus ask for a framing by
## name with frame(), and the camera glides there.

## Framings. yaw is degrees round from the nose (positive is the car's right), pitch is up.
## rect is the part of the screen, as fractions, that the vehicle (or the part) should fill.
const SHOTS := {
	"title": {"yaw": 24.0, "pitch": 3.5, "fov": 26.0, "rect": Rect2(0.47, 0.30, 0.55, 0.50)},
	"title_b": {"yaw": 152.0, "pitch": 5.0, "fov": 26.0, "rect": Rect2(0.47, 0.30, 0.54, 0.52)},
	"title_c": {"yaw": 62.0, "pitch": 2.5, "fov": 24.0, "rect": Rect2(0.44, 0.32, 0.54, 0.50)},
	"main": {"yaw": 33.0, "pitch": 5.5, "fov": 28.0, "rect": Rect2(0.36, 0.20, 0.58, 0.42)},
	"garage": {"yaw": 38.0, "pitch": 6.0, "fov": 27.0, "rect": Rect2(0.38, 0.21, 0.58, 0.45)},
	"paint": {"yaw": 52.0, "pitch": 9.0, "fov": 28.0, "rect": Rect2(0.39, 0.22, 0.57, 0.52)},
	"wheels": {"yaw": 58.0, "pitch": 5.0, "fov": 24.0, "rect": Rect2(0.47, 0.20, 0.42, 0.56), "part": "wheel"},
	"body": {"yaw": 146.0, "pitch": 10.0, "fov": 28.0, "rect": Rect2(0.40, 0.20, 0.56, 0.52)},
	"roof": {"yaw": 40.0, "pitch": 24.0, "fov": 28.0, "rect": Rect2(0.38, 0.18, 0.58, 0.56)},
	"interior": {"inside": true, "fov": 64.0},
	"back": {"yaw": 118.0, "pitch": 6.0, "fov": 30.0, "rect": Rect2(0.40, 0.22, 0.57, 0.46)},
	"loading": {"yaw": 18.0, "pitch": 3.0, "fov": 26.0, "rect": Rect2(0.42, 0.26, 0.54, 0.46)},
}
const DAWN := Color(1.0, 0.42, 0.12)
const FLOOR_LAYER := 1 << 9
const GATES := 11

var vehicle: Vehicle
var visual: VehicleVisual
var camera := Camera3D.new()
var shot := "main"

var _env: Environment
var _sky_mat: ShaderMaterial
var _floor_mat: ShaderMaterial
var _gate_mats: Array[StandardMaterial3D] = []
var _bars: Array[MeshInstance3D] = []
var _lights: Array = [] # [light, full energy]
var _mirror: SubViewport
var _cabin_lamps: Array[OmniLight3D] = []
var _mirror_cam := Camera3D.new()
var _shown := ""
var _colour := Color(-1, 0, 0)
var _next := "" # the vehicle that appears once the lights have gone down
var _power := 0.0
var _want_power := 1.0
var _time := 0.0
var _awake := 1.0 # seconds the picture is still drawn after the last change
var _orbit := Vector2.ZERO # the player's own turn of the view, in degrees
var _sequence: Array = []
var _sequence_time := 0.0
var _curtain: ColorRect
var _curtain_want := 0.0
var _after_curtain := ""
# The view now, and where it is heading: yaw, pitch, distance, fov, target and sideways shift.
var _now := {}
var _aim := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_air()
	_build_lights()
	_build_gates()
	_build_floor()
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_curtain = ColorRect.new()
	_curtain.color = Color(0.01, 0.012, 0.016, 0.0)
	_curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_curtain)
	camera.near = 0.05
	camera.far = 900.0
	var lens := CameraAttributesPractical.new()
	lens.dof_blur_far_enabled = GraphicsControl.level() >= 2
	lens.dof_blur_amount = 0.07
	camera.attributes = lens
	add_child(camera)
	camera.make_current()
	show_vehicle(String(Settings.base("drive/vehicle")))
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	frame(shot, true)


# --- The set ---

func _build_air() -> void:
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load("res://game/ui/shaders/studio_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 1.0
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 1.2
	_env.ssao_enabled = GraphicsControl.level() >= 1
	_env.ssao_intensity = 2.4
	_env.ssao_radius = 0.7
	_env.glow_enabled = true
	_env.glow_intensity = 0.55
	_env.glow_bloom = 0.04
	_env.glow_hdr_threshold = 1.1
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.06
	_env.adjustment_saturation = 1.12
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)


func _lamp(at: Vector3, look: Vector3, size: Vector2, energy: float, colour: Color, shadow: bool) -> void:
	var l := AreaLight3D.new()
	l.light_energy = energy
	l.light_color = colour
	l.shadow_enabled = shadow
	l.light_specular = 0.6
	add_child(l)
	_lights.append([l, energy, at, look, size])
	_hang(_lights[-1], 1.0)


## The lamps hang further off, and are larger, for a lorry or a bus than for a car.
func _hang(l: Array, times: float) -> void:
	var lamp: AreaLight3D = l[0]
	var at: Vector3 = l[2] * times
	var look: Vector3 = l[3] * times
	lamp.area_size = l[4] * times
	lamp.area_range = 16.0 * times
	lamp.look_at_from_position(at, look, Vector3.FORWARD if absf((look - at).normalized().y) > 0.95 else Vector3.UP)


func _build_lights() -> void:
	_lamp(Vector3(-1.9, 4.6, 0.0), Vector3(-0.3, 0.4, 0.0), Vector2(1.2, 7.0), 5.0, Color(0.94, 0.97, 1.0), true)
	_lamp(Vector3(1.9, 4.6, 0.0), Vector3(0.3, 0.4, 0.0), Vector2(1.2, 7.0), 5.0, Color(0.94, 0.97, 1.0), false)
	_lamp(Vector3(6.5, 2.2, -1.0), Vector3(0.0, 0.7, 0.0), Vector2(7.0, 1.6), 9.0, Color(0.9, 0.95, 1.0), false)
	_lamp(Vector3(0.0, 1.9, 9.0), Vector3(0.0, 0.7, 0.0), Vector2(9.0, 0.8), 3.0, Color(1.0, 0.56, 0.28), false)
	_lamp(Vector3(1.5, 2.4, -9.0), Vector3(0.0, 0.6, 0.0), Vector2(6.0, 1.4), 2.6, Color(0.95, 0.97, 1.0), false)
	_lamp(Vector3(-6.5, 1.8, 3.0), Vector3(0.0, 0.7, 0.5), Vector2(7.0, 0.8), 2.2, Color(0.55, 0.72, 1.0), false)


## Portals of light every few metres down the road, ahead of the car and behind it.
func _build_gates() -> void:
	var bar := BoxMesh.new()
	bar.size = Vector3.ONE
	for i in GATES:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.BLACK
		mat.emission_enabled = true
		_gate_mats.append(mat)
		for way: float in [-1.0, 1.0]:
			if i == 0 and way > 0.0:
				continue
			var z := way * (i * 9.0 + (0.0 if way < 0.0 else 0.0)) - 7.5
			var w := 7.0
			var h := 5.8
			for part: Array in [[Vector3(-w, h * 0.5, z), Vector3(0.07, h, 0.07)], [Vector3(w, h * 0.5, z), Vector3(0.07, h, 0.07)], [Vector3(0.0, h, z), Vector3(w * 2.0 + 0.07, 0.07, 0.07)]]:
				var m := MeshInstance3D.new()
				m.mesh = bar
				m.material_override = mat
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				m.position = part[0]
				m.scale = part[1]
				add_child(m)
				_bars.append(m)


func _build_floor() -> void:
	_mirror = SubViewport.new()
	_mirror.size = Vector2i(800, 450)
	_mirror.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_mirror.use_hdr_2d = true
	_mirror.msaa_3d = Viewport.MSAA_2X
	_mirror.positional_shadow_atlas_size = 1024
	add_child(_mirror)
	_mirror.add_child(_mirror_cam)
	_mirror.world_3d = get_world_3d()
	var plain: Environment = _env.duplicate()
	plain.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	plain.tonemap_exposure = 1.0
	plain.ssao_enabled = false
	plain.glow_enabled = false
	plain.adjustment_enabled = false
	_mirror_cam.environment = plain
	_mirror_cam.cull_mask = 0xFFFFF & ~FLOOR_LAYER
	_mirror_cam.current = true
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200, 1200)
	ground.mesh = plane
	ground.layers = FLOOR_LAYER
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = load("res://game/ui/shaders/studio_floor.gdshader")
	_floor_mat.set_shader_parameter("mirror", _mirror.get_texture())
	_floor_mat.set_shader_parameter("grain", load("res://assets/road/asphalt_a_normal.jpg"))
	_floor_mat.set_shader_parameter("tarmac", load("res://assets/road/asphalt_a_albedo.jpg"))
	ground.material_override = _floor_mat
	add_child(ground)


func _on_resize() -> void:
	var s := get_viewport().get_visible_rect().size
	var window := Vector2(get_window().size)
	var k: float = [0.35, 0.5, 0.6, 0.75, 1.0][clampi(GraphicsControl.level(), 0, 4)]
	_mirror.size = Vector2i((window * k).max(Vector2(64, 64)))
	_stir()
	if s.x > 0.0 and not _aim.is_empty():
		_aim = _solve(shot)


# --- The vehicle ---

## Puts a vehicle on the floor. colour with r < 0 means the paint chosen for it.
## With dip, the lights go down while the vehicles change over.
func show_vehicle(id: String, colour: Color = Color(-1, 0, 0), dip: bool = false) -> void:
	if colour.r < 0.0:
		colour = VehicleSpecs.paint_colour(id)
	if id == _shown and colour == _colour:
		_next = ""
		_want_power = 1.0
		return
	_colour = colour
	if dip and vehicle != null and id != _shown:
		_next = id
		_want_power = 0.0
		return
	_place(id)


func _place(id: String) -> void:
	_shown = id
	_stir()
	_next = ""
	if vehicle != null:
		vehicle.queue_free()
	vehicle = Vehicle.new()
	add_child(vehicle)
	vehicle.setup(id)
	vehicle.freeze = true
	vehicle.set_physics_process(false)
	vehicle.collision_layer = 0
	vehicle.collision_mask = 0
	# At rest, with the front wheels turned a little, as cars are always photographed.
	vehicle.rest_pose(0.16)
	visual = VehicleVisual.new()
	visual.is_player = true # so the instruments are lit
	vehicle.add_child(visual)
	visual.setup(vehicle, _colour)
	_floor_mat.set_shader_parameter("car", Vector2(float(vehicle.spec["width"]), float(vehicle.spec["length"])) * 0.5)
	var times := maxf(1.0, maxf(float(vehicle.spec["height"]) / 1.9, float(vehicle.spec["length"]) / 6.2))
	for l: Array in _lights:
		_hang(l, times)
	_dress()
	_aim = _solve(shot)


## Lamps lit, but without throwing beams across the set.
func _dress() -> void:
	if visual.has_method("set_lights"):
		visual.set_lights(true)
	if "headlights" in visual:
		for l: Light3D in visual.headlights:
			l.visible = false


## Shows the player's latest choices for the vehicle standing there.
func refresh_options() -> void:
	if visual == null:
		return
	_stir()
	visual.apply_options()
	_colour = VehicleSpecs.paint_colour(_shown)
	_dress()


# --- The camera ---

## Glides to a named framing, or jumps there.
func frame(name: String, instant: bool = false) -> void:
	if not SHOTS.has(name):
		name = "main"
	_sequence.clear()
	_go(name, instant)


func _go(name: String, instant: bool) -> void:
	var was_inside: bool = SHOTS[shot].get("inside", false)
	var inside: bool = SHOTS[name].get("inside", false)
	if was_inside != inside and not instant and not _now.is_empty():
		# There is no path through the door: close the curtain, move, open it.
		_after_curtain = name
		_curtain_want = 1.0
		return
	shot = name
	_light_for(inside)
	_orbit = Vector2.ZERO
	_stir()
	_aim = _solve(name)
	if instant or _now.is_empty():
		_now = _aim.duplicate()


## Cuts from one framing to the next every few seconds, for the title screen.
func play(names: Array, seconds: float = 9.0) -> void:
	_sequence = names.duplicate()
	_sequence_time = seconds
	_go(names[0], _now.is_empty())


## Turns the view by the player's hand.
func turn(by: Vector2) -> void:
	_stir()
	_orbit.x = wrapf(_orbit.x + by.x, -180.0, 180.0)
	_orbit.y = clampf(_orbit.y + by.y, -4.0 - float(_aim.get("pitch", 5.0)) + 2.0, 40.0)


func _box_for(name: String) -> AABB:
	var spec := vehicle.spec
	var l := float(spec["length"])
	var w := float(spec["width"])
	var h := float(spec["height"])
	if SHOTS[name].get("part", "") == "wheel":
		var r := float(spec["wheel_radius"])
		var c := Vector3(float(spec["track"]) * 0.5, r, -float(spec["wheelbase"]) * 0.5)
		return AABB(c - Vector3(0.12, r * 1.15, r * 1.15), Vector3(0.24, r * 2.3, r * 2.3))
	return AABB(Vector3(-w * 0.5, 0.0, VehicleSpecs.body_middle(spec) - l * 0.5), Vector3(w, h, l))


## Where the camera has to stand for the vehicle to fill the wanted part of the screen.
## Lamps for the paint outside; far dimmer seen from the seats, where the roof is in their way.
func _light_for(inside: bool) -> void:
	_sky_mat.set_shader_parameter("lamps", 0.12 if inside else 1.0)
	if _cabin_lamps.is_empty():
		# Soft lamps under the roof, so the trim can be seen for what it is.
		for z: float in [-0.35, 0.45]:
			var lamp := OmniLight3D.new()
			lamp.omni_range = 3.0
			lamp.omni_attenuation = 0.8
			lamp.light_energy = 1.7
			lamp.light_color = Color(1.0, 0.95, 0.88)
			lamp.light_specular = 0.0
			lamp.light_size = 0.4
			lamp.set_meta("z", z)
			add_child(lamp)
			_cabin_lamps.append(lamp)
	for lamp in _cabin_lamps:
		lamp.visible = inside
		if vehicle != null:
			lamp.position = Vector3(0.0, (vehicle.spec["seat"] as Vector3).y + 0.14, (vehicle.spec["seat"] as Vector3).z + float(lamp.get_meta("z")))


func _solve(name: String) -> Dictionary:
	var s: Dictionary = SHOTS[name]
	if s.get("inside", false):
		return {"inside": true, "fov": s["fov"], "yaw": 0.0, "pitch": 0.0, "dist": 1.0, "target": Vector3.ZERO, "shift": Vector2.ZERO}
	var box := _box_for(name)
	var c := box.get_center()
	var yaw := deg_to_rad(float(s["yaw"]))
	var pitch := deg_to_rad(float(s["pitch"]))
	var d := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var b := Basis.looking_at(-d, Vector3.UP)
	var view := get_viewport().get_visible_rect().size
	var ty := tan(deg_to_rad(float(s["fov"])) * 0.5)
	var tx := ty * view.x / maxf(view.y, 1.0)
	var r: Rect2 = s["rect"]
	# Fractions of the screen to -1..1 with up positive.
	var want_c := Vector2(r.get_center().x * 2.0 - 1.0, 1.0 - r.get_center().y * 2.0)
	var want_s := r.size * 2.0
	# On a very wide screen the car keeps the size it has on a normal one.
	want_s.x *= clampf((16.0 / 9.0) / (view.x / maxf(view.y, 1.0)), 0.5, 1.2)
	var dist := box.size.length() * 2.0
	var shift := Vector2.ZERO
	for _i in 12:
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for k in 8:
			var q := (box.get_endpoint(k) - c) * b
			var depth := maxf(dist - q.z, 0.2)
			var at := Vector2((q.x - shift.x) / (depth * tx), (q.y - shift.y) / (depth * ty))
			lo = lo.min(at)
			hi = hi.max(at)
		var size := hi - lo
		dist *= maxf(size.x / want_s.x, size.y / want_s.y)
		var mid := (lo + hi) * 0.5
		shift += Vector2((mid.x - want_c.x) * tx, (mid.y - want_c.y) * ty) * dist
	return {"inside": false, "fov": s["fov"], "yaw": float(s["yaw"]), "pitch": float(s["pitch"]), "dist": dist, "target": c, "shift": shift}


## Keeps the picture coming for a moment longer: something is about to look different.
func _stir() -> void:
	_awake = 0.6


## Whether anything still moves. Once all is still the camera is left alone, and no new picture is drawn.
func _moving() -> bool:
	if _power != _want_power or _curtain.color.a != _curtain_want or _next != "" or _after_curtain != "" or not _sequence.is_empty() or _now.is_empty():
		return true
	if bool(_now["inside"]) != bool(_aim["inside"]):
		return true
	for key: String in ["yaw", "pitch", "dist", "fov"]:
		if absf(wrapf(float(_aim[key]) - float(_now[key]), -180.0, 180.0)) > 0.004:
			return true
	return not (_now["target"] as Vector3).is_equal_approx(_aim["target"]) and (_now["target"] as Vector3).distance_to(_aim["target"]) > 0.0005


func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	_time += dt
	if vehicle == null or _aim.is_empty():
		return
	if _moving():
		_stir()
	_awake -= dt
	if _awake <= 0.0:
		return
	if not _sequence.is_empty():
		_sequence_time -= dt
		if _sequence_time < 0.5 and _curtain_want < 0.5 and _sequence.size() > 1:
			_sequence.push_back(_sequence.pop_front())
			_after_curtain = _sequence[0]
			_curtain_want = 1.0
	_run_curtain(dt)
	_run_power(dt)
	_move(dt)


func _run_curtain(dt: float) -> void:
	var a := move_toward(_curtain.color.a, _curtain_want, dt / (0.22 if _sequence.is_empty() else 0.5))
	_curtain.color.a = a
	if a >= 1.0 and _after_curtain != "":
		var name := _after_curtain
		_after_curtain = ""
		_curtain_want = 0.0
		_sequence_time = 9.0
		var keep := _sequence.duplicate()
		_go(name, true)
		_sequence = keep


func _run_power(dt: float) -> void:
	var was := _power
	_power = move_toward(_power, _want_power, dt * (6.0 if _want_power < _power else 1.6))
	if _power <= 0.0 and _next != "":
		_place(_next)
		_want_power = 1.0
	if _power == was and _time > 1.0:
		return
	# The gates strike one after another, away from the car.
	for i in _gate_mats.size():
		var lit := smoothstep(float(i) / GATES * 0.6, float(i) / GATES * 0.6 + 0.35, _power)
		var far := exp(-i * 0.24)
		_gate_mats[i].emission = Color(0.86, 0.93, 1.0).lerp(DAWN, clampf(i / 8.0, 0.0, 1.0))
		_gate_mats[i].emission_energy_multiplier = lit * 1.7 * far
	var p := _power * _power
	_env.background_energy_multiplier = 0.04 + 0.96 * p
	_mirror_cam.environment.background_energy_multiplier = _env.background_energy_multiplier
	_floor_mat.set_shader_parameter("power", 0.1 + 0.9 * p)
	for l: Array in _lights:
		(l[0] as Light3D).light_energy = float(l[1]) * p


func _move(dt: float) -> void:
	var k := 1.0 - exp(-dt * 3.4)
	if _aim["inside"]:
		_now = _aim.duplicate()
	else:
		_now["inside"] = false
		_now["yaw"] = float(_now["yaw"]) + wrapf(float(_aim["yaw"]) - float(_now["yaw"]), -180.0, 180.0) * k
		for key: String in ["pitch", "dist", "fov"]:
			_now[key] = lerpf(float(_now[key]), float(_aim[key]), k)
		_now["target"] = (_now["target"] as Vector3).lerp(_aim["target"], k)
		_now["shift"] = (_now["shift"] as Vector2).lerp(_aim["shift"], k)
	camera.fov = _now["fov"]
	var lens: CameraAttributesPractical = camera.attributes
	if _now["inside"]:
		var seat: Vector3 = vehicle.spec["seat"]
		var eye := seat + Vector3(absf(seat.x), 0.05, 0.30 if _shown in ["supercar", "truck", "lorry", "bus", "classic"] else 0.55)
		var look := Vector3(deg_to_rad(-21.0 + _orbit.y * 0.5), deg_to_rad(4.0 - _orbit.x), 0.0)
		camera.global_transform = Transform3D(Basis.from_euler(look, EULER_ORDER_YXZ), eye)
		lens.dof_blur_far_distance = 4.0
		lens.dof_blur_far_transition = 6.0
	else:
		var yaw := deg_to_rad(float(_now["yaw"]) + _orbit.x)
		var pitch := deg_to_rad(maxf(float(_now["pitch"]) + _orbit.y, 1.0))
		var d := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
		var b := Basis.looking_at(-d, Vector3.UP)
		var shift: Vector2 = _now["shift"]
		var eye: Vector3 = (_now["target"] as Vector3) + d * float(_now["dist"]) + b.x * shift.x + b.y * shift.y
		if eye.y < 0.16:
			eye.y = 0.16
		camera.global_transform = Transform3D(b, eye)
		var reach := float(_now["dist"])
		lens.dof_blur_far_distance = reach + float(vehicle.spec["length"]) * 0.75
		lens.dof_blur_far_transition = reach * 1.6
	# Nothing stands between the camera and the car, nor a bright post behind the words on the left.
	if not _now["inside"]:
		var ahead := -camera.global_transform.basis.z
		var limit := float(_now["dist"]) * 0.92
		for m in _bars:
			var depth := (m.position - camera.global_position).dot(ahead)
			var hide_by := 1.0 - smoothstep(limit - 1.0, limit + 1.5, depth)
			if m.scale.y > 1.0 and depth > 0.1:
				var across := camera.unproject_position(m.position).x / get_viewport().get_visible_rect().size.x
				hide_by = maxf(hide_by, 1.0 - smoothstep(0.36, 0.44, across))
			if not is_equal_approx(m.transparency, hide_by):
				m.transparency = hide_by
	else:
		for m in _bars:
			m.transparency = 0.0
	# The mirrored view for the wet floor: the same camera under the ground, turned to stay right-handed.
	var g := camera.global_transform
	var flip := Vector3(1.0, -1.0, 1.0)
	_mirror_cam.global_transform = Transform3D(Basis(g.basis.x * flip, -(g.basis.y * flip), g.basis.z * flip), g.origin * flip)
	_mirror_cam.fov = camera.fov
	_mirror_cam.near = camera.near
	_mirror_cam.far = camera.far
	if not camera.current and get_viewport().get_camera_3d() == null:
		camera.make_current()
