extends Node
## What standing traffic costs to draw, the same cars in the same places every time, so that two models can be compared.
## A full street has 40 cars over 240 m, a jam 30 within 60 m. Run it alone on the machine.
##   tools/godot_run.sh 120 --windowed --resolution 1920x1080 res://tools/art/bench_traffic.tscn -- --quit=110 [--preset=low] [--time=23]

const IDS := ["hatchback", "sedan_ev", "suv", "taxi", "coupe", "pickup", "classic", "camper", "truck", "muscle"]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Settings.sandbox = true
	Settings.put("traffic/density", 0.0)
	Settings.put("graphics/preset", Args.text("preset", "high"))
	Settings.put("graphics/auto_adapt", false)
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "hatchback", "seed": 20261224, "start": 7, "time": Args.number("time", 13.0), "weather": "fair", "season": "summer"})
	var world: World = session.world
	world.atmosphere.dynamic_weather = false
	world.atmosphere.time_speed = 0.0
	var until := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < until and not world.is_ready():
		await get_tree().process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in 200:
		await get_tree().process_frame
	session.vehicle.freeze = true
	session.rig.set_mode(CameraRig.COCKPIT)
	var at := session.vehicle.global_transform.orthonormalized()
	if world.atmosphere.is_dark():
		VehicleModel.light_material("headlight").emission_energy_multiplier = 5.0
	# Without cars, a full street, without, a jam, without: the machine warms up, so the empty street is taken between.
	var empty: Array = []
	var sums := {}
	for round_ in 2:
		for what: String in ["", "street", "jam"]:
			var cars: Array[Node3D] = []
			if what != "":
				cars = _place(world, at, what)
			var got: Array = await _measure()
			for c in cars:
				c.queue_free()
			if what == "":
				empty.append(got)
			else:
				(sums.get_or_add(what, []) as Array).append(got)
	var none := _mean(empty)
	print("%s, empty street: gpu %.2f ms, cpu %.2f ms, %d draws, %.3f M triangles" % [Args.text("preset", "high"), none[0], none[1], none[2], none[3] / 1e6])
	for what: String in sums:
		var m := _mean(sums[what])
		print("%s, %s adds: gpu %.2f ms, cpu %.2f ms, %d draws, %.3f M triangles" % [Args.text("preset", "high"), what, m[0] - none[0], m[1] - none[1], m[2] - none[2], (m[3] - none[3]) / 1e6])
	get_viewport().get_texture().get_image().save_png(Args.text("out", "user://bench_traffic") + ".png")
	get_tree().quit()


func _place(world: World, at: Transform3D, what: String) -> Array[Node3D]:
	var made: Array[Node3D] = []
	for i in (40 if what == "street" else 30):
		var x: float = [0.0, -3.4][i % 2] if what == "street" else [0.0, -3.4, 3.4][i % 3]
		var ahead: float = 10.0 + float(i / 2) * 12.0 if what == "street" else 9.0 + float(i / 3) * 5.7
		var copy := VehicleModel.light(IDS[i % IDS.size()], VehicleOptions.PAINTS[(i * 5) % VehicleOptions.PAINTS.size()][1])
		var car: Node3D = copy["root"]
		var p := at.origin - at.basis.z * ahead + at.basis.x * x
		p.y = float(world.gen.surface_at(p.x + world.origin_x, p.z + world.origin_z)[6])
		world.add_child(car)
		car.global_transform = Transform3D(at.basis * Basis(Vector3.UP, PI if x < 0.0 else 0.0), p)
		if VehicleModel.has_method("glow") and world.atmosphere.is_dark():
			var glow: MeshInstance3D = (VehicleModel as GDScript).call("glow", copy)
			glow.visible = true
			car.add_child(glow)
		made.append(car)
	return made


## Milliseconds on the graphics chip and in the renderer, draw calls and triangles, over four seconds.
func _measure() -> Array:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for i in 60:
		await get_tree().process_frame
	var sum := [0.0, 0.0, 0.0, 0.0]
	var n := 0
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		sum[0] += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		sum[1] += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		sum[2] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		sum[3] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		n += 1
	return sum.map(func(x: float) -> float: return x / maxf(n, 1.0))


func _mean(list: Array) -> Array:
	var out := [0.0, 0.0, 0.0, 0.0]
	for one: Array in list:
		for k in 4:
			out[k] += float(one[k]) / list.size()
	return out
