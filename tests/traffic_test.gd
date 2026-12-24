extends Node
## Drives through traffic on autodrive, faster than real time, and checks that
## the traffic keeps flowing: no pile-ups, no cars driving through each other,
## nobody stuck for long.
##   godot --headless --fixed-fps 30 --path . res://tests/traffic_test.tscn -- --minutes=10 --preset=realistic --start=6
## --stand keeps the player parked (to watch one place); --time=, --wet, --snow set the conditions.

var failures := 0
var impacts := 0
var hard_impacts := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	var minutes := Args.number("minutes", 5.0)
	var preset := Args.text("preset", "realistic")
	Traffic.apply_preset(preset)
	if Args.has("density"):
		Settings.put("traffic/density", Args.number("density", 0.5))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", -1)), "time": Args.number("time", 13.0), "weather": "fair"})
	var world: World = session.world
	world.sync_loading = true
	var stand := Args.has("stand")
	session.driver.autodrive_on = not stand
	if world.atmosphere != null:
		world.atmosphere.set("dynamic_weather", false)
		world.atmosphere.set("time_speed", 0.0)
		if Args.has("wet") or Args.has("snow"):
			world.atmosphere.call("set_weather", "snow" if Args.has("snow") else "rain")
			world.wetness = 0.0 if Args.has("snow") else 1.0
			world.snow_cover = 1.0 if Args.has("snow") else 0.0
	var traffic: Traffic = world.get("traffic")
	if traffic == null:
		print("no traffic in this world")
		get_tree().quit(1)
		return
	session.vehicle.impact.connect(func(dv: float) -> void:
		impacts += 1
		if dv > 3.0:
			hard_impacts += 1
			if Args.has("verbose"):
				print("  player hit something: %.1f m/s at %.0f km/h, %s" % [dv, session.vehicle.speed_kmh(), world.describe(session.vehicle.global_position)]))
	var v := session.vehicle
	var total := 0.0
	var samples := 0
	var cars_sum := 0.0
	var speed_sum := 0.0
	var moving_sum := 0.0
	var overlap_seconds := 0.0
	var worst_jam := 0.0
	var most := 0
	var player_stuck := 0.0
	var player_worst := 0.0
	var recoveries := 0
	var ticks := int(minutes * 60.0 * 120.0)
	var t0 := Time.get_ticks_msec()
	for i in ticks:
		await get_tree().physics_frame
		if not is_instance_valid(session.vehicle):
			break
		v = session.vehicle
		var dt := 1.0 / 120.0
		total += absf(v.speed) * dt
		if not stand:
			if absf(v.speed) < 0.5:
				player_stuck += dt
				player_worst = maxf(player_worst, player_stuck)
				if player_stuck > 90.0:
					recoveries += 1
					if Args.has("verbose"):
						print("  player stuck at t=%.0f, %s" % [i / 120.0, world.describe(v.global_position)])
					session.driver.recover()
					player_stuck = 0.0
			else:
				player_stuck = 0.0
		if i % 60 == 0:
			var moving := 0
			var n := 0
			var sum := 0.0
			var cars := traffic.cars
			for a in cars.size():
				var c := cars[a]
				if not c.is_moving_traffic():
					continue
				n += 1
				sum += c.speed
				if c.speed > 1.0:
					moving += 1
				if Args.has("verbose") and c.stopped_for > 20.0 and fmod(c.stopped_for, 10.0) < 0.5:
					var j: Dictionary = traffic.junctions.get(c.cursor.junction_ahead(), {})
					var lead_name := "nothing"
					if c.lead == v:
						lead_name = "the player"
					elif c.lead is TrafficCar:
						lead_name = "%s (state %d, %.0f km/h, waiting %s)" % [c.lead.spec_id, c.lead.state, c.lead.speed * 3.6, c.lead.waiting]
					print("  stopped %.0f s at t=%.0f: %s on class %d, %.0f m from the player, junction in %.0f m (type %d, signal %d), waiting %s, has lock %s, holders %d, behind %s at %.1f m, stop gap %.1f, allowed %.1f, passing %s" % [c.stopped_for, i / 120.0, c.spec_id, c.cursor.road_class(), c.global_position.distance_to(v.global_position), c.cursor.to_junction(), int(world.roads.nodes.get(c.cursor.junction_ahead(), {}).get("type", -1)), traffic.signal_state(c.cursor.junction_ahead(), c.cursor.key), c.waiting, c.has_lock, (j.get("holders", []) as Array).size(), lead_name, c.lead_gap, c.stop_gap, c.allowed, c.passing])
				if not c.waiting or traffic.signal_state(c.cursor.junction_ahead(), c.cursor.key) < 0:
					worst_jam = maxf(worst_jam, c.stopped_for)
				for b in range(a + 1, cars.size()):
					var o := cars[b]
					if not o.is_moving_traffic():
						continue
					var d := c.global_position - o.global_position
					if absf(d.y) < 2.0 and Vector2(d.x, d.z).length() < 1.9:
						overlap_seconds += 0.5
						if Args.has("verbose"):
							print("  overlap at t=%.0f: %s (%.0f km/h, junction in %.0f m) and %s (%.0f km/h, junction in %.0f m), %.1f m apart" % [i / 120.0, c.spec_id, c.speed * 3.6, c.cursor.to_junction(), o.spec_id, o.speed * 3.6, o.cursor.to_junction(), d.length()])
			samples += 1
			cars_sum += n
			speed_sum += sum / maxf(n, 1.0)
			moving_sum += float(moving) / maxf(n, 1.0)
			most = maxi(most, n)
		if i % (120 * 60) == 0 and i > 0:
			print("    %2d min: %.1f km, player %.0f km/h in %s, %d vehicles (%d parked or wrecked), signals %d, stats %s" % [i / 7200, total / 1000.0, v.speed_kmh(), world.describe(v.global_position), traffic.cars.size(), traffic.cars.size() - traffic.moving_count(), traffic.signals.size(), traffic.stats])
	var real := (Time.get_ticks_msec() - t0) / 1000.0
	var s := traffic.stats
	print("Traffic preset %s for %.0f simulated minutes (%.0f s real). Player drove %.1f km." % [preset, minutes, real, total / 1000.0])
	print("On average %.1f vehicles on the road (most %d), %.0f km/h, %.0f%% moving. Spawned %d, left behind %d, removed as stuck %d, wrecked by the player %d, junction crossings %d." % [cars_sum / maxf(samples, 1.0), most, speed_sum / maxf(samples, 1.0) * 3.6, moving_sum / maxf(samples, 1.0) * 100.0, s["spawned"], s["removed_far"], s["removed_stuck"], s["wrecks"], s["passed_junctions"]])
	if preset != "empty":
		check(int(s["spawned"]) > 5, "traffic appears (%d vehicles)" % s["spawned"])
		check(moving_sum / maxf(samples, 1.0) > 0.6, "most traffic is moving (%.0f%%)" % (moving_sum / maxf(samples, 1.0) * 100.0))
	check(worst_jam < 60.0, "nobody stuck away from a red light (longest stop %.0f s)" % worst_jam)
	check(int(s["removed_stuck"]) <= int(minutes / 10.0), "no gridlock cleared by force (%d)" % s["removed_stuck"])
	check(overlap_seconds <= minutes * 0.1, "vehicles do not drive through each other (%.1f s of overlap)" % overlap_seconds)
	if not stand:
		check(hard_impacts <= int(minutes / 10.0), "autodrive does not crash into traffic (%d hard knocks of %d touches)" % [hard_impacts, impacts])
		check(recoveries == 0, "the player is never stuck in traffic (%d times, longest stop %.0f s)" % [recoveries, player_worst])
		check(total / 1000.0 > minutes * 0.35, "the player gets somewhere (%.1f km)" % (total / 1000.0))
	check(world.falls == 0, "never fell through the world (%d)" % world.falls)
	print("TRAFFIC TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
