class_name Director
extends Node
## Runs the game unattended from command line options: scripted driving,
## screenshots at set times, and quitting when done.
##   --drive=straight|circle|slalom|brake   scripted inputs through the keyboard path
##   --shots=2,5,9 --out=tests/output       save a picture at these seconds
##   --quit=12                              leave after this many seconds
##   --paced=6                              hold the pace a player gets, and say at the end what a picture costs
##                                          and how many were drawn from that second on
##   --gaps=250                             print every frame that took longer than this many ms
##   --material-kinds=file                  on leaving, add the kinds of material in use to a list
##   --camera=3  --inputs                   start camera, show the input display
##   --menu=title|main|garage|customise:wheels|setup|settings:Page|wheel|loading|pause   open a screen (see main.gd)

var main: Node
var time := 0.0
var shots: Array[float] = []
var out_dir := "tests/output"
var quit_at := -1.0
var _gap_from := 0.0
var _big: SubViewport
var drive := ""
var _cost_from := 0
var _drawn_from := 0
var shot_index := 0
var label := "shot"
var bench_from := -1.0 # --bench=5: measure frame times from this second until quitting
var _frames: PackedFloat32Array = []
var _last_usec := 0
var _probe: FrameProbe # --spikes=25: say what made each frame longer than this slow
var _wall := 0
var _worked := 0 # work on threads when measuring began, in microseconds
var _sum := {"cpu": 0.0, "gpu": 0.0, "draws": 0.0, "prims": 0.0, "process": 0.0, "physics": 0.0, "n": 0.0}


func begin(m: Node) -> void:
	main = m
	for part in Args.text("shots", "").split(",", false):
		shots.append(float(part))
	out_dir = Args.text("out", out_dir)
	quit_at = Args.number("quit", -1.0)
	_gap_from = Args.number("gaps", 0.0)
	drive = Args.text("drive", "")
	if drive != "" and quit_at >= 0.0:
		# Somebody may be typing on this computer meanwhile: their keys must not drive this car.
		for action: StringName in [&"throttle", &"brake", &"steer_left", &"steer_right", &"handbrake", &"autodrive", &"reset"]:
			InputMap.action_erase_events(action)
	label = Args.text("label", "shot")
	bench_from = Args.number("bench", -1.0)
	if Args.has("spikes") or bench_from >= 0.0:
		_probe = FrameProbe.new()
		add_child(_probe)
	if Args.has("tally") and main.session.world is World:
		FrameProbe.tally(main.session.world)
	if drive == "auto":
		_drive_itself()
		drive = ""
		set_meta("auto", true)
	if Args.has("goto") and main.session != null and main.session.world is World:
		_goto(Args.text("goto"))
	if Args.has("camera"):
		main.session.rig.set_mode(int(Args.number("camera")))
	if Args.has("inputs"):
		main.session.hud.show_inputs = true
		main.session.hud.show_fps = true
	if Args.has("postcard"):
		_postcard()
	process_mode = Node.PROCESS_MODE_ALWAYS
	if shots.is_empty() and quit_at < 0.0 and drive == "" and not has_meta("auto"):
		set_physics_process(false)
		set_process(false)


## Autodrive from the first moment, also when the drive is begun through the menus (--menu=begin).
func _drive_itself() -> void:
	var through_menus := main.session == null
	while main.session == null or main.loading != null or main.session.vehicle == null:
		await get_tree().process_frame
	if through_menus and Args.has("goto") and main.session.world is World:
		_goto(Args.text("goto"))
	main.session.driver.autodrive_on = true
	main.session.driver.apply_settings()


