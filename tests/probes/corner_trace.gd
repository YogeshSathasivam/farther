extends SceneTree
## Prints tyre loads and forces in a steady corner. Usage: -s tests/probes/corner_trace.gd -- supercar 0.25

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "supercar"
	var steer := float(args[1]) if args.size() > 1 else 0.25
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20000.0, 1.0, 20000.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	root.add_child(body)
	var v := Vehicle.new()
	root.add_child(v)
	v.setup(id)
	v.apply_settings(1.0, 1.0, 0.0, true, true, false)
	v.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 0.0)))
	v.in_throttle = 1.0
	while v.speed_kmh() < 80.0:
		await physics_frame
	print("  t   km/h  latg  roll |  load FL FR RL RR      | slip angle deg FL FR RL RR | fy FL FR RL RR")
	for i in int(8.0 * 120.0):
		v.in_steer = minf(steer, i / 120.0 * 0.3)
		v.in_throttle = 0.5 if v.speed_kmh() < 80.0 else 0.0
		await physics_frame
		if i % 60 == 0:
			var lat := absf(v.out[Vehicle.O_YAW] * v.speed) / 9.81
			var roll := rad_to_deg(asin(v.global_transform.basis.x.y))
			var s := "%5.2f %5.1f %5.2f %5.1f |" % [i / 120.0, v.speed_kmh(), lat, roll]
			for w in 4:
				s += " %5.0f" % v.wheel_value(w, 3)
			s += " |"
			for w in 4:
				s += " %5.1f" % rad_to_deg(v.wheel_value(w, 2))
			s += " |"
			for w in 4:
				s += " %6.0f" % v.wheel_value(w, 9)
			print(s)
	quit(0)
