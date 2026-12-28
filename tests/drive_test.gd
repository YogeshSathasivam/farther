extends Node
## A long unattended drive through the open world on autodrive, faster than
## real time, checking that the car stays on the road and the world keeps up.
##   godot --headless --fixed-fps 30 --path . res://tests/drive_test.tscn -- --minutes=10 --vehicle=coupe
## --late lets the world load while the car drives, as in the game; with --fixed-fps 13 it is a slow machine.

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


var touched: Array[String] = []


func _run() -> void:
	await get_tree().process_frame
	var minutes := Args.number("minutes", 5.0)
	# This test is about the car and the road; traffic has its own test.
	Traffic.apply_preset(Args.text("traffic", "empty"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", -1))})
	var world: World = session.world
	world.sync_loading = not Args.has("late")
	session.driver.autodrive_on = true
	# The weather has to be set, not just the road state, or the sky dries it out again.
	if Args.has("wet") or Args.has("snow"):
		if world.atmosphere != null:
			world.atmosphere.set("dynamic_weather", false)
			world.atmosphere.call("set_weather", "snow" if Args.has("snow") else "rain")
		world.wetness = 0.0 if Args.has("snow") else 1.0
		world.snow_cover = 1.0 if Args.has("snow") else 0.0
	var watch := SmoothWatch.new(session, 15)
	get_tree().root.add_child(watch)
	var v := session.vehicle
	var total := 0.0
	var stuck := 0.0
	var worst_stuck := 0.0
	var off_road := 0.0
	var top := 0.0
	var flips := 0
	var recoveries := 0
	var max_lat := 0.0
	var speeding := 0.0 # seconds well over the limit of the road that it is really on
	var worst_over := ""
	var on := RoadCursor.new()
	on.roads = world.roads
	var ticks := int(minutes * 60.0 * 120.0)
	var last_report := 0
	var t0 := Time.get_ticks_msec()
	v.contact_monitor = true
	v.max_contacts_reported = 6
	v.body_entered.connect(func(what: Node) -> void:
		if touched.size() > 20:
			return
		var state := PhysicsServer3D.body_get_direct_state(v.get_rid())
		for k in state.get_contact_count():
			if state.get_contact_collider_object(k) == what:
				var at := state.get_contact_local_position(k)
				var up := what.get_parent()
				touched.append("%s of %s in %s at (%.1f, %.1f, %.1f), facing %s, push %.0f, %.0f km/h" % [what.name, up.name, up.get_parent().name, at.x + world.origin_x, at.y, at.z + world.origin_z, state.get_contact_local_normal(k), state.get_contact_impulse(k).length(), v.speed_kmh()])
				print("  touches ", touched[-1])
				break)
	for i in ticks:
		await get_tree().physics_frame
		if not is_instance_valid(session.vehicle):
			break
		v = session.vehicle
		var dt := 1.0 / 120.0
		total += absf(v.speed) * dt
		top = maxf(top, v.speed_kmh())
		if absf(v.speed) < 1.0:
			stuck += dt
			if (Args.has("verbose") or stuck > 8.0) and i % 120 == 0:
				var up := v.global_transform.basis
				print("  stopped %.0f s at t=%.0f: speed %.2f, throttle %.2f brake %.2f steer %.2f, gear %d rpm %.0f, wheel spin %s, slope %.0f%%, on %s" % [stuck, i / 120.0, v.speed, v.in_throttle, v.in_brake, v.in_steer, v.gear, v.rpm, v.wheel_spin, -up.z.y * 100.0, v.wheel_surface])
			worst_stuck = maxf(worst_stuck, stuck)
			if stuck > 12.0:
				recoveries += 1
				session.driver.recover()
				stuck = 0.0
		else:
			stuck = 0.0
		if v.global_transform.basis.y.y < 0.3:
			flips += 1
			session.driver.recover()
		if i % 24 == 0 and i > 240 and on.seat(v.global_position, -v.global_transform.basis.z, 20.0):
			if v.speed_kmh() > on.speed_limit() * 1.2 + 5.0:
				if speeding == 0.0:
					worst_over = " first at %.0f s, (%.0f, %.0f): %.0f km/h where %.0f is allowed" % [i / 120.0, v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, v.speed_kmh(), on.speed_limit()]
				speeding += 0.2
		if i % 12 == 0:
			var s := world.gen.surface_at(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
			if Args.has("trace") and i / 120.0 > Args.number("trace", 0.0) and i / 120.0 < Args.number("trace", 0.0) + Args.number("for", 8.0):
				var auto: Autodrive = session.driver.get("autodrive")
				print("  t=%.1f at (%.1f, %.1f, %.1f) speed %.0f km/h (wants %.0f), steer %.2f thr %.2f brk %.2f, from centre %.1f m of %.1f, yaw rate %.2f, slope %.0f%%, wheels on %s, wind %s" % [i / 120.0, v.global_position.x + world.origin_x, v.global_position.y, v.global_position.z + world.origin_z, v.speed_kmh(), (auto.target_speed * 3.6) if auto != null else -1.0, v.in_steer, v.in_throttle, v.in_brake, s[2], s[3], v.angular_velocity.y, -v.global_transform.basis.z.y * 100.0, v.wheel_surface, v.wind])
				if auto != null:
					print("      on %s, %.1f from its middle, wants %.1f, %.0f m to the junction%s" % [auto.cursor.key, auto._lateral, auto.lane_wanted(), auto.cursor.to_junction(), "" if auto.turn == null else ", in a turn to %s at %.1f of %.0f m, %.1f beside it, %s" % [auto.turn.to, auto._turn_s, auto.turn.length, auto.turn.beside(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, auto._turn_s), "turning back" if auto.turn.awkward else "way %d" % auto.turn.way]])
			if s[1] >= 0.0:
				max_lat = maxf(max_lat, absf(s[2]) - s[3])
			if int(s[0]) > 1:
				if off_road == 0.0:
					print("  first left the road at t=%.0f s, %.0f km/h" % [i / 120.0, v.speed_kmh()])
				off_road += dt * 12.0
		if Args.has("shot") and i == int(Args.number("shot", 0.0) * 120.0):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://tests/output/drive_%d.png" % int(Args.number("shot", 0.0)))
		if i - last_report >= 120 * 60:
			last_report = i
			print("    %2d min: %.1f km, %.0f km/h, %s, origin shifts %d, cells %d" % [i / 7200, total / 1000.0, v.speed_kmh(), world.describe(v.global_position), world.shifts, world.gen.get_cached_cell_count()])
	var real := (Time.get_ticks_msec() - t0) / 1000.0
	print("Drove %.1f km in %.0f simulated minutes (%.0f s real). Average %.0f km/h, top %.0f km/h." % [total / 1000.0, minutes, real, total / 1000.0 / (minutes / 60.0), top])
	# Deep snow on a gravel track is 30 km/h country, and that is right.
	var pace := 0.4 if Args.has("snow") else 0.6
	var going := minutes - 0.35 # it gets away from a stand, and one red light is nobody's fault
	check(total / 1000.0 > going * pace, "covers ground (%.2f km, more than %.2f)" % [total / 1000.0, going * pace])
	check(world.falls == 0, "never fell through the world (%d)" % world.falls)
	check(flips == 0, "never rolled over (%d)" % flips)
	print("Road state at the end: wetness %.2f, snow %.2f" % [world.wetness, world.snow_cover])
	check(recoveries == 0, "never got stuck (%d times, longest stop %.0f s)" % [recoveries, worst_stuck])
	check(off_road < minutes * 60.0 * 0.02, "stayed on the road (%.0f s off it, furthest %.1f m past the edge)" % [off_road, max_lat])
	check(speeding < 1.5, "keeps to the speed limit (%.1f s well over it%s)" % [speeding, worst_over])
	check(world.shifts > 0 or total < 1500.0, "origin moved with the car (%d times)" % world.shifts)
	check(watch.found.is_empty(), "nothing is smoothed twice%s" % ("" if watch.found.is_empty() else ": " + ", ".join(watch.found.keys())))
	print("DRIVE TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