func _physics_process(dt: float) -> void:
	# With no drive on, time is the clock on the wall: see _process.
	if main.session != null:
		time += dt
	if drive == "":
		return
	var v: Vehicle = main.session.vehicle
	var inp := {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	match drive:
		"straight":
			inp["throttle"] = 1.0
		"circle":
			inp["throttle"] = 0.6 if v.speed_kmh() < 60.0 else 0.1
			inp["steer"] = 0.6 if time > 3.0 else 0.0
		"slalom":
			inp["throttle"] = 0.7 if v.speed_kmh() < 70.0 else 0.0
			inp["steer"] = signf(sin(time * 1.6)) if time > 4.0 else 0.0
		"brake":
			inp["throttle"] = 1.0 if time < 7.0 else 0.0
			inp["brake"] = 1.0 if time >= 7.0 else 0.0
	Controls.script_input = inp


var _did: Dictionary = {}


## --route=village|town|city@3   --do=delivery|trial|snap@4   --open=map|activities|photo@6   --press=hazards@4
func _scripted() -> void:
	if main.session == null or main.session.nav == null:
		return
	for opt: String in ["route", "do", "open", "press"]:
		if not Args.has(opt) or _did.has(opt):
			continue
		var parts := Args.text(opt).split("@")
		var at := float(parts[1]) if parts.size() > 1 else 3.0
		if time < at:
			continue
		_did[opt] = true
		var what := parts[0]
		var nav: Navigator = main.session.nav
		if opt == "open":
			main.open_drive_screen(what)
		elif opt == "press":
			main.session._on_action(what)
		elif opt == "do" and what == "snap":
			if main.overlay is PhotoMode:
				(main.overlay as PhotoMode).take()
		elif opt == "do" and what == "trial":
			main.session.acts.start_trial()
		else:
			nav.places_found.connect(func(list: Array) -> void:
				if opt == "do":
					main.session.acts.start_delivery(list)
					return
				var want := ["", "village", "town", "city"].find(what)
				for p: Dictionary in list:
					if int(p["type"]) == want or want < 1:
						nav.go_to(p["cell"], p["name"], int(p["type"]))
						break, CONNECT_ONE_SHOT)
			nav.find_places(8)


func _process(_dt: float) -> void:
	# A window that is hidden or covered draws few frames or none, and physics then crawls,
	# so the menus are timed by the clock instead.
	var wall := Time.get_ticks_usec()
	if _gap_from > 0.0 and _wall > 0 and wall - _wall > _gap_from * 1000.0:
		print("gap of %d ms, %.1f s after the start, %s" % [(wall - _wall) / 1000, wall / 1e6, "loading: " + main.loading.stage if main.loading != null else "driving" if main.session != null else "in the menus"])
	if main.session == null and _wall > 0:
		time += (wall - _wall) / 1000000.0
	_wall = wall
	_scripted()
	if bench_from >= 0.0:
		var now := Time.get_ticks_usec()
		var vp := get_viewport().get_viewport_rid()
		if _last_usec == 0:
			RenderingServer.viewport_set_measure_render_time(vp, true)
		if _probe != null and _frames.is_empty():
			_probe.reset()
			_worked = JobQueue.worked
		if time >= bench_from and _last_usec > 0:
			_frames.append((now - _last_usec) / 1000.0)
			_sum["cpu"] += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			_sum["gpu"] += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			_sum["draws"] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			_sum["prims"] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			_sum["process"] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			_sum["physics"] += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			_sum["n"] += 1.0
		_last_usec = now
		if quit_at >= 0.0 and time >= quit_at and not _frames.is_empty():
			_report_bench()
			bench_from = -1.0
	if Args.has("paced") and _cost_from == 0 and time >= Args.number("paced", 1.0):
		_cost_from = Time.get_ticks_usec()
		_drawn_from = Engine.get_frames_drawn()
	if shot_index < shots.size() and time >= shots[shot_index]:
		shot_index += 1
		_save_shot(shot_index)
	if quit_at >= 0.0 and time >= quit_at and shot_index >= shots.size():
		Controls.stop_force()
		if Args.has("warm-log") and not ReadyGate.compiled_at_lift.is_empty():
			print("shaders since the drive was shown: ", ReadyGate.since_lift())
		if Args.has("material-kinds"):
			MaterialKinds.gather(get_tree().root, Args.text("material-kinds"))
		if Args.has("paced"):
			var took := (Time.get_ticks_usec() - _cost_from) / 1000000.0
			print("cost: %.1f pictures a second, video memory %d MB (pictures %d MB), other memory %d MB, %d nodes, graphics %.2f ms and processor %.2f ms for the 3D of one picture" % [(Engine.get_frames_drawn() - _drawn_from) / maxf(took, 0.01), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())])
		get_tree().quit()


