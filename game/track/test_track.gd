class_name TestTrack
extends Node3D
## A flat proving ground: every surface, a skid pad, a slalom, bumps, a jump
## and hills. Used for tuning, automated tests and trying out a steering wheel.

const SURFACE_NAMES := ["Asphalt", "Gravel", "Grass", "Dirt", "Sand", "Snow", "Rock", "Water", "Ice"]
const SURFACE_COLOURS := [
	Color(0.16, 0.16, 0.17), Color(0.42, 0.39, 0.34), Color(0.2, 0.36, 0.12), Color(0.33, 0.24, 0.16),
	Color(0.74, 0.66, 0.46), Color(0.9, 0.92, 0.95), Color(0.4, 0.4, 0.4), Color(0.1, 0.2, 0.3), Color(0.7, 0.85, 0.92),
]

var wetness := 0.0
var snow_cover := 0.0
var sun: DirectionalLight3D
var env: Environment


func _ready() -> void:
	_build_sky()
	# Strips of each surface, side by side, 2 km long.
	_ground(Rect2(-150, -1500, 300, 3000), 0)
	_ground(Rect2(150, -1500, 120, 3000), 1)
	_ground(Rect2(270, -1500, 120, 3000), 3)
	_ground(Rect2(390, -1500, 120, 3000), 4)
	_ground(Rect2(510, -1500, 120, 3000), 5)
	_ground(Rect2(630, -1500, 120, 3000), 8)
	_ground(Rect2(-600, -1500, 450, 3000), 2)
	_ground(Rect2(-1500, -1500, 900, 3000), 0)
	_ground(Rect2(750, -1500, 750, 3000), 0)
	_ground(Rect2(-1500, -3000, 3000, 1500), 2)
	_ground(Rect2(-1500, 1500, 3000, 1500), 2)

	# Slalom on the main strip.
	for i in 12:
		_cone(Vector3(40.0, 0.0, -120.0 - i * 18.0))
	# Speed bumps.
	for i in 4:
		_bump(Vector3(-60.0, 0.0, -150.0 - i * 9.0), 6.0, 0.07)
	# Rough section: offset bumps on each side.
	for i in 14:
		_bump(Vector3(-84.0 + (2.2 if i % 2 == 0 else -2.2), 0.0, -150.0 - i * 3.2), 2.2, 0.05)
	# A jump and two hills.
	_ramp(Vector3(-110.0, 0.0, -260.0), Vector3(8.0, 1.6, 14.0), 0)
	_hill(Vector3(-900.0, 0.0, -400.0), 60.0, 0.10)
	_hill(Vector3(-1000.0, 0.0, -400.0), 60.0, 0.20)
	_hill(Vector3(-1100.0, 0.0, -400.0), 60.0, 0.30)
	# Walls to hit.
	_wall(Vector3(0.0, 0.0, -1400.0), Vector3(120.0, 1.2, 0.6))
	_wall(Vector3(110.0, 0.0, -600.0), Vector3(0.6, 1.0, 60.0))


func _build_sky() -> void:
	var world_env := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var mat := PhysicalSkyMaterial.new()
	mat.ground_color = Color(0.25, 0.27, 0.3)
	sky.sky_material = mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_density = 0.0004
	env.fog_aerial_perspective = 0.6
	env.glow_enabled = true
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.light_angular_distance = 0.5
	add_child(sun)


