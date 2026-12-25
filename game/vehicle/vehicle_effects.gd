class_name VehicleEffects
extends Node3D
## What the player's vehicle leaves behind and throws up: skid marks and wheel
## tracks, dust, spray, snow and tyre smoke, and dirt that builds up on the paint.

const QUADS := 1400
const STEP := 0.3 # metres between track points

var world: Node3D
var vehicle: Vehicle
var visual: VehicleVisual
var dirt := 0.0
var marks_laid := 0

var _marks := MeshInstance3D.new()
var _mesh := ArrayMesh.new()
var _verts := PackedVector3Array()
var _cols := PackedColorArray()
var _normals := PackedVector3Array()
var _next := 0
var _fresh := 0 # the first quad that is not in the drawn mesh yet
var _tip := MeshInstance3D.new() # the newest piece of each track, up to the tyre
var _tip_mesh := ImmediateMesh.new()
var _snowy := false # there may be tracks in snow
var _open: Array[Array] = [] # per wheel: colour, strength now
var _changed := false
var _upload := 0.0
var _last_l: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _last_r: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _last_a := [0.0, 0.0, 0.0, 0.0]
var _laying := [false, false, false, false]
var _emitters: Array[GPUParticles3D] = []
var _puff_mat: Array[ParticleProcessMaterial] = []
static var _puff_draw: QuadMesh


func _ready() -> void:
	top_level = true
	_verts.resize(QUADS * 6)
	_cols.resize(QUADS * 6)
	_normals.resize(QUADS * 6)
	_normals.fill(Vector3.UP)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.render_priority = 1
	_marks.mesh = _mesh
	_marks.material_override = m
	_marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marks.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_marks.extra_cull_margin = 16000.0
	add_child(_marks)
	_tip.mesh = _tip_mesh
	_tip.material_override = m
	_tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tip.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_tip.extra_cull_margin = 16000.0
	add_child(_tip)


static func _draw_pass() -> QuadMesh:
	if _puff_draw != null:
		return _puff_draw
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = tex
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.2
	_puff_draw = QuadMesh.new()
	_puff_draw.size = Vector2(1.6, 1.6)
	_puff_draw.material = m
	return _puff_draw


func attach(v: Vehicle, vis: VehicleVisual) -> void:
	vehicle = v
	visual = vis
	for list: Array in [_last_l, _last_r, _last_a, _laying]:
		list.resize(v.wheel_count)
	_laying.fill(false)
	_open.resize(v.wheel_count)
	for i in v.wheel_count:
		_open[i] = [Color.WHITE, 0.0]
	_emitters.clear()
	_puff_mat.clear()
	dirt = 0.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.12, Color(1, 1, 1, 1.0))
	fade.set_color(2, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	# One at each rear wheel, which is where most of it comes from.
	for i: int in [v.wheel_count - 2, v.wheel_count - 1]:
		var p := GPUParticles3D.new()
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.12
		pm.direction = Vector3(0.0, 0.6, 1.0)
		pm.spread = 28.0
		pm.initial_velocity_min = 0.8
		pm.initial_velocity_max = 2.6
		pm.gravity = Vector3(0.0, -0.25, 0.0)
		pm.damping_min = 0.6
		pm.damping_max = 1.2
		pm.scale_min = 0.9
		pm.scale_max = 1.9
		pm.scale_curve = grow_tex
		pm.color_ramp = ramp
		pm.inherit_velocity_ratio = 0.25
		p.process_material = pm
		p.draw_pass_1 = _draw_pass()
		p.amount = 70
		p.lifetime = 1.7
		p.local_coords = false
		p.amount_ratio = 0.0
		p.emitting = true
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 30, 80))
		v.add_child(p)
		var b := i * 6
		p.position = Vector3(v.ray_setup[b], 0.08, v.ray_setup[b + 2] + v.ray_setup[b + 5] * 0.5) # where the tyre leaves the road
		_emitters.append(p)
		_puff_mat.append(pm)


