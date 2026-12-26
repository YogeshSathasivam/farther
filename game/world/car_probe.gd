class_name CarProbe
extends Node3D
## What painted cars mirror: a cube-shaped picture of the surroundings taken
## where the player's car is. (Godot's own ReflectionProbe draws all six sides
## within one frame, which showed as a hitch several times a second. This one
## draws one small side per frame, so every frame costs the same.)
##
## Car materials read it through two shader globals:
##   global uniform samplerCube car_env;   // direction in world space
##   global uniform float car_env_on;      // 1 when it can be used
##   vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
##   RADIANCE = vec4(textureLod(car_env, r, ROUGHNESS * 5.0).rgb, car_env_on);

const CAR_LAYER := 11 # visual layer for the bodies of cars: they are left out of the picture
const SUN_LAYER := 13 # the real sun, whose shadows would be drawn again for every small view
const FILL_LAYER := 21 # a copy of it without shadows, which ordinary cameras do not see
const SIZE := 128
const COPIES := 6 # sizes from sharp to soft
const SIDES: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]

static var live: CarProbe

var target: Node3D
var enabled := true:
	set(value):
		enabled = value
		if not value and _ready_sides >= 6:
			RenderingServer.global_shader_parameter_set("car_env_on", 0.0)
		_ready_sides = 0
var _view: SubViewport
var _camera: Camera3D
var _fill: DirectionalLight3D
var _sun: DirectionalLight3D
var _side := 0
var _ready_sides := 0
var _drawn := -1 # the side drawn last frame, still to be copied
var _drawn_basis := Basis.IDENTITY
var _layer_wait := 0.0
var _texture: TextureCubemapRD
var _rd: RenderingDevice
var _cube := RID()
var _slices: Array[RID] = [] # one per side and size
var _sets: Array[RID] = []
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _view_set := RID()
var _view_tex := RID()


func _ready() -> void:
	live = self
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		set_process(false)
		return
	_view = SubViewport.new()
	_view.size = Vector2i(SIZE, SIZE)
	_view.use_hdr_2d = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.positional_shadow_atlas_size = 0
	_view.mesh_lod_threshold = 8.0
	_view.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_view)
	_camera = Camera3D.new()
	_camera.fov = 90.0
	_camera.near = 0.5
	_camera.far = 260.0
	_camera.attributes = CameraAttributesPractical.new() # or it would adapt to the dark, on top of the view that shows the paint
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.add_child(_camera)
	_fill = DirectionalLight3D.new()
	_fill.shadow_enabled = false
	_fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_fill.layers = 1 << (FILL_LAYER - 1)
	add_child(_fill)
	_view.world_3d = get_viewport().find_world_3d()
	_camera.current = true
	RenderingServer.call_on_render_thread(_make_cube)


func ready_share() -> float:
	return clampf(_ready_sides / 6.0, 0.0, 1.0) if enabled and _rd != null else 1.0


## Uses the game's sky, but none of its costly effects.
func set_sky(env: Environment, sun: DirectionalLight3D) -> void:
	if _camera == null:
		return
	_sun = sun
	sun.layers = 1 << (SUN_LAYER - 1)
	var plain := Environment.new()
	plain.background_mode = Environment.BG_SKY
	plain.sky = env.sky
	plain.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	plain.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_camera.environment = plain


