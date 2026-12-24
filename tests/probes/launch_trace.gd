extends SceneTree
## Prints a full-throttle launch step by step, for tuning.
##   tools/godot_run.sh 30 --headless --fixed-fps 30 -s tests/probes/launch_trace.gd -- --vehicle=coupe


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20000.0, 1.0, 20000.0)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	ground.set_meta("surface", 0)
	root.add_child(ground)
	var v := Vehicle.new()
	root.add_child(v)
	v.setup(Args.text("vehicle", "coupe"))
	v.apply_settings(1.0, Args.number("tc", 1.0), 1.0, true, true, false)
	v.place(Transform3D.IDENTITY)
	for i in 120:
		await physics_frame
	v.in_throttle = 1.0
	var last := 0.0
	for i in int(Args.number("seconds", 7.0) * 120.0):
		await physics_frame
		if i % 24 == 23:
			print("t=%.1f  %5.1f km/h  %.2f g  gear %d%s  rpm %4.0f  clutch %.2f  throttle %.2f  slip F %.2f R %.2f  load R %.0f N  pitch %.1f" % [(i + 1) / 120.0, v.speed_kmh(), (v.speed - last) / 0.2 / 9.81, v.gear, "*" if v.out[20] > 0.5 else " ", v.rpm, v.out[13], v.out[15], v.wheel_value(0, 1), v.wheel_value(2, 1), v.wheel_value(2, 3), rad_to_deg(asin(-v.global_transform.basis.z.y))])
			last = v.speed
	quit()
