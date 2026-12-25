extends Node
## A town has cars on its streets from the first picture on, and none of them appears or vanishes in plain sight.
## Counts the cars the driver can see when the loading screen lifts, and 5, 10 and 20 seconds later.
##   tools/godot_run.sh 280 --headless --fixed-fps 30 res://tests/busy_streets_test.tscn
## --start= and --seed= look at one place only; --verbose lists every car that came or went in sight.

const PLACES := [[7, 20261224, "a city"], [6, 20261224, "a town"], [7, 2, "another city"]]
const TIMES := [0.0, 5.0, 10.0, 20.0]
const SIGHT := 330.0 # from here on a car is five pixels wide, and fades in

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("realistic")
	if Args.has("start"):
		await _look(int(Args.number("start", 7)), int(Args.number("seed", 20261224)), "start %d" % int(Args.number("start", 7)))
	else:
		for p: Array in PLACES:
			await _look(p[0], p[1], p[2])
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _seen(world: World, eye: Vector3, facing: Vector3, p: Vector3, reach: float) -> bool:
	var to := p + Vector3(0.0, 1.0, 0.0) - eye
	if to.length() > reach or to.normalized().dot(facing) < 0.72: # 88 degrees across
		return false
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + to, 1 | 4)).is_empty()


func _look(start: int, world_seed: int, what: String) -> void:
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": world_seed, "start": start, "time": 15.0, "weather": "fair"})
	var world: World = session.world
	world.atmosphere.set("dynamic_weather", false)
	world.atmosphere.set("time_speed", 0.0)
	var traffic: Traffic = world.get("traffic")
	# As the loading screen does it: the country comes from other threads, bit by bit.
	var quiet := 0
	var frames := 0
	var began := Time.get_ticks_msec()
	while quiet < 30 and Time.get_ticks_msec() - began < 60000:
		quiet = quiet + 1 if world.is_ready() else 0
		frames += 1
		await get_tree().process_frame
		OS.delay_msec(12) # about sixty looks a second, as in the game
	print("%s: ready after %d frames, %s" % [what, frames, world.ready_report()])
	world.sync_loading = true # from here on time runs faster than the clock
	session.driver.autodrive_on = true
	var known := {}
	var counts: Array[int] = []
	var came := 0
	var went := 0
	var next := 0
	for i in int(TIMES[-1] * 120.0) + 1:
		await get_tree().physics_frame
		var v := session.vehicle
		var camera := get_viewport().get_camera_3d()
		var facing := -camera.global_transform.basis.z
		var eye := camera.global_position
		var now := {}
		for c in traffic.cars:
			if c.temporary:
				now[c.get_instance_id()] = c.global_position
		if i > 0:
			for id: int in now:
				if not known.has(id) and _seen(world, eye, facing, now[id], SIGHT):
					came += 1
					if Args.has("verbose"):
						var c := instance_from_id(id) as TrafficCar
						print("    came in sight %.0f m away at %.1f s: %s at %s, the player at %s, camera at %s, road %s, %.0f m to its junction, state %d, %.0f km/h" % [eye.distance_to(now[id]), i / 120.0, c.spec.get("name", "?"), now[id], v.global_position, get_viewport().get_camera_3d().global_position, c.cursor.key, c.cursor.to_junction(), c.state, c.speed * 3.6])
			for id: int in known:
				if not now.has(id) and _seen(world, eye, facing, known[id], SIGHT):
					went += 1
					if Args.has("verbose"):
						print("    went in sight %.0f m away at %.1f s" % [eye.distance_to(known[id]), i / 120.0])
		known = now
		if next < TIMES.size() and i >= int(TIMES[next] * 120.0):
			var seen := 0
			var near := 0
			for id: int in now:
				if _seen(world, eye, facing, now[id], 300.0):
					seen += 1
				if eye.distance_to(now[id]) < 300.0:
					near += 1
			counts.append(seen)
			print("  %4.0f s: %d cars in view, %d within 300 m, %d on the road of %d wanted, %s, %.0f km/h" % [TIMES[next], seen, near, now.size(), traffic._target_count(), "built up" if traffic._player_cursor.valid() and traffic._player_cursor.built_up() else "open country", v.speed_kmh()])
			next += 1
	check(counts.min() >= 1, "%s: there is always a car in view (%s)" % [what, str(counts)])
	check(counts.reduce(func(a: int, b: int) -> int: return a + b, 0) >= counts.size() * 3, "%s: three or more in view on average" % what)
	check(came == 0, "%s: no car appears in plain sight (%d)" % [what, came])
	check(went == 0, "%s: no car vanishes in plain sight (%d)" % [what, went])
	session.queue_free()
	for i in 10:
		await get_tree().process_frame
