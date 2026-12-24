extends SceneTree
## Prints a launch trace for one vehicle. Usage: -s tests/probes/trace.gd -- coupe 0 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "coupe"
	var wet := float(args[1]) if args.size() > 1 else 0.0
	var snow := float(args[2]) if args.size() > 2 else 0.0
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
	v.apply_settings(1.0, 1.0, 1.0, true, true, false)
	v.wetness = wet
	v.snow_cover = snow
	v.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 0.0)))
	for i in 240:
		await physics_frame
	v.in_throttle = 1.0
	print("  t    km/h   rpm  g  thr  tc esc  clu   srRL   srRR   yaw   head")
	for i in int(14.0 * 120.0):
		await physics_frame
		if i % 30 == 0:
			var o := v.out
			print("%5.2f %6.1f %5.0f %2d %4.2f %2d %2d %5.2f %6.2f %6.2f %5.2f %6.1f" % [i / 120.0, v.speed_kmh(), v.rpm, v.gear, o[15], o[11], o[12], o[13], v.wheel_value(2, 1), v.wheel_value(3, 1), o[21], rad_to_deg(v.global_transform.basis.get_euler().y)])
	quit(0)
