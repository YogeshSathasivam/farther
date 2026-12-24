extends SceneTree
## Drives set inputs over the test track, prints where each vehicle ends up to many digits and how long a physics
## step takes. Run before and after a change to the solver: the same numbers mean the same behaviour.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 -s tests/probes/step_trace.gd

func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var controls := root.get_node("Controls")
	for id: String in VehicleSpecs.ORDER:
		var s: Node = load("res://game/drive_session.gd").new()
		root.add_child(s)
		s.start({"scene": "track", "vehicle": id})
		var v = s.vehicle
		s.driver.set_physics_process(false)
		controls.script_input = {}
		var sum := 0.0
		for i in 120 * 14:
			var t := i / 120.0
			v.in_throttle = 1.0 if t < 8.0 else 0.0
			v.in_brake = 0.7 if t > 11.0 else 0.0
			v.in_handbrake = 1.0 if t > 9.6 and t < 10.0 else 0.0
			v.in_steer = 0.12 * sin(t * 1.3) if t > 4.0 else 0.0
			await physics_frame
			sum += v.speed
		# The step on its own: the fastest of many short batches, so other work on the machine does not count.
		var each := 1e9
		var start := 0
		for batch in 60:
			start = Time.get_ticks_usec()
			for i in 50:
				v._physics_process(1.0 / 120.0)
			each = minf(each, (Time.get_ticks_usec() - start) / 50.0)
		print("%-10s %.4f %.4f %.4f  path %.3f  step %.1f us" % [id, v.global_position.x, v.global_position.y, v.global_position.z, sum / 120.0, each])
		s.queue_free()
		await physics_frame
	quit(0)
