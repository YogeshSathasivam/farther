extends SceneTree
# Handbrake flick on keys, stability control off and on: does the steering help catch it?
func _initialize() -> void: _go.call_deferred()
func _go() -> void:
	await process_frame
	var C := root.get_node("Controls")
	for id: String in ["hatchback", "coupe", "muscle", "supercar", "pickup", "truck"]:
		for aid: float in [0.0, 1.0]:
			var s: Node = load("res://game/drive_session.gd").new()
			root.add_child(s)
			root.get_node("Settings").put_base("drive/esc", aid)
			s.start({"scene": "track", "vehicle": id})
			var v = s.vehicle
			v.place(Transform3D(Basis.IDENTITY, Vector3(1100, 0.05, 1200)))
			C.script_input = {"throttle": 1.0}
			var n := 0
			while v.speed_kmh() < 75.0 and n < 4000:
				await physics_frame
				n += 1
			var most := 0.0
			var over := -1.0
			for i in 120 * 7:
				var t := i / 120.0
				C.script_input = {"throttle": 0.3 if t > 0.9 else 0.0, "steer": 1.0 if t < 0.7 else 0.0, "handbrake": 1.0 if t > 0.25 and t < 0.75 else 0.0}
				await physics_frame
				var lv: Vector3 = v.global_transform.basis.inverse() * v.linear_velocity
				var sl := absf(rad_to_deg(atan2(lv.x, -lv.z))) if v.linear_velocity.length() > 3.0 else 0.0
				most = maxf(most, sl)
				if sl > 8.0: over = t
			print("%-10s esc %.0f: slid to %5.1f degrees, last past 8 degrees at %.1f s, %.0f km/h at the end" % [id, aid, most, over, v.speed_kmh()])
			s.queue_free()
			await physics_frame
	quit(0)
