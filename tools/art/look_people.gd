extends Node3D
## Pictures of the people without the rest of the game.
##   tools/godot_run.sh 60 --windowed --resolution 1600x900 res://tools/art/look_people.tscn -- --out=/path/prefix [--shot=line|faces|walk|levels] [--clip=1] [--over=0] [--names=a,b] [--light=day|night|dull] [--wet=1]

const VIEW := preload("res://tools/art/view_car.gd")

var crowd: PeopleCrowd
var ids: Array[int] = []
var cam := Camera3D.new()


func _ready() -> void:
	_run.call_deferred()


func _light() -> void:
	match Args.text("light", "studio"):
		"studio":
			VIEW.studio(self)
			return
		var kind:
			var env := Environment.new()
			var sky := Sky.new()
			var mat := ProceduralSkyMaterial.new()
			sky.sky_material = mat
			env.sky = sky
			env.background_mode = Environment.BG_SKY
			env.tonemap_mode = Environment.TONE_MAPPER_AGX
			env.ssao_enabled = true
			var we := WorldEnvironment.new()
			we.environment = env
			add_child(we)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-42.0, -150.0, 0.0)
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 40.0
			sun.light_color = Color(1.0, 0.95, 0.87)
			sun.light_energy = 2.0
			if kind == "dull":
				sun.light_energy = 0.25
			if kind == "night":
				env.background_energy_multiplier = 0.02
				sun.light_energy = 0.0
				var lamp := SpotLight3D.new()
				lamp.position = Vector3(-0.6, 0.65, -9.0)
				lamp.rotation_degrees = Vector3(-1.0, 180.0, 0.0)
				lamp.spot_range = 60.0
				lamp.spot_angle = 26.0
				lamp.light_energy = 30.0
				lamp.shadow_enabled = true
				add_child(lamp)
			add_child(sun)
			var ground := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(200.0, 200.0)
			ground.mesh = plane
			var gm := StandardMaterial3D.new()
			gm.albedo_color = Color(0.28, 0.28, 0.27)
			gm.roughness = 0.9
			ground.material_override = gm
			add_child(ground)


func _put(who: int, x: float, z: float, yaw: float, seed_: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var id := crowd.sim.add(who, x, 0.0, z, deg_to_rad(yaw), 1.0, crowd.colours(who, rng), seed_)
	ids.append(id)
	crowd.sim.set_props(id, int(Args.number("props", 0)))
	return id


func _snap(name: String) -> void:
	for i in 5:
		crowd.sim.draw(0.0, cam.global_position, 0.0, 0.0)
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [Args.text("out", "people"), name])


func _run() -> void:
	_light()
	add_child(cam)
	cam.make_current()
	cam.near = 0.05
	crowd = PeopleCrowd.new(get_world_3d().scenario)
	var sim := crowd.sim
	sim.set_wet(Args.number("wet", 0.0))
	var names := Array(crowd.cast.names) if not Args.has("names") else Array(Args.text("names", "").split(","))
	var clip := int(Args.number("clip", PeopleCrowd.Clip.STAND))
	var over := int(Args.number("over", 0))
	var n := names.size()
	match Args.text("shot", "line"):
		"line":
			for i in n:
				var id := _put(crowd.model(names[i]), (i - (n - 1) * 0.5) * 0.85, 0.0, 0.0, 10 + i)
				sim.play(id, clip, 0.0)
				sim.overlay(id, 0, over, 0.0)
				sim.set_clip_time(id, Args.number("at", 0.2))
			var d := 0.85 * n / 1.05 / tan(deg_to_rad(16.0)) * 0.5
			cam.fov = 32.0 * 9.0 / 16.0
			d = 0.85 * n * 0.5 / (tan(deg_to_rad(16.0 * 9.0 / 16.0)) * 1.6)
			d = maxf(d, 6.4)
			sim.draw(0.05, Vector3.ZERO, 0.0, 0.0)
			for v: Array in [["front", 0.0], ["back", 180.0], ["side", 70.0]]:
				for i in n:
					var x := (i - (n - 1) * 0.5) * 0.85
					sim.place(ids[i], x, 0.0, 0.0, deg_to_rad(v[1]))
				cam.position = Vector3(0.0, 1.15, -d)
				cam.look_at(Vector3(0.0, 0.92, 0.0))
				sim.set_reach(100.0, 101.0, 102.0, 300.0)
				await _snap(v[0])
		"faces":
			for i in n:
				var id := _put(crowd.model(names[i]), i * 3.0, 0.0, 0.0, 10 + i)
				sim.play(id, PeopleCrowd.Clip.STAND, 0.0)
			sim.set_reach(100.0, 101.0, 102.0, 300.0)
			cam.fov = 17.0
			sim.draw(0.05, Vector3.ZERO, 0.0, 0.0)
			for i in n:
				var head := sim.get_joint(ids[i], 5) + Vector3(i * 3.0, 0.06, 0.0)
				for v: Array in [["front", Vector3(0.0, 0.03, -1.45)], ["three", Vector3(-1.0, 0.03, -1.05)]]:
					cam.position = head + (v[1] as Vector3)
					cam.look_at(head + Vector3(0.0, 0.0, -0.03))
					await _snap("%s_%s" % [names[i], v[0]])
		"bust":
			for i in n:
				var id := _put(crowd.model(names[i]), i * 3.0, 0.0, 0.0, 10 + i)
				sim.play(id, clip, 0.0)
				sim.overlay(id, 0, over, 0.0)
				sim.set_clip_time(id, Args.number("at", 0.2))
			sim.set_reach(100.0, 101.0, 102.0, 300.0)
			cam.fov = 26.0
			sim.draw(0.05, Vector3.ZERO, 0.0, 0.0)
			for i in n:
				cam.position = Vector3(i * 3.0 - 1.1, 1.55, -2.6)
				cam.look_at(Vector3(i * 3.0, 1.2, 0.0))
				await _snap("%s_bust" % names[i])
		"walk": # one person, eight moments of a step side by side
			var steps := 8
			var who := crowd.model(names[0])
			for i in steps:
				var id := _put(who, (i - 3.5) * 0.95, 0.0, Args.number("turn", 90.0), 5)
				sim.play(id, clip, 0.0)
				sim.overlay(id, 0, over, 0.0)
				sim.set_clip_time(id, float(i) / steps)
			sim.set_reach(100.0, 101.0, 102.0, 300.0)
			cam.fov = 18.0
			cam.position = Vector3(0.0, 1.0, -14.5)
			cam.look_at(Vector3(0.0, 0.95, 0.0))
			await _snap("walk")
		"levels":
			for i in 4:
				for j in mini(n, 3):
					var id := _put(crowd.model(names[j]), (i * 3 + j - 5.5) * 0.7, 0.0, 0.0, 10 + j)
					sim.play(id, clip, 0.0)
					sim.set_clip_time(id, 0.2)
			cam.fov = 18.0
			cam.position = Vector3(0.0, 1.0, -14.5)
			cam.look_at(Vector3(0.0, 0.95, 0.0))
			for i in 4:
				sim.set_reach(100.0 if i == 0 else 0.0, 100.0 if i <= 1 else 0.0, 100.0 if i <= 2 else 0.0, 300.0)
				await _snap("level%d" % i)
	get_tree().quit(0)
