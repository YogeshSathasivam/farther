class_name Mirrors
extends Node3D
## The live picture in the driving mirrors: one small camera at the back of the car, looking
## behind it. It only works while someone is looking from the driver's seat.

static var live := false # a mirror is being drawn; paint reflections then take the other frames
const SPAN := Vector2(0.55, 0.17)

var visual: VehicleVisual
var _view: SubViewport
var _cam: Camera3D
var _mat: ShaderMaterial
var _turn := 0
var _drawn := false # the picture has been drawn at least once


func setup(v: VehicleVisual, glass: ShaderMaterial) -> void:
	visual = v
	_mat = glass
	process_priority = 50 # after the camera has moved, or the eye would still be where the car was a frame ago
	_find_middles()
	_view = SubViewport.new()
	_view.size = Vector2i(660, 204)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.use_hdr_2d = true
	_view.positional_shadow_atlas_size = 0
	_view.mesh_lod_threshold = 8.0
	add_child(_view)
	_cam = Camera3D.new()
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # placed every frame where the car is drawn
	_cam.keep_aspect = Camera3D.KEEP_WIDTH
	_cam.fov = rad_to_deg(atan(SPAN.x)) * 2.0
	_cam.near = 0.1
	_cam.far = 420.0
	# Without its own it would take the world's, which adapts to the dark, and so would the view that shows the mirror:
	# the picture would be brightened twice, and the night behind would look like day.
	_cam.attributes = CameraAttributesPractical.new()
	_cam.cull_mask = 0xFFFFF & ~(1 << (Scatter.SMALL_LAYER - 1)) # no blades of grass
	_view.add_child(_cam)
	_mat.set_shader_parameter("rear", _view.get_texture())
	_mat.set_shader_parameter("span", SPAN)


## The middle of each piece of mirror glass, so the picture sits squarely in it.
func _find_middles() -> void:
	var sum := {"middle_left": [Vector3.ZERO, 0], "middle_right": [Vector3.ZERO, 0], "middle_inside": [Vector3.ZERO, 0]}
	for m: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			if m.get_active_material(s) != _mat:
				continue
			for p: Vector3 in m.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var k := "middle_inside" if absf(p.x) <= 0.55 else ("middle_left" if p.x < 0.0 else "middle_right")
				sum[k][0] += p
				sum[k][1] += 1
	for k: String in sum:
		_mat.set_shader_parameter(k, sum[k][0] / maxf(1.0, sum[k][1]))


func _exit_tree() -> void:
	live = false


func _process(_dt: float) -> void:
	var eye := get_viewport().get_camera_3d()
	var on: bool = Settings.v("graphics/mirrors") and eye != null and visual.is_inside_tree() \
		and eye.global_position.distance_squared_to(visual.get_global_transform_interpolated() * (visual.spec["seat"] as Vector3)) < 0.5
	_mat.set_shader_parameter("live", 1.0 if on and _drawn else 0.0)
	live = on
	if not on:
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_view.world_3d = get_world_3d()
	# Every other frame is plenty for a picture this small, and halves the cost.
	if Engine.get_process_frames() % 2 == 0:
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_drawn = true
	if _turn == 0:
		_match_air()
	_turn = (_turn + 1) % 20
	var car := visual.get_global_transform_interpolated()
	var at := Vector3(0.0, float(visual.spec["height"]) * 0.62, float(visual.spec["length"]) * 0.5 + 0.05)
	_cam.global_transform = car * Transform3D(Basis(Vector3.UP, PI), at)


## The same sky and fog as the main view, without the costly effects nobody could see this small.
func _match_air() -> void:
	var main := get_world_3d().environment
	if main == null:
		return
	var e: Environment = main.duplicate()
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.ssao_enabled = false
	e.ssil_enabled = false
	e.ssr_enabled = false
	e.sdfgi_enabled = false
	e.volumetric_fog_enabled = false
	e.glow_enabled = false
	e.adjustment_enabled = false
	_cam.environment = e
