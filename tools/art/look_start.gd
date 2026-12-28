extends Node
## Counts who is to be seen from the first frame of a drive into a town, with autodrive on.
##   tools/godot_run.sh 150 --windowed --resolution 960x540 res://tools/art/look_start.tscn -- --quit=140 --start=7 [--x=0 --z=0 for a town elsewhere] [--no-curtain: without the loading screen] [--slow=80: ms wasted in every frame] [--out=/path/prefix]

func _ready() -> void:
	_run.call_deferred()


func _process(_dt: float) -> void:
	if Args.has("slow"):
		OS.delay_msec(int(Args.number("slow", 80)))


func _run() -> void:
	await get_tree().process_frame
	var opts := {"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": int(Args.number("start", 7)), "time": Args.number("time", 15.0), "weather": "fair", "season": "summer", "x": Args.number("x", 0.0), "z": Args.number("z", 0.0)}
	var session := DriveSession.new()
	session.process_mode = Node.PROCESS_MODE_PAUSABLE
	get_tree().root.add_child(session)
	var began := Time.get_ticks_msec()
	if Args.has("no-curtain"):
		session.start(opts)
	else:
		await session.start_slowly(opts)
		session.driver.active = false
		var gate := ReadyGate.new()
		await gate.wait(session, func(_share: float, _what: String) -> void: pass)
		print("start: ready after %.1f s, missing %s" % [(Time.get_ticks_msec() - began) / 1000.0, gate.missing])
	var world: World = session.world
	world.atmosphere.set("dynamic_weather", false)
	session.hud.hidden_for_photo = true
	session.driver.active = true
	session.driver.autodrive_on = true
	session.driver.apply_settings()
	var people := world.people as People
	var clock := 0.0
	var frames := 0
	var from := Time.get_ticks_msec()
	for at: float in [0.0, 5.0, 10.0, 15.0, 20.0, 30.0]:
		while clock < at:
			await get_tree().physics_frame
			clock += get_physics_process_delta_time()
			frames = Engine.get_process_frames()
		await RenderingServer.frame_post_draw
		_count(world, people, session, at, from, frames)
		get_viewport().get_texture().get_image().save_png("%s_%02d.png" % [Args.text("out", "start"), int(at)])
	get_tree().quit()


func _count(world: World, people: People, session: DriveSession, at: float, from: int, _frames: int) -> void:
	var cam := get_viewport().get_camera_3d()
	var seen := [0, 0, 0]
	var close := 0
	for id: int in people.folk:
		var who: Person = people.folk[id]
		var where := who.place()
		var p := world.to_local_pos(where[0], where[1] + 1.0, where[2])
		var d := p.distance_to(cam.global_position)
		if who.shown > 0.5 and cam.is_position_in_frustum(p):
			seen[0] += int(d < 60.0)
			seen[1] += int(d < 120.0)
			seen[2] += int(d < 220.0)
		elif who.shown <= 0.5 and cam.is_position_in_frustum(p) and d < 60.0:
			close += 1
	var cars := 0
	for c: Variant in (world.traffic as Traffic).cars:
		if c is Node3D and cam.is_position_in_frustum((c as Node3D).global_position) and (c as Node3D).global_position.distance_to(cam.global_position) < 250.0:
			cars += 1
	var ahead := 0.0
	var here := Vector2(people.eye.x + world.origin_x, people.eye.z + world.origin_z)
	for w: Walkways.Way in people.walkways.ways.values():
		if w.mid.distance_to(here) < 220.0:
			ahead += w.length
	print("start: after %4.0f s of driving (%.1f s by the clock), %.0f km/h at %.0f %.0f: seen %d people within 60 m, %d within 120, %d within 220; %d about of %d wanted, %.0f m of pavement near, %d half there within 60 m; %d cars seen of %d; %d fps, filling %s" % [at, (Time.get_ticks_msec() - from) / 1000.0, session.vehicle.speed_kmh(), here.x, here.y, seen[0], seen[1], seen[2], people.folk.size(), people.wanted(), ahead, close, cars, (world.traffic as Traffic).cars.size(), Engine.get_frames_per_second(), people._filling])