func shift(delta: Vector3) -> void:
	_marks.position += delta
	for i in _last_l.size():
		_last_l[i] += delta
		_last_r[i] += delta
	for p in _emitters:
		if is_instance_valid(p):
			p.restart()


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color, alpha0: float, alpha1: float) -> void:
	var o := _next * 6
	_next = (_next + 1) % QUADS
	var base := _marks.position
	_verts[o] = a - base
	_verts[o + 1] = b - base
	_verts[o + 2] = c - base
	_verts[o + 3] = b - base
	_verts[o + 4] = d - base
	_verts[o + 5] = c - base
	var c0 := Color(colour, alpha0)
	var c1 := Color(colour, alpha1)
	_cols[o] = c0
	_cols[o + 1] = c0
	_cols[o + 2] = c1
	_cols[o + 3] = c0
	_cols[o + 4] = c1
	_cols[o + 5] = c1
	_changed = true
	marks_laid += 1


## Tracks in snow go with the snow.
func _melt() -> void:
	for i in _cols.size():
		if _cols[i].b > 0.6:
			_cols[i].a = 0.0
	_changed = true


func _physics_process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var wet := float(vehicle.wetness)
	var snow := float(vehicle.snow_cover)
	var speed := vehicle.linear_velocity.length()
	var side := vehicle.global_transform.basis.x
	var narrow := float(vehicle.spec["wheel_width"]) * 0.5
	if snow > 0.4:
		_snowy = true
	elif _snowy and snow < 0.3:
		_snowy = false
		_melt()
	var loose_share := 0.0
	var puff := [0.0, 0.0]
	var puff_colour := [Color.WHITE, Color.WHITE]
	for i in vehicle.wheel_count:
		var c := i * 10
		if vehicle.contacts[c] < 0.5 or speed < 0.6:
			_laying[i] = false
			continue
		var surf: int = vehicle.wheel_surface[i]
		var slip := vehicle.wheel_value(i, 5)
		var alpha := 0.0
		var colour := Color(0.02, 0.02, 0.02)
		var hard := surf == 0 or surf == 6
		if snow > 0.4:
			alpha = 0.42
			colour = Color(0.5, 0.56, 0.66)
		elif hard:
			alpha = clampf((slip - 2.2) / 5.0, 0.0, 1.0) * 0.8 * (1.0 - 0.75 * wet)
		elif surf == 2:
			alpha = 0.22 + 0.4 * clampf(slip / 6.0, 0.0, 1.0)
			colour = Color(0.13, 0.15, 0.06)
		elif surf != 7:
			alpha = 0.16 + 0.4 * clampf(slip / 6.0, 0.0, 1.0)
			colour = Color(0.17, 0.13, 0.09)
			loose_share += 1.0 / vehicle.wheel_count
		# What flies up from the rear wheels.
		if i >= vehicle.wheel_count - 2:
			var k := i % 2
			if snow > 0.4:
				puff[k] = clampf(speed / 22.0, 0.0, 0.7) + clampf(slip / 8.0, 0.0, 0.5)
				puff_colour[k] = Color(0.95, 0.96, 1.0, 0.4)
			elif hard and wet > 0.3:
				puff[k] = clampf((speed - 6.0) / 22.0, 0.0, 1.0) * wet
				puff_colour[k] = Color(0.82, 0.85, 0.88, 0.2)
			elif hard:
				puff[k] = clampf((slip - 4.5) / 6.0, 0.0, 1.0)
				puff_colour[k] = Color(0.86, 0.86, 0.86, 0.3)
			elif surf == 1 or surf == 3 or surf == 4:
				puff[k] = (clampf(speed / 24.0, 0.0, 0.7) + clampf(slip / 7.0, 0.0, 0.5)) * (1.0 - 0.85 * wet)
				puff_colour[k] = Color(0.66, 0.58, 0.45, 0.34) if surf != 4 else Color(0.8, 0.72, 0.55, 0.34)
			elif surf == 2:
				puff[k] = clampf((slip - 3.0) / 8.0, 0.0, 0.5) * (1.0 - 0.85 * wet)
				puff_colour[k] = Color(0.45, 0.4, 0.3, 0.25)
		if alpha < 0.03:
			_laying[i] = false
			continue
		var pos := Vector3(vehicle.contacts[c + 2], vehicle.contacts[c + 3], vehicle.contacts[c + 4])
		var normal := Vector3(vehicle.contacts[c + 5], vehicle.contacts[c + 6], vehicle.contacts[c + 7])
		pos += normal * 0.03
		var half := narrow * (2.1 if bool(vehicle.axles[i / 2].get("dual", false)) else 1.0)
		var l := pos - side * half
		var r := pos + side * half
		if not _laying[i]:
			_laying[i] = true
			_last_l[i] = l
			_last_r[i] = r
			_last_a[i] = 0.0
			continue
		_open[i] = [colour, alpha]
		var moved := ((l + r) * 0.5).distance_to((_last_l[i] + _last_r[i]) * 0.5)
		if moved >= STEP:
			if moved < 4.0:
				_quad(_last_l[i], _last_r[i], l, r, colour, _last_a[i], alpha)
			_last_l[i] = l
			_last_r[i] = r
			_last_a[i] = alpha
	for k in _emitters.size():
		if is_instance_valid(_emitters[k]):
			_emitters[k].amount_ratio = clampf(float(puff[k]), 0.0, 1.0)
			_puff_mat[k].color = puff_colour[k]

	# Dirt gathers on loose and wet ground and washes off in the rain.
	var rain := 0.0
	if "atmosphere" in world and world.atmosphere != null:
		rain = float(world.atmosphere.rain)
	dirt = clampf(dirt + loose_share * speed * dt * 0.0011 * (1.0 + wet) - rain * dt * 0.02, 0.0, 1.0)
	if visual != null and is_instance_valid(visual):
		visual.set_grime(dirt, wet)
		visual.set_rain(rain * (1.0 - float(world.space_at(visual.global_position))) if world.has_method("space_at") else rain)