func _report_bench() -> void:
	var sorted := _frames.duplicate()
	sorted.sort()
	var total := 0.0
	for f in sorted:
		total += f
	var n := sorted.size()
	var worst := sorted.slice(maxi(n - maxi(n / 100, 1), 0))
	var worst_total := 0.0
	for f in worst:
		worst_total += f
	var size := Vector2(get_window().size) # real pixels, not interface units
	var k: float = maxf(_sum["n"], 1.0)
	print("   render cpu %.1f ms, gpu %.1f ms, scripts %.1f ms, physics step %.2f ms, %d draw calls, %.2f M triangles" % [_sum["cpu"] / k, _sum["gpu"] / k, _sum["process"] / k, _sum["physics"] / k, int(_sum["draws"] / k), _sum["prims"] / k / 1e6])
	print("bench %s: %.1f fps average, %.1f fps in the slowest 1%%, longest frame %.0f ms, %d frames, window %dx%d with the world drawn at %.2f of that, preset %s" % [label, 1000.0 * n / total, 1000.0 * worst.size() / worst_total, sorted[n - 1], n, int(size.x), int(size.y), get_viewport().scaling_3d_scale, Settings.v("graphics/preset")])
	if _probe != null:
		var f := maxf(_probe.all_frames, 1.0)
		print("   main thread: physics %.2f ms a frame (%.2f a step), scripts %.2f, drawing %.2f; other threads: %.0f ms of work a second; memory: textures %d MB, shapes %d MB, all the chip's %d MB, the program's %d MB" % [
			_probe.all_physics / f, _probe.all_physics / maxf(_probe.all_ticks, 1.0), _probe.all_scripts / f, _sum["cpu"] / k, (JobQueue.worked - _worked) / total,
			int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0),
			int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0), int(OS.get_static_memory_usage() / 1048576.0)])
		if Args.has("spikes"):
			_probe.report()


## --postcard=height,pitch,yaw,fov,side: the country alone, seen from above the road, with no car and no
## display; --towards=x,z turns it to a point in the world. For the pictures in the menus (tools/art/make_ui_pictures.sh).
func _postcard() -> void:
	var p := PackedFloat64Array()
	for part in Args.text("postcard", "").split(",", false):
		p.append(float(part))
	var with_car := p.size() > 5 # metres behind the car: then it is in the picture
	for d: float in [3.0, -4.0, 0.0, 50.0, 0.0, 0.0].slice(p.size()):
		p.append(d)
	main.session.hud.hidden_for_photo = true
	if not with_car:
		main.session.visual.visible = false
		main.session.auto_lights = false
	else:
		# It stands there for its picture: no key moves it, and nobody pushes it.
		main.session.driver.active = false
		get_tree().create_timer(3.0).timeout.connect(func() -> void: main.session.vehicle.freeze = true)
	var car: Transform3D = main.session.vehicle.global_transform
	var cam := Camera3D.new()
	main.session.add_child(cam)
	cam.far = 12000.0
	cam.fov = p[3]
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.global_transform = Transform3D(Basis(Vector3.UP, car.basis.get_euler().y + deg_to_rad(p[2])) * Basis(Vector3.RIGHT, deg_to_rad(p[1])), car.origin + Vector3(0.0, p[0], 0.0) + car.basis.x * p[4] + car.basis.z * p[5])
	if Args.has("towards"):
		var to := Args.text("towards").split(",")
		var d := Vector2(float(to[0]) - main.session.world.origin_x - cam.global_position.x, float(to[1]) - main.session.world.origin_z - cam.global_position.z)
		cam.global_basis = Basis(Vector3.UP, atan2(-d.x, -d.y)) * Basis(Vector3.RIGHT, deg_to_rad(p[1]))
	cam.make_current()
	if Args.has("big"):
		_make_big(cam)


## --big=3840x2160: the postcard in a size of its own, however large the screen is.
func _make_big(cam: Camera3D) -> void:
	var part := Args.text("big").split("x")
	var from := get_viewport()
	_big = SubViewport.new()
	_big.size = Vector2i(int(part[0]), int(part[1]))
	_big.world_3d = from.world_3d if from.world_3d != null else from.find_world_3d()
	_big.use_taa = from.use_taa
	_big.msaa_3d = from.msaa_3d
	_big.use_debanding = true
	_big.positional_shadow_atlas_size = from.positional_shadow_atlas_size
	_big.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_big)
	var eye := Camera3D.new()
	_big.add_child(eye)
	eye.far = cam.far
	eye.fov = cam.fov
	eye.attributes = cam.attributes
	eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	eye.global_transform = cam.global_transform
	eye.make_current()