func _make_cube() -> void:
	var file: RDShaderFile = load("res://game/shaders/car_env.glsl")
	_shader = _rd.shader_create_from_spirv(file.get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	f.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE
	f.width = SIZE
	f.height = SIZE
	f.array_layers = 6
	f.mipmaps = COPIES
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_cube = _rd.texture_create(f, RDTextureView.new())
	_rd.texture_clear(_cube, Color(0.2, 0.22, 0.25), 0, COPIES, 0, 6)
	for side in 6:
		for m in COPIES:
			var slice := _rd.texture_create_shared_from_slice(RDTextureView.new(), _cube, side, m)
			_slices.append(slice)
			var u := RDUniform.new()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
			u.binding = 0
			u.add_id(slice)
			_sets.append(_rd.uniform_set_create([u], _shader, 1))
	var s := RDSamplerState.new()
	s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _rd.sampler_create(s)
	_texture = TextureCubemapRD.new()
	_texture.texture_rd_rid = _cube
	RenderingServer.global_shader_parameter_set.call_deferred("car_env", _texture)


func _exit_tree() -> void:
	if live == self:
		live = null
	RenderingServer.global_shader_parameter_set("car_env_on", 0.0)
	if _rd == null:
		return
	if _texture != null:
		RenderingServer.global_shader_parameter_set("car_env", null)
		_texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_free_cube)


func _free_cube() -> void:
	for r: RID in _sets + _slices + [_cube, _sampler, _shader]:
		if r.is_valid():
			_rd.free_rid(r)
	_sets.clear()
	_slices.clear()


## Copies the finished camera picture into its side of the cube, sharp and soft.
func _copy(side: int, basis: Basis) -> void:
	if _sets.is_empty():
		return
	var source := RenderingServer.texture_get_rd_texture(_view.get_texture().get_rid())
	if not source.is_valid():
		return
	if source != _view_tex or not _rd.uniform_set_is_valid(_view_set):
		_view_tex = source
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.binding = 0
		u.add_id(_sampler)
		u.add_id(source)
		_view_set = _rd.uniform_set_create([u], _shader, 0)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _view_set, 0)
	for m in COPIES:
		var px := SIZE >> m
		var push := PackedFloat32Array([basis.x.x, basis.x.y, basis.x.z, side, basis.y.x, basis.y.y, basis.y.z, px, basis.z.x, basis.z.y, basis.z.z, 0.25 / px if m == 0 else 0.6 / px]).to_byte_array()
		_rd.compute_list_bind_uniform_set(list, _sets[side * COPIES + m], 1)
		_rd.compute_list_set_push_constant(list, push, push.size())
		_rd.compute_list_dispatch(list, ceili(px / 8.0), ceili(px / 8.0), 1)
	_rd.compute_list_end()


## Puts every visible part of a car on the layer that is left out of the picture.
static func adopt(car: Node) -> void:
	for part: Node in car.find_children("*", "MeshInstance3D", true, false):
		(part as MeshInstance3D).layers = 1 << (CAR_LAYER - 1)


func _process(dt: float) -> void:
	if not enabled or target == null or not is_instance_valid(target):
		return
	_layer_wait -= dt
	if _layer_wait <= 0.0:
		_layer_wait = 2.0
		adopt(target)
	if _drawn >= 0:
		RenderingServer.call_on_render_thread(_copy.bind(_drawn, _drawn_basis))
		_ready_sides += 1
		if _ready_sides == 6:
			RenderingServer.global_shader_parameter_set("car_env_on", 1.0)
	if Mirrors.live and Engine.get_process_frames() % 2 == 1:
		_drawn = -1 # the driving mirrors are drawn this time
		return
	var look := SIDES[_side]
	_drawn_basis = Basis.looking_at(look, Vector3.UP if absf(look.y) < 0.5 else Vector3.BACK)
	_camera.global_transform = Transform3D(_drawn_basis, target.get_global_transform_interpolated().origin + Vector3(0.0, 0.8, 0.0))
	_camera.cull_mask = (1 << FILL_LAYER) - 1 & ~(1 << (CAR_LAYER - 1)) & ~(1 << (Scatter.SMALL_LAYER - 1)) & ~(1 << (SUN_LAYER - 1))
	if _sun != null:
		_fill.global_transform = _sun.global_transform
		_fill.light_color = _sun.light_color
		_fill.light_energy = _sun.light_energy * 0.8
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_drawn = _side
	_side = (_side + 1) % 6
