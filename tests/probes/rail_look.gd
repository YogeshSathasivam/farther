extends Node3D
## Pictures of the railways: tracks, crossings, bridges, stations and trains, from the ground and from the car.
##   tools/godot_run.sh 300 res://tests/probes/rail_look.tscn -- --quit=280 --out=/tmp/x --what=level+over+under+motorway+mouth+station+park+train+cars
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
				if kind == "mouth":
					for l: Dictionary in cell.get("rails", []):
						var tunnel: PackedByteArray = l["tunnel"]
						var pts: PackedFloat64Array = l["points"]
						var wide := pts.size() / tunnel.size()
						for i in range(2, tunnel.size() - 2):
							if tunnel[i] != tunnel[i - 1]:
								skip -= 1
								if skip < 0:
									# t points out of the hill.
									var t := Vector2(pts[(i + 1) * wide] - pts[(i - 1) * wide], pts[(i + 1) * wide + wide - 1] - pts[(i - 1) * wide + wide - 1]).normalized() * (-1.0 if tunnel[i] else 1.0)
									return {"x": pts[i * wide], "z": pts[i * wide + wide - 1], "tx": t.x, "tz": t.y}
					continue
				if kind == "park":
					for l: Dictionary in cell.get("lots", []):
						if int(l["use"]) == LotUse.CAR_PARK:
							skip -= 1
							if skip < 0:
								return l
					continue
				for dir: int in cell["roads"]:
					if (int(gen.get_road(ci, cj, dir)["kind"]) == 2) != (kind == "motorway"):
						continue
					for q: Dictionary in gen.get_road(ci, cj, dir).get("rail_crosses", []):
						if int(q["kind"]) == maxi(["level", "over", "under"].find("over" if kind in ["motorway", "traffic_over"] else kind), 0):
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
	if kind == "park":
		var c := _at(x, z, 0.0)
		await _shot("park", c + Vector3(45.0, 28.0, 45.0), c)
		return
	if kind == "mouth":
		var t := Vector3(s["tx"], 0.0, s["tz"])
		var c := _at(x + t.x * 20.0, z + t.z * 20.0, 0.0)
		await _shot("mouth", c + t * 25.0 + Vector3.UP * 3.0, c - t * 20.0 + Vector3.UP * 3.0)
		await _shot("mouth_high", c + t * 45.0 + Vector3(-t.z, 0.0, t.x) * 40.0 + Vector3.UP * 30.0, c - t * 20.0)
		return
	if kind.begins_with("traffic"):
		await _traffic_pictures(kind, s)
		return
	if kind == "driver" or kind == "goods":
		await _crossing_pictures(kind, s)
		return
	if kind in ["level", "over", "under", "motorway"]:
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
		await _shot("station_rank", mid + out_ * 52.0 - t * 45.0 + Vector3.UP * 9.0, mid + out_ * 30.0)
		await _shot("station_rank_other", mid + out_ * 52.0 + t * 55.0 + Vector3.UP * 9.0, mid + out_ * 30.0 + t * 10.0)
		await _shot("station_back", mid + out_ * 9.0 - t * 20.0 + Vector3.UP * 2.6, mid + out_ * 14.0 + Vector3.UP * 2.0)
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


