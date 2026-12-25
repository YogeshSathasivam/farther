extends Node
## What does each quality level cost? Goes through some places and prints, for every level, the time on the
## graphics chip (at two sharpnesses, to tell the cost of pixels from the rest), what is drawn, the time on the
## main thread and in physics, and the memory. All levels draw the whole window's sharpness here, without the smoothing
## of edges and the automatic sharpness that the game itself adds. The car stands still, traffic and people move.
##   tools/godot_run.sh 280 --windowed --resolution 1920x1080 res://tools/costs.tscn -- --defaults
##      --cases=centre,centre_night,centre_rain,suburb,city,night,forest,road --levels=low,medium,high --quit=270 [--parts] [--pictures]
## With --calm no traffic moves, to compare two versions of the game. With --settings it tells what plainer settings would save. With --parts it also turns one thing off after another, to show what each takes.

const CASES := {
	"city": [7, 15.0, "fair"], "night": [7, 22.0, "clear"], "rain": [7, 22.0, "rain"],
	"centre": [7, 15.0, "fair", true], "centre_night": [7, 22.0, "clear", true], "centre_rain": [7, 22.0, "rain", true],
	"forest": [1, 15.0, "fair"], "road": [5, 15.0, "fair"], "hills": [0, 15.0, "fair"], "wet": [1, 15.0, "rain"],
	"suburb": [7, 15.0, "fair", Vector2(-2806.9, -5802.8)], "suburb_night": [7, 22.0, "clear", Vector2(-2806.9, -5802.8)],
}

var session: DriveSession
var _early := Clock.new()
var _late := Clock.new()
var _script_ms := 0.0
var _tick_ms := 0.0
var _ticks := 0


func _ready() -> void:
	_early.process_priority = -100000
	_early.process_physics_priority = -100000
	_late.process_priority = 100000
	_late.process_physics_priority = 100000
	add_child(_early)
	add_child(_late)
	_late.frame.connect(func(at: int) -> void: _script_ms += (at - _early.frame_at) / 1000.0)
	_late.tick.connect(func(at: int) -> void:
		_tick_ms += (at - _early.tick_at) / 1000.0
		_ticks += 1)
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	Settings.put_base("graphics/auto_adapt", false)
	Settings.put_base("graphics/auto_scale", false)
	if Args.has("calm"): # nothing drives about, so that two versions of the game can be compared
		for what: String in ["density", "breakdowns", "roadworks"]:
			Settings.put_base("traffic/" + what, 0.0)
	var levels := Args.text("levels", "low,medium,high").split(",")
	for name in Args.text("cases", "city,night,forest").split(","):
		var c: Array = CASES[name]
		Settings.put_base("graphics/preset", levels[0])
		session = DriveSession.new()
		get_tree().root.add_child(session)
		session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": c[0]})
		var world: World = session.world
		world.atmosphere.time_hours = c[1]
		world.atmosphere.time_speed = 0.0
		world.atmosphere.dynamic_weather = false
		world.atmosphere.set_weather(c[2])
		world.settle()
		if c.size() > 3 and c[3] is Vector2: # houses with gardens and drives
			session.vehicle.place(world.teleport(c[3].x, c[3].y))
			world.settle()
		elif c.size() > 3: # the middle of the nearest city, where most people, cars and houses are
			var here := session.vehicle.global_position
			for p: Dictionary in world.places.places_near(here.x + world.origin_x, here.z + world.origin_z, 12000.0):
				if int(p["type"]) == 3:
					session.vehicle.place(world.teleport(float(p["x"]), float(p["z"])))
					world.settle()
					break
		session.driver.active = false
		session.vehicle.in_handbrake = 1.0
		await _seconds(9.0 if c[2] != "rain" else 16.0)
		var at := session.vehicle.global_position
		print("PEOPLE %s: %d parked cars and moving ones" % [name, world.traffic.cars.size() if "traffic" in world and world.traffic != null and "cars" in world.traffic else -1])
		print("PLACE %s: start %d, %.0f:00, %s, at %.0f, %.0f" % [name, c[0], c[1], c[2], at.x + world.origin_x, at.z + world.origin_z])
		for level in levels:
			await _level(name, level)
		session.queue_free()
		await _seconds(0.5)
	print("COSTS DONE")
	get_tree().quit()


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _calm() -> void:
	var world: World = session.world
	var from := Time.get_ticks_msec()
	await _seconds(1.5)
	while world.jobs.busy() and Time.get_ticks_msec() - from < 9000:
		await get_tree().process_frame
	await _seconds(0.7)


