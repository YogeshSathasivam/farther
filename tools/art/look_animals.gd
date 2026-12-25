extends Node3D
## Pictures of the animals: one of each from the side, their steps, and a grazing pose.
##   tools/godot_run.sh 60 --windowed --resolution 1600x900 res://tools/art/look_animals.tscn -- --quit=50 --out=/path/prefix


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	sun.shadow_enabled = true
	sun.light_energy = 1.3
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.70)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.62, 0.70, 0.80)
	env.environment.ambient_light_energy = 0.7
	env.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	add_child(env)
	var floor_ := MeshInstance3D.new()
	floor_.mesh = PlaneMesh.new()
	(floor_.mesh as PlaneMesh).size = Vector2(200, 200)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.20, 0.25, 0.11)
	floor_.material_override = fm
	add_child(floor_)
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 28.0
	var animals := Animals.new()
	for kind: String in Animals.SPECIES:
		animals._make_draw(kind)
	add_child(animals)
	animals.set_process(false)
	var row := func(list: Array, name_: String, at: Vector3, to: Vector3) -> void:
		var rows := {}
		for e: Array in list:
			var key := [e[0], e[8] if e.size() > 8 else 0]
			if not rows.has(key):
				rows[key] = PackedFloat32Array()
			var b := Basis(Vector3.UP, deg_to_rad(e[2]))
			var o: Vector3 = e[1]
			rows[key].append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z, e[5], 0.0, e[7], 1.0, e[3], e[4], e[6], 0.0]))
		for kind: String in animals._draws:
			for level in 3:
				var mm: MultiMesh = animals._draws[kind][level]
				var data: PackedFloat32Array = rows.get([kind, level], PackedFloat32Array())
				mm.instance_count = data.size() / 20
				if not data.is_empty():
					mm.buffer = data
				mm.visible_instance_count = mm.instance_count
		cam.global_position = at
		cam.look_at(to)
		for i in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [Args.text("out", "animals"), name_])
	# kind, place, turn, phase, gait, head down, seed, wings folded, level
	await row.call([["cow", Vector3(-4.4, 0, 0), 62.0, 0.0, 0.0, 0.0, 0.13, 0.0], ["horse", Vector3(-1.2, 0, 0), 62.0, 0.0, 0.0, 0.0, 0.06, 0.0], ["sheep", Vector3(1.3, 0, 0.6), 62.0, 0.0, 0.0, 0.0, 0.4, 0.0],
		["stag", Vector3(3.0, 0, 0), 62.0, 0.0, 0.0, 0.0, 0.3, 0.0], ["dog", Vector3(4.6, 0, 1.0), 62.0, 0.0, 0.0, 0.0, 0.2, 0.0], ["bird", Vector3(5.2, 0, 1.6), 62.0, 0.0, 0.0, 0.0, 0.1, 1.0]], "row", Vector3(0.4, 1.7, 13.0), Vector3(0.2, 0.9, 0.0))
	await row.call([["cow", Vector3(-4.4, 0, 0), 75.0, 0.0, 0.0, 1.0, 0.55, 0.0], ["horse", Vector3(-0.6, 0, 0), 75.0, 0.0, 0.0, 1.0, 0.36, 0.0], ["sheep", Vector3(2.0, 0, 0.6), 75.0, 0.0, 0.0, 1.0, 0.1, 0.0],
		["doe", Vector3(4.3, 0, 0), 75.0, 0.0, 0.0, 1.0, 0.3, 0.0]], "graze", Vector3(0.4, 1.7, 13.0), Vector3(0.2, 0.8, 0.0))
	for gait: Array in [["walk", "cow", 1.0], ["trot", "horse", 2.0], ["gallop", "doe", 3.0], ["dogwalk", "dog", 1.0]]:
		var list := []
		var gap := 1.0 if gait[1] == "dog" else 2.7
		for i in 8:
			list.append([gait[1], Vector3((i % 4 - 1.5) * gap, 0.0, -float(i / 4) * gap * 1.0), 90.0, i / 8.0, gait[2], 0.0, 0.3, 0.0])
		await row.call(list, gait[0], Vector3(0.0, gap * 1.3, gap * 4.6), Vector3(0.0, gap * 0.2, -gap * 0.4))
	var list := []
	for i in 8:
		list.append(["bird", Vector3((i % 4 - 1.5) * 1.1, 0.4, -float(i / 4) * 0.9), 140.0, i / 8.0, 1.0, 0.0, 0.1 + 0.1 * i, 0.0])
	await row.call(list, "wings", Vector3(0.0, 1.8, 4.4), Vector3(0.0, 0.5, -0.4))
	await row.call([["cow", Vector3(-3.4, 0, 0), 62.0, 0.0, 0.0, 0.0, 0.13, 0.0, 0], ["cow", Vector3(0.0, 0, 0), 62.0, 0.0, 0.0, 0.0, 0.13, 0.0, 1], ["cow", Vector3(3.4, 0, 0), 62.0, 0.0, 0.0, 0.0, 0.13, 0.0, 2]], "levels", Vector3(0.4, 1.7, 11.0), Vector3(0.2, 0.9, 0.0))
	get_tree().quit()