## Cars of the traffic right on the rails, or on the bridge over them: do their wheels stand on the road?
func _traffic_pictures(kind: String, s: Dictionary) -> void:
	Traffic.apply_preset("rush_hour")
	var x: float = s["x"]
	var z: float = s["z"]
	var t := Vector3(s["tx"], 0.0, s["tz"])
	var road_id: Vector3i = s["road"]
	var r := Rails._along(world.gen.get_road(road_id.x, road_id.y, road_id.z)["points"], s["at"])
	var road := Vector3(r.x, 0.0, r.y)
	# The player's car waits in the field: a jump would put it on the road.
	var field := Vector2(x + t.x * 45.0 - t.z * 25.0, z + t.z * 45.0 + t.x * 25.0)
	session.vehicle.place(Transform3D(Basis.IDENTITY, world.to_local_pos(field.x, world.gen.height(field.x, field.y) + 0.8, field.y)))
	session.vehicle.in_handbrake = 1.0
	var got := 0
	var seen := {}
	for i in 60 * 120:
		await get_tree().process_frame
		var mid: Vector3 = world.to_local_pos(x, world.gen.surface_at(x, z)[0], z)
		for car: TrafficCar in world.traffic.get("cars"):
			var to: Vector3 = car.global_position - mid
			to.y = 0.0
			if to.length() < 3.5 and not seen.has(car.get_instance_id()):
				seen[car.get_instance_id()] = true
				got += 1
				var at := car.global_position
				cam.look_at_from_position(at + t * 7.0 - road * 3.0 + Vector3.UP * 1.1, at + Vector3.UP * 0.4)
				cam.make_current()
				await RenderingServer.frame_post_draw
				if got == 1:
					await RenderingServer.frame_post_draw # the first is still seen by the camera before
				get_viewport().get_texture().get_image().save_png("%s_%s_%d.png" % [out, kind, got])
				print("picture %s %d: %s at %.1f m/s, %s from the middle" % [kind, got, car.spec_id, car.speed, to])
				break
		if got >= 4:
			return


## A crossing that closes, from the driver's seat, or a goods train that goes over it, from beside the road.
func _crossing_pictures(kind: String, s: Dictionary) -> void:
	var x: float = s["x"]
	var z: float = s["z"]
	var t := Vector3(s["tx"], 0.0, s["tz"])
	var road_id: Vector3i = s["road"]
	var r := Rails._along(world.gen.get_road(road_id.x, road_id.y, road_id.z)["points"], s["at"])
	var road := Vector3(r.x, 0.0, r.y)
	var c: Rails.Crossing = null
	for one: Rails.Crossing in world.rails._roads.get(road_id, []):
		if Vector2(one.x - x, one.z - z).length() < 2.0:
			c = one
	if c == null:
		print("the crossing is not there")
		return
	if kind == "driver":
		var right := Vector3(-road.z, 0.0, road.x) * RoadCursor.side * c.half_width * 0.5
		session.vehicle.place(world.teleport(x - road.x * 20.0 + right.x, z - road.z * 20.0 + right.z, road))
		session.vehicle.in_handbrake = 1.0
		world.settle()
		while world.rails.next_train(c, 720.0).x < 27.0: # one is here already
			world.rails.clock += 20.0
		world.rails.clock += maxf(world.rails.next_train(c, 720.0).x - 26.0, 0.0)
		session.rig.camera.make_current()
		for mode: int in [3, 0]:
			session.rig.preview(mode, 0.0)
			await _seconds(4.0)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_driver_%d.png" % [out, mode])
			print("picture driver, state %d arm %.2f" % [c.state, c.arm])
		return
	var line: Rails.Line = world.rails.lines[c.line]
	world.rails.clock += fposmod(line.times.when(RailTimes.FREIGHT, 1, clampf(c.rail_s - 30.0, line.times.from + 1.0, line.times.to - 1.0)) - RailTimes.phase(RailTimes.FREIGHT, world.rails.clock).y, RailTimes.PERIOD)
	await _seconds(2.0)
	var mid := world.to_local_pos(x, float(s["y"]), z)
	await _shot("goods_road", _at(x - road.x * 26.0 + t.x * 14.0, z - road.z * 26.0 + t.z * 14.0, 1.8), mid + Vector3.UP * 2.0)
	await _shot("goods_wide", mid - road * 70.0 + t * 60.0 + Vector3.UP * 16.0, mid)


func _seconds(s: float) -> void:
	var until: float = world.rails.clock + s
	while world.rails.clock < until:
		await get_tree().process_frame