func _process(dt: float) -> void:
	_upload -= dt
	if _changed and _upload <= 0.0:
		_changed = false
		_fresh = _next
		_upload = 0.06
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _verts
		arrays[Mesh.ARRAY_COLOR] = _cols
		arrays[Mesh.ARRAY_NORMAL] = _normals
		_mesh.clear_surfaces()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_draw_tips()


## The mesh of the tracks is renewed only now and then, so what was laid since is drawn by itself, on to the tyres
## as they are drawn in this very frame.
func _draw_tips() -> void:
	_tip_mesh.clear_surfaces()
	if vehicle == null or not is_instance_valid(vehicle) or (_fresh == _next and not _laying.has(true)):
		return
	var base := _marks.position
	_tip.position = base
	var begun := false
	var k := _fresh
	while k != _next:
		if not begun:
			begun = true
			_tip_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			_tip_mesh.surface_set_normal(Vector3.UP)
		for o in range(k * 6, k * 6 + 6):
			_tip_mesh.surface_set_color(_cols[o])
			_tip_mesh.surface_add_vertex(_verts[o])
		k = (k + 1) % QUADS
	var car := vehicle.get_global_transform_interpolated()
	var narrow := float(vehicle.spec["wheel_width"]) * 0.5
	for i in vehicle.wheel_count:
		if not _laying[i]:
			continue
		var foot := car * (vehicle.wheel_local_position(i) - Vector3(0.0, vehicle.ray_setup[i * 6 + 5] - 0.03, 0.0))
		var from: Vector3 = (_last_l[i] + _last_r[i]) * 0.5
		var on := foot - from
		if on.length() > 4.0 or on.dot(vehicle.linear_velocity) <= 0.0:
			continue # the drawn car has not come as far as the track yet
		if not begun:
			begun = true
			_tip_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			_tip_mesh.surface_set_normal(Vector3.UP)
		var side := car.basis.x * narrow * (2.1 if bool(vehicle.axles[i / 2].get("dual", false)) else 1.0)
		var c0 := Color(_open[i][0], _last_a[i])
		var c1 := Color(_open[i][0], _open[i][1])
		var l0 := _last_l[i] - base
		var r0 := _last_r[i] - base
		for p: Array in [[l0, c0], [r0, c0], [foot - side - base, c1], [r0, c0], [foot + side - base, c1], [foot - side - base, c1]]:
			_tip_mesh.surface_set_color(p[1])
			_tip_mesh.surface_add_vertex(p[0])
	if begun:
		_tip_mesh.surface_end()