## Waits until the window's picture is a finished one, with everything in it at the same moment in time. A covered
## window is not drawn by itself, and waiting for its next frame would wait for ever, so it is drawn on demand.
## That may not be done just anywhere in a frame: the engine puts the car in its new place before the scripts run
## and the camera only after them, and in between the camera is a whole frame behind the car.
## The same goes for a page at rest: where nothing moves, the next frame may never come.
static func picture_ready(tree: SceneTree, frames: int, covered := not DisplayServer.window_can_draw() or OS.low_processor_usage_mode) -> void:
	if not covered:
		for i in frames:
			await RenderingServer.frame_post_draw
		return
	await tree.physics_frame # the last frame is complete, and nothing of the next one has been handed over yet
	# Each counts as a good part of a second, or the eye would still be used to the light of the frame drawn last,
	# which may be the first of all: a sunny street then looks like dusk.
	for i in maxi(frames, 8):
		RenderingServer.force_draw(false, 0.4)


func _save_shot(n: int) -> void:
	await picture_ready(get_tree(), 4 if not DisplayServer.window_can_draw() or OS.low_processor_usage_mode else 1)
	var img := (_big if _big != null else get_viewport()).get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var path := "res://%s/%s_%02d.png" % [out_dir, label, n]
	if Args.has("jpg"):
		path = path.get_basename() + ".jpg"
		img.save_jpg(path, 0.88)
	else:
		img.save_png(path)
	print("saved ", path)