func _material(surface: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://game/track/track_ground.gdshader")
	m.set_shader_parameter("base", SURFACE_COLOURS[surface])
	m.set_shader_parameter("rough", 0.55 if surface == 0 else (0.25 if surface == 8 else 0.9))
	return m


func _static(shape: Shape3D, pos: Vector3, surface: int, basis := Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.transform = Transform3D(basis, pos)
	body.set_meta("surface", surface)
	body.collision_layer = 1
	add_child(body)
	return body


func _ground(rect: Rect2, surface: int) -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(rect.size.x, 2.0, rect.size.y)
	var centre := Vector3(rect.position.x + rect.size.x * 0.5, -1.0, rect.position.y + rect.size.y * 0.5)
	var body := _static(box, centre, surface)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = rect.size
	mesh.mesh = plane
	mesh.position.y = 1.0
	mesh.material_override = _material(surface)
	body.add_child(mesh)


func _boxed(pos: Vector3, size: Vector3, surface: int, colour: Color, basis := Basis.IDENTITY) -> StaticBody3D:
	var box := BoxShape3D.new()
	box.size = size
	var body := _static(box, pos, surface, basis)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.8
	mesh.material_override = m
	body.add_child(mesh)
	return body


func _bump(pos: Vector3, width: float, height: float) -> void:
	# A shallow wedge pair reads as a rounded hump to the suspension.
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.6
	cyl.height = width
	var body := _static(cyl, pos + Vector3(0.0, height - 1.6, 0.0), 0, Basis(Vector3.FORWARD, PI * 0.5))
	var mesh := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.6
	cm.bottom_radius = 1.6
	cm.height = width
	cm.radial_segments = 96
	mesh.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.7, 0.1)
	mesh.material_override = m
	body.add_child(mesh)


func _ramp(pos: Vector3, size: Vector3, surface: int) -> void:
	var angle := atan2(size.y, size.z)
	var length := sqrt(size.y * size.y + size.z * size.z)
	var basis := Basis(Vector3.RIGHT, angle)
	var centre := pos + Vector3(0.0, size.y * 0.5, -size.z * 0.5) - basis.y * 0.15
	_boxed(centre, Vector3(size.x, 0.3, length), surface, Color(0.5, 0.5, 0.55), basis)


func _hill(pos: Vector3, width: float, grade: float) -> void:
	var run := 120.0
	var rise := run * grade
	var angle := atan(grade)
	var length := sqrt(run * run + rise * rise)
	var up_basis := Basis(Vector3.RIGHT, angle)
	_boxed(pos + Vector3(0.0, rise * 0.5, -run * 0.5) - up_basis.y * 0.5, Vector3(width, 1.0, length), 0, Color(0.22, 0.22, 0.24), up_basis)
	_boxed(pos + Vector3(0.0, rise - 0.5, -run - 20.0), Vector3(width, 1.0, 40.0), 0, Color(0.22, 0.22, 0.24))
	var down_basis := Basis(Vector3.RIGHT, -angle)
	_boxed(pos + Vector3(0.0, rise * 0.5, -run * 1.5 - 40.0) - down_basis.y * 0.5, Vector3(width, 1.0, length), 0, Color(0.22, 0.22, 0.24), down_basis)


func _wall(pos: Vector3, size: Vector3) -> void:
	var body := _boxed(pos + Vector3(0.0, size.y * 0.5, 0.0), size, 0, Color(0.75, 0.75, 0.72))
	body.remove_meta("surface")


func _cone(pos: Vector3) -> void:
	var body := RigidBody3D.new()
	body.mass = 2.5
	body.collision_layer = 4
	body.collision_mask = 1 | 2 | 4
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.16
	shape.height = 0.5
	col.shape = shape
	col.position.y = 0.25
	body.add_child(col)
	var mesh := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.17
	cm.height = 0.5
	mesh.mesh = cm
	mesh.position.y = 0.25
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.35, 0.05)
	mesh.material_override = m
	body.add_child(mesh)
	body.position = pos
	add_child(body)


# --- What a drive session asks of any world ---

func get_spawn() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0.0, 0.3, 0.0))


func recover(xf: Transform3D) -> Transform3D:
	var fwd := -xf.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), Vector3(xf.origin.x, maxf(xf.origin.y, 0.0) + 0.8, xf.origin.z))


func update_focus(_pos: Vector3, _vel: Vector3, _dt: float) -> void:
	pass


func describe(pos: Vector3) -> String:
	return "Proving ground"
