extends Node3D
## Pictures of the railways: tracks, crossings, bridges, stations and trains, from the ground and from the car.
##   tools/godot_run.sh 300 res://tests/probes/rail_look.tscn -- --quit=280 --out=/tmp/x --what=level+over+under+station+train+cars
##       [--seed=N --time=13 --weather=rain --which=0]
## `cars` only shows the cars of the trains in a row, without a world.

var out := ""
var session: DriveSession
var world: World
var cam: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	out = Args.text("out", "user://rail")
	cam = Camera3D.new()
	cam.far = 12000.0
	cam.fov = 50.0
	add_child(cam)
	var what := Args.text("what", "level+over+under+station+train").split("+")
	if "cars" in what:
		await _cars()
	var rest := Array(what)
	rest.erase("cars")
	if not rest.is_empty():
		await _world(rest)
	get_tree().quit()


func _shot(name_: String, from: Vector3, to: Vector3) -> void:
	cam.look_at_from_position(from, to)
	cam.make_current()
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [out, name_])
	print("picture ", name_)


func _cars() -> void:
	var root := Node3D.new()
	add_child(root)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = PhysicalSkyMaterial.new()
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 205.0, 0.0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	ground.mesh = plane
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.3, 0.32, 0.28)
	ground.material_override = grey
	root.add_child(ground)
	var kit := BuildingKit.new()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://game/shaders/train.gdshader")
	mat.set_shader_parameter("night", Args.number("night", 0.0))
	for lod in 3:
		var x := 0.0
		for c: Array in [[0, 0], [1, 0], [2, 0], [3, 0], [3, 1], [4, 0], [5, 0], [5, 1], [6, 0], [6, 1]]:
			var d := kit.build_rail_car(c[0], c[1], lod)
			var mi := MeshInstance3D.new()
			mi.mesh = d["solid"]
			mi.material_override = mat
			mi.position = Vector3(x, 0.0, lod * 40.0)
			mi.rotation.y = 0.35
			mi.set_instance_shader_parameter("lamps", Vector2(1.0, 2.0))
			root.add_child(mi)
			x += 11.0
			print("car %s version %d: %d triangles, %s" % [c, lod, int(d["tris"]), str((d["solid"] as ArrayMesh).get_aabb())])
	await _shot("cars_row", Vector3(-22.0, 7.0, -46.0), Vector3(34.0, 0.0, 0.0))
	await _shot("cars_nose", Vector3(-9.0, 2.2, -20.0), Vector3(1.0, 2.0, -6.0))
	await _shot("cars_loco", Vector3(13.0, 3.0, -17.0), Vector3(22.0, 2.0, -4.0))
	await _shot("cars_wagons", Vector3(38.0, 6.5, -26.0), Vector3(58.0, 1.0, 0.0))
	await _shot("cars_flats", Vector3(74.0, 6.5, -24.0), Vector3(90.0, 1.0, 0.0))
	await _shot("cars_far", Vector3(-22.0, 7.0, 34.0), Vector3(34.0, 0.0, 80.0))
	root.queue_free()
	await get_tree().process_frame


func _world(what: Array) -> void:
	session = DriveSession.new()
	get_tree().root.add_child(session)
	var opts := {"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": 0, "own": {"time": Args.number("time", 13.0)}}
	session.start(opts)
	world = session.world
	world.sync_loading = true
	session.hud.hidden_for_photo = true
	if world.atmosphere != null:
		world.atmosphere.set("time_hours", Args.number("time", 13.0))
		world.atmosphere.set("time_speed", 0.0)
	if Args.has("weather") and world.atmosphere.has_method("set_weather"):
		world.atmosphere.call("set_weather", Args.text("weather", "clear"))
	var skip := int(Args.number("which", 0))
	for kind: String in what:
		var spot := _find(kind, skip)
		if spot.is_empty():
			print("none found: ", kind)
			continue
		print(kind, " ", spot)
		var aside := 0.0 if spot.has("platforms") else 70.0 # the car waits out of the picture
		await _go(float(spot["x"]) - float(spot.get("tz", 0.0)) * aside, float(spot["z"]) + float(spot.get("tx", 0.0)) * aside)
		await _pictures(kind, spot)


## Looks through cells round the start for a crossing of one kind, or a station.
func _find(kind: String, skip: int) -> Dictionary:
	var gen := world.gen
	for ring in 9:
		for cj in range(-ring, ring + 1):
			for ci in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring:
					continue
				var cell := gen.get_cell(ci, cj)
				if kind == "station" or kind == "train":
					for f: Dictionary in cell.get("facilities", []):
						if f.has("platforms"):
							skip -= 1
							if skip < 0:
								return f
					continue
				for dir in 4:
					if not gen.has_road(ci, cj, dir):
						continue
					for q: Dictionary in gen.get_road(ci, cj, dir).get("rail_crosses", []):
						if int(q["kind"]) == ["level", "over", "under"].find(kind):
							skip -= 1
							if skip < 0:
								q["road"] = Vector3i(ci, cj, dir)
								return q
	return {}


func _go(x: float, z: float) -> void:
	session.vehicle.place(world.teleport(x, z, Vector3.FORWARD))
	world.settle()
	for i in 40:
		await get_tree().physics_frame
	world.rails.refresh()
	world.settle()
	for i in 20:
		await get_tree().process_frame


