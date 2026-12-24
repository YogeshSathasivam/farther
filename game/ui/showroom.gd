class_name Showroom
extends Node3D
## The scene behind the menus: the chosen vehicle on a quiet floor, slowly turning.

var vehicle: Vehicle
var visual: VehicleVisual
var camera := Camera3D.new()
var _pivot := Node3D.new()
var _shown := ""
var _colour := Color(-1, 0, 0)
var _angle := 0.6
var _distance := 7.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.16, 0.2, 0.27)
	sm.sky_horizon_color = Color(0.62, 0.58, 0.55)
	sm.ground_bottom_color = Color(0.02, 0.02, 0.025)
	sm.ground_horizon_color = Color(0.6, 0.56, 0.53)
	sm.sun_angle_max = 40.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.3
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssr_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.fog_enabled = true
	env.fog_light_color = Color(0.5, 0.47, 0.45)
	env.fog_density = 0.012
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-38.0, 140.0, 0.0)
	key.light_energy = 2.2
	key.light_color = Color(1.0, 0.94, 0.86)
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 30.0
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18.0, -60.0, 0.0)
	rim.light_energy = 0.7
	rim.light_color = Color(0.7, 0.8, 1.0)
	add_child(rim)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	floor_mesh.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.16, 0.165, 0.17)
	fm.roughness = 0.28
	fm.metallic = 0.0
	if ResourceLoader.exists("res://assets/road/asphalt_a_normal.jpg"):
		fm.normal_enabled = true
		fm.normal_texture = load("res://assets/road/asphalt_a_normal.jpg")
		fm.normal_scale = 0.35
		fm.uv1_scale = Vector3(90, 90, 1)
	floor_mesh.material_override = fm
	add_child(floor_mesh)
	add_child(_pivot)
	camera.fov = 38.0
	camera.near = 0.1
	add_child(camera)
	camera.make_current()
	show_vehicle(String(Settings.base("drive/vehicle")))


## Puts a vehicle on the floor. colour with r < 0 means the paint chosen for it.
func show_vehicle(id: String, colour: Color = Color(-1, 0, 0)) -> void:
	if colour.r < 0.0:
		colour = VehicleSpecs.paint_colour(id)
	if id == _shown and colour == _colour:
		return
	_shown = id
	_colour = colour
	if vehicle != null:
		vehicle.queue_free()
	vehicle = Vehicle.new()
	_pivot.add_child(vehicle)
	vehicle.setup(id)
	vehicle.freeze = true
	vehicle.set_physics_process(false)
	vehicle.collision_layer = 0
	vehicle.collision_mask = 0
	# Sit the wheels where they rest, instead of hanging at full droop.
	for i in 4:
		vehicle.contacts[i * 10] = 1.0
		vehicle.out[Vehicle.O_WHEELS + i * Vehicle.W_STRIDE + 4] = vehicle.ray_setup[i * 6 + 4]
	visual = VehicleVisual.new()
	vehicle.add_child(visual)
	visual.setup(vehicle, colour)
	_distance = float(vehicle.spec["length"]) * 1.25 + 2.4


func _process(dt: float) -> void:
	_angle += dt * 0.12
	if vehicle == null:
		return
	var h := float(vehicle.spec["height"])
	# The menu covers the left of the screen, so look a little to the left of the vehicle.
	var focus := Vector3(0.0, h * 0.45, 0.0)
	var dir := Vector3(sin(_angle), 0.0, cos(_angle))
	camera.global_position = focus + dir * _distance + Vector3.UP * (h * 0.55 + 0.5)
	camera.look_at(focus + dir.cross(Vector3.UP) * (_distance * 0.2), Vector3.UP)
	if not camera.current and get_viewport().get_camera_3d() == null:
		camera.make_current()