func _level(place: String, level: String) -> void:
	var vp := get_viewport()
	Settings.put_base("graphics/preset", level)
	vp.scaling_3d_scale = 1.0
	await _calm()
	var full := await _measure(1.5)
	vp.scaling_3d_scale = 0.5
	await _seconds(0.4)
	var half := await _measure(1.0)
	vp.scaling_3d_scale = 1.0
	# gpu = fixed + pixels: three quarters of the pixels are gone at half the scale.
	var pixels: float = (full["gpu"] - half["gpu"]) / 0.75
	print("COST %-7s %-7s gpu %5.2f ms (pixels %5.2f, the rest %5.2f), small views %.2f; seen %4d calls %.2f M, shadows %4d calls %.2f M" % [
		place, level, full["gpu"], pixels, full["gpu"] - pixels, full["small"], full["calls"], full["tris"] / 1e6, full["shadow_calls"], full["shadow_tris"] / 1e6])
	print("  and %-7s %-7s main thread: scripts %.2f, a physics step %.2f, drawing %.2f; memory: textures %d MB, shapes %d MB, all the chip's %d MB, the program's %d MB" % [
		place, level, full["scripts"], full["tick"], full["cpu"],
		int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0),
		int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0), int(OS.get_static_memory_usage() / 1048576.0)])
	if Args.has("pictures"):
		vp.get_texture().get_image().save_jpg("res://tests/output/%s_%s.jpg" % [Args.text("label", "cost") + "_" + place, level], 0.9)
	if Args.has("settings"):
		await _settings(place, level)
	if Args.has("parts"):
		await _parts(place, level, full)


## Everything that draws into a view of its own, besides the window.
func _views() -> Array[Viewport]:
	var out: Array[Viewport] = []
	for v: Node in get_tree().root.find_children("*", "SubViewport", true, false):
		out.append(v as Viewport)
	return out


func _measure(seconds: float) -> Dictionary:
	var vp := get_viewport()
	var view := vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var others := _views()
	for v in others:
		RenderingServer.viewport_set_measure_render_time(v.get_viewport_rid(), true)
	for i in 6:
		await RenderingServer.frame_post_draw
	_script_ms = 0.0
	_tick_ms = 0.0
	_ticks = 0
	var s := {"gpu": 0.0, "cpu": 0.0, "small": 0.0, "calls": 0.0, "tris": 0.0, "shadow_calls": 0.0, "shadow_tris": 0.0}
	var gpu: Array[float] = []
	var n := 0
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < seconds * 1000.0:
		await RenderingServer.frame_post_draw
		n += 1
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
		s["cpu"] += RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu()
		for v in others:
			if is_instance_valid(v) and v.get("render_target_update_mode") != SubViewport.UPDATE_DISABLED:
				s["small"] += RenderingServer.viewport_get_measured_render_time_gpu(v.get_viewport_rid())
		s["calls"] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		s["tris"] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		s["shadow_calls"] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		s["shadow_tris"] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	for k: String in s:
		s[k] = float(s[k]) / n
	gpu.sort()
	s["gpu"] = gpu[gpu.size() / 2]
	s["scripts"] = _script_ms / n
	s["tick"] = _tick_ms / maxi(_ticks, 1)
	return s


## Hides one kind of thing after another; what is saved is what it cost.
func _parts(place: String, level: String, all: Dictionary) -> void:
	var world: World = session.world
	var env: Environment = world.atmosphere.env
	var light: DirectionalLight3D = world.atmosphere.light
	if light.light_energy < 0.002:
		print("PART (no sun or moon light here)")
	var switches := {} if Args.has("only") else {
		"sun shadows": [func() -> void: light.shadow_enabled = false, func() -> void: light.shadow_enabled = true],
		"ambient shade": [_use.bind(env, "ssao_enabled", false), _use.bind(env, "ssao_enabled", env.ssao_enabled)],
		"wet mirror": [_use.bind(env, "ssr_enabled", false), _use.bind(env, "ssr_enabled", env.ssr_enabled)],
		"glow": [_use.bind(env, "glow_enabled", false), _use.bind(env, "glow_enabled", env.glow_enabled)],
		"soft edges": [_use.bind(get_viewport(), "use_taa", false), _use.bind(get_viewport(), "use_taa", get_viewport().use_taa)],
	}
	world.atmosphere.set_process(false)
	for what: String in switches:
		(switches[what][0] as Callable).call()
		await _part(place, level, what, all)
		(switches[what][1] as Callable).call()
	var groups := {}
	for node: Node in world.find_children("*", "VisualInstance3D", true, false):
		if not (node as Node3D).visible or node == light:
			continue
		var what := ""
		var up := node.get_parent()
		while up != null:
			if up == world or up == session:
				break
			what = String(up.name)
			up = up.get_parent()
		if node is Light3D:
			what = "lamps: " + ("street" if what == "Towns" else "traffic" if what == "Traffic" else "others")
		elif what == "Towns":
			what = "Towns " + str(node.get_meta("part", "trees and props"))
		elif what == "Scatter" or what == "Terrain":
			what += " " + ("rows" if node is MultiMeshInstance3D else "ground")
		groups[what] = groups.get(what, []) + [node]
	groups["the car"] = session.visual.find_children("*", "GeometryInstance3D", true, false)
	for l: Node in session.visual.find_children("*", "SpotLight3D", true, false):
		groups["lamps: my car, %s" % ("with shadow" if (l as SpotLight3D).shadow_enabled else "without shadow")] = [l]
	groups["lamps: my car, small ones"] = session.visual.find_children("*", "OmniLight3D", true, false)
	var only := Args.text("only", "")
	for what: String in groups:
		if only != "" and not what.begins_with(only):
			continue
		var kept := {}
		for node: Variant in groups[what]:
			if is_instance_valid(node):
				kept[node] = (node as VisualInstance3D).layers
				(node as VisualInstance3D).layers = 0
		await _part(place, level, what, all)
		for node: Variant in kept:
			if is_instance_valid(node):
				(node as VisualInstance3D).layers = kept[node]
	world.atmosphere.set_process(true)


