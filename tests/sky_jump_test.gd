extends Node
## Are the clouds those of the hour after the time has jumped? Jumps from day to night in several ways and looks at the
## picture of the clouds that the sky shows: at once, after a second and after ten. Also with a window that is covered for a
## while, which draws nothing. Needs a window.
##   tools/godot_run.sh 300 --windowed --resolution 960x540 res://tests/sky_jump_test.tscn -- --quit=290 [--pictures=/path/prefix]

const DAY := 13.0
const NIGHT := 0.5

var failures := 0
var session: DriveSession
var a: Atmosphere
var cam := Camera3D.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	Settings.sandbox = true
	Settings.put("traffic/density", 0.0)
	Settings.put("graphics/preset", Args.text("preset", "high"))
	session = DriveSession.new()
	session.process_mode = Node.PROCESS_MODE_PAUSABLE
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": 5, "time": DAY, "weather": "cloudy", "season": "summer"})
	session.hud.hidden_for_photo = true
	a = session.world.atmosphere
	a.dynamic_weather = false
	a.time_speed = 0.0
	var until := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < until and not session.world.is_ready():
		await get_tree().process_frame
	add_child(cam)
	cam.fov = 75.0
	cam.far = 30000.0
	var at := session.vehicle.global_position + Vector3.UP * 2.0
	cam.look_at_from_position(at, at + Vector3(0.4, 0.42, -1.0))
	cam.current = true
	await _wait(6.0)
	var day := _brightest()
	await _save("day")
	a.moon_age = 14.8 # full
	a.time_hours = NIGHT
	await _wait(12.0)
	var night := _brightest()
	await _save("moon_settled")
	check(day > night * 6.0, "clouds are far brighter by day (%.3f) than on a night with a full moon (%.3f)" % [day, night])
	for moon: float in [14.8, 0.0]:
		a.moon_age = moon
		var name := "moon" if moon > 1.0 else "dark"
		await _jump_back()
		a.time_hours = NIGHT
		if not Args.has("pictures"):
			await _land(name)
			await _jump_back()
			a.time_hours = NIGHT
		await _after("the clock is put on, %s" % ("full moon" if moon > 1.0 else "no moon"), night, name)
	if Args.has("pictures"):
		await _save("dark_settled")
	a.moon_age = 14.8
	await _jump_back()
	Settings.put("world/time", NIGHT)
	await _after("another hour is chosen in the settings", night, "")
	await _jump_back()
	get_tree().paused = true
	a.time_hours = NIGHT
	a._update(0.0)
	await _after("photo mode, the world standing still", night, "photo")
	get_tree().paused = false
	await _jump_back()
	a.time_hours = NIGHT
	for i in 260: # half the pictures are never drawn
		RenderingServer.render_loop_enabled = i % 8 < 4
		await get_tree().process_frame
	RenderingServer.render_loop_enabled = true
	await _after("the window is covered now and then", night, "covered")
	print("SKY JUMP TEST PASSED" if failures == 0 else "SKY JUMP TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _jump_back() -> void:
	a.time_hours = DAY
	await _wait(5.0) # every one of the three pictures holds the day again


func _after(what: String, night: float, name: String) -> void:
	var seen := PackedStringArray()
	var worst := 0.0
	var gone := 0.0
	for t: float in [0.0, 1.0, 10.0]:
		if t > 0.0:
			var from := Time.get_ticks_msec()
			while Time.get_ticks_msec() - from < (t - gone) * 1000.0:
				await get_tree().process_frame
				if Engine.get_process_frames() % 5 == 0:
					worst = maxf(worst, _brightest())
			gone = t
		else:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var now := _brightest()
		worst = maxf(worst, now)
		seen.append("%.3f" % now)
		if name != "":
			await _save("%s_%d" % [name, int(t)])
	check(worst < night * 1.5 + 0.002, "%s: brightest cloud %s after 0, 1 and 10 s, at most %.3f; a settled night has %.3f" % [what, ", ".join(seen), worst, night])


## How bright the land is in the first pictures after the jump, against the same land once all has settled.
func _land(name: String) -> void:
	var seen: Array[float] = []
	for i in 12:
		await RenderingServer.frame_post_draw
		seen.append(_low_half())
	await _wait(8.0)
	await RenderingServer.frame_post_draw
	var settled := _low_half()
	var late := seen.slice(3).max() as float
	check(late < settled * 1.6 + 0.02, "%s: the land lies in the dark from the fourth picture on (%s; settled %.3f)" % [name, " ".join(seen.map(func(v: float) -> String: return "%.3f" % v)), settled])


func _low_half() -> float:
	var im := get_viewport().get_texture().get_image()
	im.resize(32, 32, Image.INTERPOLATE_BILINEAR)
	var sum := 0.0
	for y in range(25, 32):
		for x in 32:
			sum += im.get_pixel(x, y).get_luminance()
	return sum / 224.0


func _wait(seconds: float) -> void:
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < seconds * 1000.0:
		await get_tree().process_frame


## The brightest cloud in the pictures that the sky shows now, tile by tile.
func _brightest() -> float:
	var most := 0.0
	for key: String in ["dome_new", "dome_old"]:
		var im := (a.sky_material.get_shader_parameter(key) as Texture2D).get_image()
		if im == null or im.is_empty():
			continue
		im.resize(64, 64, Image.INTERPOLATE_BILINEAR)
		for y in 64:
			for x in 64:
				var c := im.get_pixel(x, y)
				most = maxf(most, c.get_luminance() * c.a)
	return most


func _save(name: String) -> void:
	if not Args.has("pictures"):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s_%s.jpg" % [Args.text("pictures"), name], 0.9)
