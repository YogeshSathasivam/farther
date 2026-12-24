extends Node
## Takes studio pictures of a vehicle model from several sides.
##   tools/godot_run.sh 120 --windowed --resolution 1280x720 res://tools/view_vehicle.tscn -- --vehicle=coupe
## Pictures go to tests/output/car_<name>_<view>.png

const VIEWS := {
	"a_front34": [Vector3(-3.3, 1.45, -4.6), 0.55, 34.0],
	"b_rear34": [Vector3(3.6, 1.6, 4.6), 0.55, 34.0],
	"c_side": [Vector3(-7.5, 1.0, 0.0), 0.6, 30.0],
	"d_front": [Vector3(0.0, 1.0, -7.0), 0.6, 24.0],
	"e_rear": [Vector3(0.0, 1.0, 7.0), 0.6, 24.0],
	"f_top": [Vector3(-0.01, 8.5, 0.6), 0.5, 34.0],
	"g_low": [Vector3(-2.6, 0.45, -4.0), 0.55, 30.0],
}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var id := Args.text("vehicle", "hatchback")
	var spec: Dictionary = VehicleSpecs.SPECS[id]
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.2, 0.36, 0.62)
	sm.sky_horizon_color = Color(0.62, 0.7, 0.78)
	sm.ground_bottom_color = Color(0.16, 0.16, 0.15)
	sm.ground_horizon_color = Color(0.5, 0.52, 0.52)
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssr_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -128.0, 0.0)
	sun.light_energy = 2.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.22, 0.22, 0.22)
	gm.roughness = 0.8
	ground.material_override = gm
	add_child(ground)
	var visual := VehicleVisual.new()
	visual.spec = spec
	add_child(visual)
	VehicleModel.build(visual, "res://assets/vehicles/%s.glb" % id, spec["paint"])
	if Args.has("lights"):
		visual.head_material.emission_energy_multiplier = 6.0
		visual.tail_material.emission_energy_multiplier = 5.0
	for i in 2:
		visual.wheel_nodes[i].rotation.y = deg_to_rad(float(Args.number("steer", -14.0)))
	var cam := Camera3D.new()
	cam.near = 0.06
	add_child(cam)
	cam.make_current()
	var scale := maxf(1.0, float(spec["length"]) / 4.6)
	var views := VIEWS.duplicate()
	var seat: Vector3 = spec["seat"]
	for key: String in views:
		var v: Array = views[key]
		cam.position = (v[0] as Vector3) * scale
		cam.fov = v[2]
		cam.look_at(Vector3(0.0, float(v[1]) * scale, 0.0))
		await _shot("car_%s_%s" % [id, key])
	cam.fov = 72.0
	cam.position = seat
	cam.rotation = Vector3.ZERO
	await _shot("car_%s_h_cockpit" % id)
	cam.rotation_degrees = Vector3(-22.0, 0.0, 0.0)
	await _shot("car_%s_i_dash" % id)
	cam.rotation_degrees = Vector3(-8.0, -62.0, 0.0)
	await _shot("car_%s_j_right" % id)
	cam.fov = 55.0
	cam.position = Vector3(float(spec["width"]) * 0.5 + 1.0, seat.y + 0.25, seat.z - 0.5)
	cam.look_at(Vector3(0.0, seat.y - 0.2, seat.z))
	await _shot("car_%s_k_inside" % id)
	get_tree().quit(0)


func _shot(shot_name: String) -> void:
	for i in 6:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tests/output/%s.png" % shot_name)