func _at(x: float, z: float, up: float) -> Vector3:
	return world.to_local_pos(x, maxf(world.gen.height(x, z), float(world.gen.surface_at(x, z)[6])) + up, z)


func _pictures(kind: String, s: Dictionary) -> void:
	var x: float = s["x"]
	var z: float = s["z"]
	if kind in ["level", "over", "under"]:
		var t := Vector3(s["tx"], 0.0, s["tz"])
		var side := Vector3(-t.z, 0.0, t.x)
		var mid := world.to_local_pos(x, float(s["y"]), z)
		var d := world.gen.get_road((s["road"] as Vector3i).x, (s["road"] as Vector3i).y, (s["road"] as Vector3i).z)
		var r := Rails._along(d["points"], s["at"])
		var road := Vector3(r.x, 0.0, r.y)
		await _shot(kind + "_high", mid + side * 45.0 + t * 45.0 + Vector3.UP * 32.0, mid)
		await _shot(kind + "_drive", _at(x - road.x * 38.0, z - road.z * 38.0, 1.5), mid + Vector3.UP * 1.0)
		await _shot(kind + "_near", _at(x - road.x * 11.0 + t.x * 9.0, z - road.z * 11.0 + t.z * 9.0, 1.7), mid + Vector3.UP * 0.8)
		await _shot(kind + "_along", mid - t * 60.0 + Vector3.UP * 4.0, mid + t * 40.0)
		if kind == "level":
			# Wait for a train, and look again.
			var line: Rails.Line = world.rails.lines.get(s["rail"])
			for c: Rails.Crossing in line.crossings.values() if line != null else []:
				if Vector2(c.x - x, c.z - z).length() < 2.0:
					var wait: Vector2 = world.rails.next_train(c, 700.0)
					print("the next train comes in %.0f s" % wait.x)
					if wait.x < 700.0:
						world.rails.clock += maxf(wait.x - 14.0, 0.0)
						await _seconds(1.0)
						await _shot("level_closed", _at(x - road.x * 24.0, z - road.z * 24.0, 1.5), mid + Vector3.UP * 1.5)
						await _seconds(maxf(world.rails.next_train(c, 700.0).x + 1.0, 0.0))
						await _shot("level_train", _at(x - road.x * 17.0 - t.x * 6.0, z - road.z * 17.0 - t.z * 6.0, 1.7), mid + Vector3.UP * 1.5)
						print("state %d arm %.2f trains %d" % [c.state, c.arm, world.rails.trains.live.size()])
	else:
		var p: Dictionary = s["platforms"][0]
		var o: Dictionary = s["platforms"][1]
		var a := world.to_local_pos(p["x"], float(s["rail_y"]), p["z"])
		var b := world.to_local_pos(o["x"], float(s["rail_y"]), o["z"])
		var mid := (a + b) * 0.5
		var out_ := (a - b).normalized()
		var t := Vector3(-out_.z, 0.0, out_.x)
		await _shot("station_high", mid + out_ * 75.0 + t * 70.0 + Vector3.UP * 42.0, mid)
		await _shot("station_platform", a + t * 42.0 + out_ * 1.2 + Vector3.UP * 2.5, mid - t * 10.0 + Vector3.UP * 1.5)
		await _shot("station_front", mid + out_ * 62.0 + t * 12.0 + Vector3.UP * 3.0, mid + Vector3.UP * 3.0)
		await _shot("station_steps", mid + out_ * 13.0 + t * 27.0 + Vector3.UP * 3.2, mid + out_ * 9.0 + Vector3.UP * 0.6)
		await _shot("station_signs", mid + out_ * 4.4 + t * 37.0 + Vector3.UP * 2.4, mid + out_ * 7.4 + t * 27.0 + Vector3.UP * 2.6)
		await _shot("station_signs_back", mid + out_ * 15.0 + t * 38.0 + Vector3.UP * 2.0, mid + out_ * 7.4 + t * 30.0 + Vector3.UP * 2.6)
		await _shot("station_people", mid - out_ * 6.0 + t * 24.0 + Vector3.UP * 2.6, mid + out_ * 5.0 - t * 4.0 + Vector3.UP * 1.5)
		if kind == "train":
			# When a passenger train calls here.
			for key: Vector3i in world.rails.lines:
				var line: Rails.Line = world.rails.lines[key]
				if line.path.gap(float(s["x"]), float(s["z"])) > 80.0:
					continue
				var at := line.path.nearest(float(p["x"]), float(p["z"]))
				var when: float = line.times.when(0, 1, clampf(at - 60.0, line.times.from, line.times.to))
				var now: float = RailTimes.phase(0, world.rails.clock).y
				world.rails.clock += fposmod(when - now, RailTimes.PERIOD)
				await _seconds(1.0)
				await _shot("train_comes", a + t * 30.0 + out_ * 1.0 + Vector3.UP * 2.5, mid - t * 40.0 + Vector3.UP * 1.5)
				await _shot("train_comes_other", a - t * 30.0 + out_ * 1.0 + Vector3.UP * 2.5, mid + t * 40.0 + Vector3.UP * 1.5)
				await _seconds(12.0)
				await _shot("train_stands", mid + out_ * 30.0 + t * 45.0 + Vector3.UP * 14.0, mid)
				break


func _seconds(s: float) -> void:
	var until: float = world.rails.clock + s
	while world.rails.clock < until:
		await get_tree().process_frame