## Moves the player to a kind of place: "junction", or "x,z" in world metres.
func _goto(what: String) -> void:
	var world: World = main.session.world
	var v: Vehicle = main.session.vehicle
	var wx := v.global_position.x + world.origin_x
	var wz := v.global_position.z + world.origin_z
	var xf := v.global_transform
	if what == "junction":
		var best := INF
		var target := Vector2.ZERO
		for id: Vector3i in world.roads.nodes:
			var n: Dictionary = world.roads.nodes[id]
			if id.z == 0:
				var d := Vector2(float(n["x"]) - wx, float(n["z"]) - wz).length()
				if d < best:
					best = d
					target = Vector2(float(n["x"]), float(n["z"]))
		var from := target + Vector2(wx - target.x, wz - target.y).normalized() * 55.0
		xf = world.teleport(from.x, from.y, Vector3(target.x - from.x, 0.0, target.y - from.y))
	elif what in ["farm", "village", "town", "city"] and world.towns != null:
		# The nearest settlement of that kind: start on a road into it, or on its main street.
		var kind: int = {"village": 1, "town": 2, "city": 3, "farm": 4}[what]
		var best := INF
		for key: Vector3i in world.roads.roads:
			var d: Dictionary = world.roads.roads[key]["data"]
			var pts: PackedFloat64Array = d["points"]
			var n := pts.size() / 2
			var i := -1
			var back := false
			if kind == 4:
				i = (d["built"] as PackedByteArray).find(4)
			elif not d["in_town"] and int(d["b_type"]) == kind:
				i = maxi(n - 30, 0)
			elif not d["in_town"] and int(d["a_type"]) == kind:
				i = mini(30, n - 1)
				back = true
			if i < 0 or n < 8:
				continue
			var dist := Vector2(pts[i * 2] - wx, pts[i * 2 + 1] - wz).length()
			if dist < best:
				best = dist
				var j := clampi(i + (-3 if back else 3), 0, n - 1)
				xf = world.teleport(pts[i * 2], pts[i * 2 + 1], Vector3(pts[j * 2] - pts[i * 2], 0.0, pts[j * 2 + 1] - pts[i * 2 + 1]))
		if is_inf(best):
			print("goto: no %s within reach" % what)
	elif what == "tunnel":
		# The tunnel nearest the middle of the map: start on the road before it, --back=metres/4 away.
		for ring in 9:
			for cj in range(-ring, ring + 1):
				for ci in range(-ring, ring + 1):
					for dir in 4:
						if xf != v.global_transform or maxi(absi(ci), absi(cj)) != ring or not world.gen.has_road(ci, cj, dir):
							continue
						var d := world.gen.get_road(ci, cj, dir)
						for run: Array in Tunnels.runs(d):
							var pts: PackedFloat64Array = d["points"]
							var i := maxi(int(run[0]) - int(Args.number("back", 16.0)), 0)
							xf = world.teleport(pts[i * 2], pts[i * 2 + 1], Vector3(pts[i * 2 + 2] - pts[i * 2], 0.0, pts[i * 2 + 3] - pts[i * 2 + 1]))
							break
	elif what.replace("_", " ") in (Sights.KINDS.values() + Landmarks.NAMES.values()).map(func(n: String) -> String: return n.to_lower()):
		# The nearest place of that kind, as --goto=wind_farm: start on its road, --back=metres before the gate.
		var names := Sights.KINDS.merged(Landmarks.NAMES)
		var best := INF
		var back := Args.number("back", 600.0)
		for cj in range(-20, 21):
			for ci in range(-20, 21):
				for dir in 4:
					if not world.gen.has_road(ci, cj, dir):
						continue
					var there: Array = world.gen.get_spots(ci, cj, dir)
					var site := world.gen.get_site(ci, cj, dir)
					if not site.is_empty():
						there.append(site)
					for spot: Dictionary in there:
						var gate := Vector2(float(spot["x"]) + float(spot["vx"]) * float(spot["road_v"]), float(spot["z"]) + float(spot["vz"]) * float(spot["road_v"]))
						var far := gate.distance_to(Vector2(wx, wz))
						if String(names.get(int(spot["kind"]), "")).to_lower() != what.replace("_", " ") or far > best:
							continue
						var pts: PackedFloat64Array = world.gen.get_road(ci, cj, dir)["points"]
						var n := pts.size() / 2
						var at := 0
						for i in n:
							if Vector2(pts[i * 2], pts[i * 2 + 1]).distance_to(gate) < Vector2(pts[at * 2], pts[at * 2 + 1]).distance_to(gate):
								at = i
						for way: int in [-1, 1]: # from whichever end of the road is far enough away
							var i := at
							var gone := 0.0
							while i + way >= 0 and i + way < n and gone < back:
								gone += Vector2(pts[(i + way) * 2] - pts[i * 2], pts[(i + way) * 2 + 1] - pts[i * 2 + 1]).length()
								i += way
							if gone >= back and far < best:
								best = far
								xf = world.teleport(pts[i * 2], pts[i * 2 + 1], Vector3(pts[(i - way) * 2] - pts[i * 2], 0.0, pts[(i - way) * 2 + 1] - pts[i * 2 + 1]))
		print("goto: %s, %s" % [what, "none within reach" if is_inf(best) else "%.0f m before it" % back])
	elif what == "works" and world.traffic != null:
		# The nearest roadworks: start on the closed side, a little before the cones.
		var best := INF
		await get_tree().create_timer(2.0).timeout # the traffic needs a moment to find the sites
		wx = v.global_position.x + world.origin_x
		wz = v.global_position.z + world.origin_z
		var sites: Dictionary = world.traffic.get("_works")
		for key: Vector3i in sites:
			if sites[key] == null:
				continue
			var site: Dictionary = sites[key]
			var d := Vector2(float(site["x"]) - wx, float(site["z"]) - wz).length()
			if d < best and d > 200.0:
				best = d
				var pts: PackedFloat64Array = world.roads.roads[key]["data"]["points"]
				var i := int(site["idx"])
				var j := clampi(i + (-int(Args.number("back", 16.0)) if site["forward"] else int(Args.number("back", 16.0))), 0, pts.size() / 2 - 1)
				xf = world.teleport(pts[j * 2], pts[j * 2 + 1], Vector3(pts[i * 2] - pts[j * 2], 0.0, pts[i * 2 + 1] - pts[j * 2 + 1]))
		if is_inf(best):
			print("goto: no roadworks within reach")
	elif what == "downtown":
		# A street near the middle of the nearest city.
		var best := INF
		var middle := {}
		for i in range(-20, 21):
			for j in range(-20, 21):
				var place: Dictionary = world.gen.get_place(i, j)
				if int(place.get("type", 0)) == 3: # a city
					var d := Vector2(float(place["x"]) - wx, float(place["z"]) - wz).length()
					if d < best:
						best = d
						middle = place
		if middle.is_empty():
			print("goto: no city within reach")
		else:
			xf = world.teleport(float(middle["x"]) + Args.number("off", 60.0), float(middle["z"]))
	elif what.contains(","):
		var parts := what.split(",")
		xf = world.teleport(float(parts[0]), float(parts[1]), Vector3.ZERO, float(parts[2]) if parts.size() > 2 else 300.0)
	v.place(xf)
	main.session.rig.snap()
