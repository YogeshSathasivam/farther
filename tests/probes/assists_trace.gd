extends SceneTree
func _initialize() -> void: _go.call_deferred()
func _go() -> void:
	await process_frame
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20000.0, 1.0, 20000.0)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	body.set_meta("surface", 0)
	root.add_child(body)
	for id: String in ["hatchback", "coupe", "muscle", "supercar", "truck"]:
		for wet: float in [0.0, 1.0]:
			var v := Vehicle.new()
			root.add_child(v)
			v.setup(id)
			v.apply_settings(1.0, 1.0, 1.0, true, true, false)
			v.wetness = wet
			v.place(Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0)))
			for i in 120: await physics_frame
			v.in_throttle = 1.0
			var tc := 0; var tt := 0; var last := 0.0; var jerk := 0.0; var lv := 0.0; var la := 0.0; var rough := 0.0
			for i in 840:
				await physics_frame
				var o := v.out[Vehicle.O_TC]
				tc += 1 if o > 0.5 else 0
				tt += 1 if o != last else 0
				last = o
				var a := (v.speed - lv) * 120.0
				if i > 60: rough += absf(a - la)
				la = a; lv = v.speed
			var top := v.speed_kmh()
			v.in_throttle = 0.0
			v.in_brake = 1.0
			var ab := 0; var at := 0; last = 0.0; var n := 0; var br := 0.0
			while v.speed_kmh() > 8.0:
				await physics_frame
				n += 1
				var o := v.out[Vehicle.O_ABS]
				ab += 1 if o > 0.5 else 0
				at += 1 if o != last else 0
				last = o
				var a := (v.speed - lv) * 120.0
				if n > 40: br += absf(a - la)
				la = a; lv = v.speed
			print("%-10s wet %.0f  TC on %3d%% switches %3d  accel ripple %.2f m/s2 per tick, %3.0f km/h | ABS on %3d%% switches %3d ripple %.2f, %.1f s" % [id, wet, tc * 100 / 840, tt, rough / 780.0, top, ab * 100 / n, at, br / maxi(n - 40, 1), n / 120.0])
			v.queue_free()
			await physics_frame
	quit(0)
