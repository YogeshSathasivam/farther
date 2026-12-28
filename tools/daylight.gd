extends Node
## Is a sunny day bright whichever way one looks? Turns a camera round at one place at several hours and prints how
## bright the ground, the sky and the whole picture come out, 0 to 255.
##   tools/godot_run.sh 170 --windowed --resolution 960x540 res://tools/daylight.tscn -- --defaults --quit=160
##      [--start=7] [--times=12,15,17.5] [--most=1600,470 or --least=60,150] [--at=x,z] [--label=name] [--sky=rain] [--lamp-fog=1]
## most, least: the brightest and the darkest average the eye may get used to, instead of what the game sets.

var session: DriveSession


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if Args.has("moving"):
		await _moving()
		get_tree().quit()
		return
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": int(Args.number("start", 7.0))})
	var world: World = session.world
	var air: Atmosphere = world.atmosphere
	air.time_speed = 0.0
	air.dynamic_weather = false
	air.set_weather(Args.text("sky", "fair"))
	air.state = Atmosphere.STATES[air.weather].duplicate() # at once, not over minutes
	world.wetness = 1.0 if float(air.state[4]) > 0.3 else 0.0
	air.night_fill = Args.number("fill-at-night", air.night_fill)
	world.settle()
	session.driver.active = false
	session.vehicle.in_handbrake = 1.0
	if Args.has("at"):
		var at := Args.text("at", "").split(",")
		session.vehicle.place(world.teleport(float(at[0]), float(at[1])))
		world.settle()
	await get_tree().create_timer(8.0).timeout
	if Args.has("lamp-fog"):
		for l: Node in world.find_children("*", "Light3D", true, false):
			if l is SpotLight3D or l is OmniLight3D:
				(l as Light3D).light_volumetric_fog_energy = Args.number("lamp-fog", 1.0)
	var cam := Camera3D.new()
	cam.fov = 65.0
	world.add_child(cam)
	cam.make_current()
	air.attributes.auto_exposure_speed = 30.0
	for child: Node in session.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
	var car := session.vehicle.global_transform
	var strip: Array[Image] = []
	for time in Args.text("times", "12,15,17.5").split(","):
		air.time_hours = float(time)
		air.set_process(true)
		await get_tree().create_timer(2.5).timeout # until the lamps are lit
		var by_least := Args.has("least")
		for limit in Args.text("least" if by_least else "most", "0").split(","):
			air.set_process(false) # or it would put its own limit back
			if float(limit) > 0.0:
				if by_least:
					air.attributes.auto_exposure_min_sensitivity = float(limit)
				else:
					air.attributes.auto_exposure_max_sensitivity = float(limit)
			var line := ""
			for turn in 4:
				var way := car.basis.rotated(Vector3.UP, turn * PI * 0.5)
				cam.global_position = car.origin + Vector3.UP * 2.0 + way.z * 5.0
				cam.global_basis = way.rotated(way.x, deg_to_rad(-4.0))
				await get_tree().create_timer(0.7).timeout
				var im := get_viewport().get_texture().get_image()
				im.resize(480, 270, Image.INTERPOLATE_LANCZOS)
				strip.append(im)
				var toward := rad_to_deg((-cam.global_basis.z).angle_to(air.sun_dir))
				line += "   %3.0f from the sun: sky %3d ground %3d all %3d" % [toward, _bright(im, 0, 90), _bright(im, 160, 270), _bright(im, 0, 270)]
			print("LIGHT %s h least %.0f most %.0f %s" % [time, air.attributes.auto_exposure_min_sensitivity, air.attributes.auto_exposure_max_sensitivity, line])
	var sheet := Image.create(480 * 4, 270 * (strip.size() / 4), false, Image.FORMAT_RGB8)
	for i in strip.size():
		strip[i].convert(Image.FORMAT_RGB8)
		sheet.blit_rect(strip[i], Rect2i(0, 0, 480, 270), Vector2i((i % 4) * 480, i / 4 * 270))
	sheet.save_jpg("res://tests/output/daylight_%s.jpg" % Args.text("label", "x"), 0.9)
	print("LIGHT DONE")
	get_tree().quit()


func _bright(im: Image, from: int, to: int) -> int:
	var sum := 0.0
	for y in range(from, to, 3):
		for x in range(0, im.get_width(), 3):
			sum += im.get_pixel(x, y).get_luminance()
	return int(sum * 255.0 / (ceilf((to - from) / 3.0) * im.get_width() / 3.0))


## Drives off as a player would, says every half second how light it is and whether the game takes the place for a
## tunnel, then stops the world and takes one thing after another away to see what makes the picture dark.
func _moving() -> void:
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": int(Args.number("start", 7.0)), "time": 15.0})
	var world: World = session.world
	var air: Atmosphere = world.atmosphere
	air.time_hours = 15.0
	air.dynamic_weather = false
	air.set_weather("fair")
	session.driver.active = true
	for i in int(Args.number("moving", 12.0) * 2.0):
		await get_tree().create_timer(0.5).timeout
		var car := session.vehicle.global_position
		var eye := get_viewport().get_camera_3d().global_position
		print("MOVING %4.1f s at %.0f %.0f: hour %.2f daylight %.2f enclosed %.2f ambient %.2f, window drawn %s, tunnel at the car %.1f at the camera %.1f; picture %d" % [
			(i + 1) * 0.5, car.x + world.origin_x, car.z + world.origin_z, air.time_hours, air.daylight, air.enclosed, air.env.ambient_light_energy, DisplayServer.window_can_draw(),
			world.gen.surface_at(car.x + world.origin_x, car.z + world.origin_z)[10], world.gen.surface_at(eye.x + world.origin_x, eye.z + world.origin_z)[10], _now()])
	get_tree().paused = true
	air.attributes.auto_exposure_speed = 20.0
	air.attributes.auto_exposure_max_sensitivity = 1600.0
	await _show("as before")
	session.vehicle.visible = false
	await _show("without the car")
	session.vehicle.visible = true
	air.light.light_specular = 0.0
	await _show("without the sun's glint")
	air.light.light_specular = 1.0
	air.env.ssr_enabled = false
	air.env.ssao_enabled = false
	air.env.ssil_enabled = false
	await _show("without reflections and soft shade")
	air.env.glow_enabled = false
	await _show("without glow")
	for most: float in [800.0, 600.0, 470.0, 400.0]:
		air.attributes.auto_exposure_max_sensitivity = most
		await _show("top %.0f" % most)


func _now() -> int:
	var im := get_viewport().get_texture().get_image()
	im.resize(480, 270, Image.INTERPOLATE_LANCZOS)
	return _bright(im, 0, 270)


func _show(what: String) -> void:
	for i in 40:
		await get_tree().process_frame
	print("STILL %s: %d" % [what, _now()])
	get_viewport().get_texture().get_image().save_jpg("res://tests/output/still_%s.jpg" % what.replace(" ", "_").replace("'", ""), 0.85)