## What a plainer setting would save: each is changed and put back four times over, since a single look is not sharp enough.
func _settings(place: String, level: String) -> void:
	var world: World = session.world
	var env: Environment = world.atmosphere.env
	var light: DirectionalLight3D = world.atmosphere.light
	world.atmosphere.set_process(false)
	var far := light.directional_shadow_max_distance
	var shade := env.ssao_enabled
	var mirror := env.ssr_enabled
	var fine: int = 4096 if level != "low" and level != "medium" else 2048
	var tries := {
		"nothing at all": [func() -> void: pass, func() -> void: pass],
		"three quarters as fine": [RenderingServer.directional_shadow_atlas_set_size.bind(fine * 3 / 4, true), RenderingServer.directional_shadow_atlas_set_size.bind(fine, true)],
		"no sun shadows": [_use.bind(light, "shadow_enabled", false), _use.bind(light, "shadow_enabled", true)],
		"half as fine shadows": [RenderingServer.directional_shadow_atlas_set_size.bind(fine / 2, true), RenderingServer.directional_shadow_atlas_set_size.bind(fine, true)],
		"hard shadow edges": [RenderingServer.directional_soft_shadow_filter_set_quality.bind(0), RenderingServer.directional_soft_shadow_filter_set_quality.bind(2)],
		"shadows 40 % less far": [_use.bind(light, "directional_shadow_max_distance", far * 0.6), _use.bind(light, "directional_shadow_max_distance", far)],
		"two shadow steps": [_use.bind(light, "directional_shadow_mode", DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS), _use.bind(light, "directional_shadow_mode", light.directional_shadow_mode)],
		"shadow steps not blended": [_use.bind(light, "directional_shadow_blend_splits", false), _use.bind(light, "directional_shadow_blend_splits", light.directional_shadow_blend_splits)],
		"no ambient shade": [_use.bind(env, "ssao_enabled", false), _use.bind(env, "ssao_enabled", env.ssao_enabled)],
		"plainest ambient shade": [RenderingServer.environment_set_ssao_quality.bind(0, true, 0.5, 2, 60.0, 300.0), RenderingServer.environment_set_ssao_quality.bind(2, true, 0.5, 2, 60.0, 300.0)],
		"mirror instead of shade": [func() -> void:
				env.ssao_enabled = false
				env.ssr_enabled = true,
			func() -> void:
				env.ssao_enabled = shade
				env.ssr_enabled = mirror],
		"no wet mirror": [_use.bind(env, "ssr_enabled", false), _use.bind(env, "ssr_enabled", env.ssr_enabled)],
		"neither of the two": [
			func() -> void:
				env.ssao_enabled = false
				env.ssr_enabled = false,
			func() -> void:
				env.ssao_enabled = shade
				env.ssr_enabled = mirror],
		"no misty air": [_use.bind(env, "volumetric_fog_enabled", false), _use.bind(env, "volumetric_fog_enabled", env.volumetric_fog_enabled)],
		"no glow": [_use.bind(env, "glow_enabled", false), _use.bind(env, "glow_enabled", env.glow_enabled)],
	}
	for what: String in tries:
		var saved: Array[float] = []
		for i in 4:
			var with := await _measure(0.35)
			(tries[what][0] as Callable).call()
			var less := await _measure(0.35)
			(tries[what][1] as Callable).call()
			saved.append(float(with["gpu"]) - float(less["gpu"]))
		saved.sort()
		print("TRY %-7s %-7s %-26s saves %5.2f ms (from %.2f to %.2f)" % [place, level, what, (saved[1] + saved[2]) * 0.5, saved[0], saved[3]])
	world.atmosphere.set_process(true)


func _use(what: Object, key: String, value: Variant) -> void:
	what.set(key, value)


func _part(place: String, level: String, what: String, all: Dictionary) -> void:
	var less := await _measure(0.5)
	print("PART %-7s %-7s %-24s gpu %5.2f ms, seen %4d calls %.2f M, shadows %4d calls %.2f M, drawing on the main thread %.2f" % [place, level, what, all["gpu"] - less["gpu"],
		all["calls"] - less["calls"], (all["tris"] - less["tris"]) / 1e6, all["shadow_calls"] - less["shadow_calls"], (all["shadow_tris"] - less["shadow_tris"]) / 1e6, all["cpu"] - less["cpu"]])


## Tells when the first and the last script of a frame and of a physics step run.
class Clock extends Node:
	signal frame(at: int)
	signal tick(at: int)
	var frame_at := 0
	var tick_at := 0

	func _process(_dt: float) -> void:
		frame_at = Time.get_ticks_usec()
		frame.emit(frame_at)

	func _physics_process(_dt: float) -> void:
		tick_at = Time.get_ticks_usec()
		tick.emit(tick_at)
