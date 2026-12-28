extends Node
## How much of the rear tyres does the player see from the chase camera? Sends rays from the camera to the tread, says in
## centimetres how high above the road the lowest part of the body begins to hide it, and takes a picture with the sun
## behind the car and one with the sun in front.
##   tools/godot_run.sh 400 --windowed --resolution 1280x720 res://tools/art/look_tyres.tscn -- --quit=390 --out=/path/prefix [--vehicles=coupe|all] [--start=5]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	var all := Args.text("vehicles", "all")
	var ids: PackedStringArray = PackedStringArray(VehicleSpecs.ORDER) if all == "all" else all.split(",")
	Settings.sandbox = true
	Settings.put("traffic/density", 0.0)
	Settings.put("graphics/preset", Args.text("preset", "high"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": ids[0], "seed": 20261224, "start": int(Args.number("start", 5)), "time": 13.0, "weather": "fair", "season": "summer"})
	session.hud.hidden_for_photo = true
	var a: Atmosphere = session.world.atmosphere
	a.dynamic_weather = false
	a.time_speed = 0.0
	a.attributes.auto_exposure_speed = 12.0
	var until := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < until and not session.world.is_ready():
		await get_tree().process_frame
	var home := session.vehicle.global_transform
	# The hours at which the sun stands most behind the car and most in front of it, not too low.
	var hours := {"behind": 13.0, "front": 13.0}
	var best := {"behind": -2.0, "front": -2.0}
	for i in 45:
		a.time_hours = 7.0 + i * 0.25
		for k in 3:
			await get_tree().process_frame
		var shine := -a.sun_dir
		if shine.y > -0.3:
			continue
		var along := Vector2(shine.x, shine.z).normalized().dot(Vector2(-home.basis.z.x, -home.basis.z.z).normalized())
		for k: String in hours:
			var score := along if k == "behind" else -along
			if score > float(best[k]):
				best[k] = score
				hours[k] = a.time_hours
	print("sun behind at %.2f (%.2f), in front at %.2f (%.2f)" % [hours["behind"], best["behind"], hours["front"], best["front"]])
	for id in ids:
		if id != session.vehicle.spec_id:
			session.spawn_vehicle(id, home)
		var v: Vehicle = session.vehicle
		session.driver.active = false
		session.driver.set_physics_process(false)
		v.frozen_input = false
		v.in_handbrake = 1.0
		for i in 150:
			await get_tree().physics_frame
		for kind: String in hours:
			a.time_hours = hours[kind]
			session.rig.set_mode(0)
			session.rig.snap()
			session.rig.camera.current = true
			for i in 60:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if Args.has("out"):
				get_viewport().get_texture().get_image().save_png("%s_%s_%s.png" % [Args.text("out", "tyres"), id, kind])
		_measure(id, v, session.visual, session.rig.camera.global_position)
	get_tree().quit(0)


## From the camera to the tread, over its width, a centimetre at a time upwards until something is in the way.
func _measure(id: String, v: Vehicle, visual: VehicleVisual, eye: Vector3) -> void:
	var shapes: Array = []
	for mi: MeshInstance3D in visual.body.find_children("*", "MeshInstance3D", true, false):
		if mi.is_visible_in_tree() and mi.mesh != null and not String(mi.name) in ["tyre", "disc", "caliper"]:
			shapes.append([mi.global_transform.affine_inverse(), mi.mesh.generate_triangle_mesh()])
	var said := PackedStringArray()
	var sum := 0.0
	var n := 0
	var radius: float = v.spec["wheel_radius"]
	for i in [v.wheel_count - 2, v.wheel_count - 1]:
		var hub := v.global_transform * v.wheel_drawn_position(i)
		var b := v.global_transform.basis.orthonormalized()
		for across: float in [-0.4, -0.2, 0.0, 0.2, 0.4]:
			var high := 0.0
			for cm in range(1, int(radius * 170.0)):
				var y := cm * 0.01
				var back := sqrt(maxf(radius * radius - (radius - y) * (radius - y), 0.0))
				var p := hub + b.x * across * float(v.spec["wheel_width"]) + b.y * (y - radius) + b.z * (back + 0.004)
				if _hidden(shapes, eye, p):
					break
				high = cm
			said.append("%.0f" % high)
			sum += high
			n += 1
	print("%-10s rear tyre seen, cm above the road: left %s, right %s; middle value %.1f" % [id, " ".join(said.slice(0, 5)), " ".join(said.slice(5)), sum / n])


func _hidden(shapes: Array, from: Vector3, to: Vector3) -> bool:
	for s: Array in shapes:
		var there: Transform3D = s[0]
		if s[1] != null and not (s[1] as TriangleMesh).intersect_segment(there * from, there * to).is_empty():
			return true
	return false
