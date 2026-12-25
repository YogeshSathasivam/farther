extends Node
## The drive on which autodrive once went straight over the island of a roundabout: from start 7, with a car, a bus
## and a lorry with a trailer. No wheel may leave the tarmac and all must go round the right way.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/ring_test.tscn -- [--vehicle=coupe] [--trace]
## With a window and --pictures it saves tests/output/ring_<vehicle>_<n>.png, seen from straight above.

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	for id: String in ([Args.text("vehicle")] if Args.has("vehicle") else ["coupe", "bus", "lorry"]):
		await _drive(id)
	print("RING TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _drive(id: String) -> void:
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": id, "seed": 20261224, "start": 7, "trailer": "box" if id == "lorry" else ""})
	var world: World = session.world
	world.sync_loading = true
	var ruler := TarmacRuler.new(world)
	session.driver.autodrive_on = true
	var v := session.vehicle
	var eye: Camera3D = null
	if Args.has("pictures"):
		eye = Camera3D.new()
		eye.projection = Camera3D.PROJECTION_ORTHOGONAL
		eye.size = 84.0
		eye.far = 400.0
		add_child(eye)
		if session.hud != null:
			session.hud.visible = false
	var ring := {}
	var was := Vector2.ZERO
	var round := 0.0 # degrees gone round it, to the left is positive
	var past := 0.0
	var where := ""
	var top := 0.0
	var wedged := 0.0
	var shot := 0
	var next_shot := 0.0
	var t := 0.0
	for i in 60 * 120:
		await get_tree().physics_frame
		t = i / 120.0
		var here := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		if ring.is_empty() and i % 30 == 0:
			for n: Dictionary in world.roads.nodes.values():
				if int(n["control"]) == 3 and here.distance_to(Vector2(float(n["x"]), float(n["z"]))) < 75.0:
					ring = n
		wedged = wedged + 1.0 / 120.0 if absf(v.speed) < 0.5 else 0.0
		if i % 6 == 0 and i > 60:
			for body: Node3D in [v, v.trailer]:
				if body == null:
					continue
				var rays: PackedFloat32Array = body.get("ray_setup")
				for w in rays.size() / 6:
					var q: Vector3 = body.global_transform * Vector3(rays[w * 6], 0.0, rays[w * 6 + 2])
					var out: float = ruler.past(q.x + world.origin_x, q.z + world.origin_z)[0]
					if out > past:
						past = out
						where = " with %s %d at (%.1f, %.1f), %.0f km/h, %.1f s" % ["wheel" if body == v else "trailer wheel", w, q.x + world.origin_x, q.z + world.origin_z, v.speed_kmh(), t]
		if ring.is_empty():
			continue
		var middle := Vector2(float(ring["x"]), float(ring["z"]))
		var at := here - middle
		if at.length() < 45.0:
			if was != Vector2.ZERO:
				round -= rad_to_deg(was.angle_to(at))
			was = at
			top = maxf(top, v.speed_kmh())
			if Args.has("trace") and i % 60 == 0:
				print("      %.1f s: %.1f m from the middle, %.0f degrees round, %.0f km/h, steer %.2f" % [t, at.length(), round, v.speed_kmh(), v.in_steer])
			if eye != null and t >= next_shot:
				next_shot = t + (1.6 if id == "coupe" else 2.4)
				eye.global_position = Vector3(middle.x - world.origin_x, v.global_position.y + 150.0, middle.y - world.origin_z)
				eye.global_rotation = Vector3(-PI * 0.5, 0.0, 0.0)
				eye.make_current()
				await RenderingServer.frame_post_draw
				if shot == 0:
					await RenderingServer.frame_post_draw # the first is still seen by the camera before
				get_viewport().get_texture().get_image().save_png("res://tests/output/ring_%s_%02d.png" % [id, shot])
				shot += 1
		elif was != Vector2.ZERO and at.length() > 60.0:
			break
		if wedged > 15.0:
			break
	check(was != Vector2.ZERO, "%s: comes to the roundabout" % id)
	check(was.length() > 40.0 and wedged < 15.0 and round * RoadCursor.side > 25.0, "%s: goes round it the right way and out again (%.0f degrees round, %.0f s, up to %.0f km/h)" % [id, round, t, top])
	check(past < 0.12, "%s: no wheel on the island or over a kerb (at most %.2f m past the tarmac%s)" % [id, past, where])
	if eye != null:
		eye.queue_free()
	session.queue_free()
	for i in 10:
		await get_tree().process_frame
