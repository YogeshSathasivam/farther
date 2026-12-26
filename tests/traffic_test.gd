extends Node
## Drives through traffic on autodrive, faster than real time, and checks that
## the traffic keeps flowing: no pile-ups, no cars driving through each other,
## nobody stuck for long.
##   godot --headless --fixed-fps 30 --path . res://tests/traffic_test.tscn -- --minutes=10 --preset=realistic --start=6
## --stand keeps the player parked (to watch one place), --at=x,z,course begins there; --time=, --wet, --snow set the conditions.

var failures := 0
var impacts := 0
var hard_impacts := 0
var solid := {} # place -> what stood in a lane there


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## Everyone on a road with works on it, for finding out who waits for whom.
func _tell_works(traffic: Traffic, who: TrafficCar) -> void:
	var site: Dictionary = traffic._works[who.cursor.key]
	print("  works on %s: turn %d for %.0f s, %d going round, player in %s, against %s, clear %s, room beyond %s" % [who.cursor.key, site["turn"], traffic.clock - float(site["since"]), (site["holders"] as Array).size(), site["player_in"], site["player_against"], traffic._works_clear(who.cursor.key, site), traffic._works_exit_free(who.cursor.key, site)])
	var pc := traffic._player_cursor
	if pc.valid() and pc.key == who.cursor.key:
		print("      player at %.0f, closed side %s, %.0f km/h, %.0f m to the junction" % [traffic._works_s(site, pc.along()), pc.forward == bool(site["forward"]), traffic.player.speed * 3.6, pc.to_junction()])
	for o in traffic.cars:
		if o.is_moving_traffic() and o.cursor != null and o.cursor.key == who.cursor.key:
			print("      %s at %.0f, closed side %s, %.0f km/h, stopped %.0f s, waits %s, passing %s, at the line %s, %.0f m to the junction, gap %.1f" % [o.spec_id, traffic._works_s(site, o.cursor.along()), o.cursor.forward == bool(site["forward"]), o.speed * 3.6, o.stopped_for, o.works_wait, o.passing, o.waiting, o.cursor.to_junction(), o.lead_gap])


## Twice a second, what autodrive is up to: --trace=80 begins at 80 s and goes on for 45.
func _trace(session: DriveSession, traffic: Traffic, t: float) -> void:
	var v := session.vehicle
	var au: Autodrive = session.driver.autodrive
	var line := "  t=%.1f %.0f km/h, pedals %.2f %.2f, steer %.2f, wants %.0f km/h, off centre %.1f, facing %.2f, pass shift %.1f, hold %s, backing %.1f, to junction %.0f, ahead %s;" % [t, v.speed_kmh(), v.in_throttle, v.in_brake, v.in_steer, au.target_speed * 3.6, float(world_surface(session)[2]), (-v.global_transform.basis.z).dot(au.cursor.tangent()) if au.cursor.valid() else 0.0, au.pass_shift, au.hold_lateral, au._backing, au.cursor.to_junction() if au.cursor.valid() else -1.0, str(traffic.obstacle_for(v))]
	var around: Array = traffic.cars.duplicate()
	around.sort_custom(func(x: TrafficCar, y: TrafficCar) -> bool: return x.global_position.distance_squared_to(v.global_position) < y.global_position.distance_squared_to(v.global_position))
	for k in mini(3, around.size()):
		var o: TrafficCar = around[k]
		var rel := v.global_transform.affine_inverse() * o.global_position
		line += " %s(%d) %.1f ahead %.1f right facing %.1f %.0f km/h;" % [o.spec_id, o.state, -rel.z, rel.x, o.heading.dot(-v.global_transform.basis.z), o.speed * 3.6]
	print(line)


func _call(who: Variant) -> String:
	return "%s %d" % [(who as TrafficCar).spec_id, (who as TrafficCar).get_instance_id() % 1000] if is_instance_valid(who) and who is TrafficCar else "nobody"


## Traffic follows planned lines and feels nothing: does a rail, a post or a wall stand in its way?
func _touch_solid(world: World, c: TrafficCar) -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(c.half_w * 2.0 - 0.4, 0.7, c.length - 0.4)
	var ask := PhysicsShapeQueryParameters3D.new()
	ask.shape = box
	ask.transform = Transform3D(c.global_basis, c.global_position + c.global_basis.y * 0.95)
	ask.collision_mask = 4
	for hit: Dictionary in world.get_world_3d().direct_space_state.intersect_shape(ask, 4):
		var at := Vector2i(roundi((c.global_position.x + world.origin_x) / 10.0), roundi((c.global_position.z + world.origin_z) / 10.0))
		if not solid.has(at):
			solid[at] = "%s at %d, %d in %s" % [c.spec_id, at.x * 10, at.y * 10, str((hit["collider"] as Node).get_path()).get_slice("/", 4)]
			if Args.has("verbose"):
				print("  solid: %s, road %s, %.0f m to the junction, %s" % [solid[at], c.cursor.key, c.cursor.to_junction(), (hit["collider"] as Node).get_path()])


## What one vehicle sees of another, step by step along the line it means to take.
func _tell_sight(traffic: Traffic, who: TrafficCar, other: TrafficCar) -> void:
	var c := who.cursor
	var line := RoadLine.new(c, who.turn, 0.0 if who.turn == null else minf(who.turn_s + float(who.body["rear"]), who.turn.length), who.lane, func(at: RoadCursor) -> TurnWay: return who.next_way() if at.key == c.key and who.turn == null else traffic.way_for(at, who))
	var from := who.global_position
	print("      %s, %.1f m to the junction, its way begins %s before it, first point %.1f m off" % [who.spec_id, c.to_junction(), "%.1f m" % who.next_way().lead if who.next_way() != null else "-", line.p.distance_to(from)])
	for k in 4:
		if not line.step(6.0):
			print("        the line ends")
			return
		var seg := Vector2(line.p.x - from.x, line.p.z - from.z)
		var l2 := maxf(seg.length_squared(), 0.01)
		print("        to %.1f %.1f, %.1f m on, in a junction %s: sees the other at %.2f" % [line.p.x - who.global_position.x, line.p.z - who.global_position.z, seg.length(), line.way != null, traffic._on_path(from, seg, l2, sqrt(l2), line.t, other.global_position, other.heading, other.speed, other.half_w, other.length * 0.5, who.half_w + 0.25)])
		from = line.p


func world_surface(session: DriveSession) -> PackedFloat32Array:
	var world: World = session.world
	return world.gen.surface_at(session.vehicle.global_position.x + world.origin_x, session.vehicle.global_position.z + world.origin_z)


func _run() -> void:
	await get_tree().process_frame
	var minutes := Args.number("minutes", 5.0)
	var preset := Args.text("preset", "realistic")
	Traffic.apply_preset(preset)
	if Args.has("density"):
		Settings.put("traffic/density", Args.number("density", 0.5))
	if Args.has("roadworks"):
		Settings.put("traffic/roadworks", Args.number("roadworks", 1.0))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", -1)), "time": Args.number("time", 13.0), "weather": "fair"})
	var world: World = session.world
	world.sync_loading = true
	if Args.has("at"): # a place in the world and a compass course: --at=4085,3933,180
		var at := Args.text("at", "").split_floats(",")
		session.vehicle.place(world.teleport(at[0], at[1], Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(at[2] if at.size() > 2 else 0.0))))
	var stand := Args.has("stand")
	session.driver.autodrive_on = not stand
	if stand:
		# Out of the way on the pavement, to watch.
		var xf := session.vehicle.global_transform
		xf.origin += xf.basis.x * 7.5 * RoadCursor.side
		session.vehicle.place(xf)
		session.vehicle.freeze = true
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
			if hard_impacts <= 5: # always told: it is so rare that it has to be explained the first time
				var pv := session.vehicle
				var near: TrafficCar = null
				for c in traffic.cars:
					if near == null or c.global_position.distance_to(pv.global_position) < near.global_position.distance_to(pv.global_position):
						near = c
				var sf := world.gen.surface_at(pv.global_position.x + world.origin_x, pv.global_position.z + world.origin_z)
				var auto: Autodrive = session.driver.autodrive
				var bodies: Array = pv.get_colliding_bodies().map(func(b: Node) -> String: return "%s of %s at %s" % [b.name, b.get_parent().name, (b as Node3D).global_position + Vector3(world.origin_x, 0.0, world.origin_z) if b is Node3D else Vector3.ZERO])
				print("  hit at %.0f, %.0f (%.1f above the ground): %s" % [pv.global_position.x + world.origin_x, pv.global_position.z + world.origin_z, pv.global_position.y - float(sf[0]), bodies])
				print("  player hit something: %.1f m/s at %.0f km/h, %s; player %.1f m from the centre of a %.1f m road, class %d, heading along road %.2f, pass shift %.1f; nearest %s state %d at %.1f m, %.0f km/h, heading vs player %.2f, lane %.1f (home %.1f), passing %s, lead %s gap %.1f, bend ahead %.2f" % [dv, pv.speed_kmh(), world.describe(pv.global_position), sf[2], sf[3], int(sf[1]), (-pv.global_transform.basis.z).dot(auto.cursor.tangent()), auto.pass_shift, near.spec_id if near != null else "none", near.state if near != null else -1, near.global_position.distance_to(pv.global_position) if near != null else 0.0, near.speed * 3.6 if near != null else 0.0, near.heading.dot(-pv.global_transform.basis.z) if near != null else 0.0, near.lane if near != null else 0.0, near.lane_home if near != null else 0.0, near.passing if near != null else false, "player" if near != null and near.lead == pv else ("other" if near != null and near.lead != null else "none"), near.lead_gap if near != null else 0.0, near._steer if near != null else 0.0]))
	var v := session.vehicle
	var total := 0.0
	var samples := 0
	var cars_sum := 0.0
	var speed_sum := 0.0
	var moving_sum := 0.0
	var overlap_seconds := 0.0
	var past := {} # with --verbose: what each vehicle did in the last seconds
	var told := {}
	var dumped := false
	var worst_jam := 0.0
	var worst_light := 0.0
	var worst_works := 0.0
	var most := 0
	var player_stuck := 0.0
	var anchor := Vector2.INF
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
		if Args.has("trace") and i % 60 == 0 and i / 120.0 >= Args.number("trace", 0.0) and i / 120.0 < Args.number("trace", 0.0) + 45.0:
			_trace(session, traffic, i / 120.0)
		if not stand:
			# Creeping to and fro on the spot is no better than standing.
			var spot := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
			if spot.distance_to(anchor) > 5.0:
				anchor = spot
				player_stuck = 0.0
			else:
				player_stuck += dt
				player_worst = maxf(player_worst, player_stuck)
				if Args.has("verbose") and player_stuck > 10.0 and fmod(player_stuck, 10.0) < dt:
					var ob: Array = traffic.obstacle_for(v)
					var au: Autodrive = session.driver.autodrive
					print("  player stopped %.0f s at t=%.0f: obstacle %s, pass shift %.1f, wants %.0f km/h, %.1f m from the centre, upright %.2f, %.1f km/h, pedals %.2f %.2f, steer %.2f, road %s %s at %.0f of %.0f m, at %v" % [player_stuck, i / 120.0, str(ob), au.pass_shift, au.target_speed * 3.6, float(world.gen.surface_at(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)[2]), v.global_transform.basis.y.y, v.speed_kmh(), v.in_throttle, v.in_brake, v.in_steer, au.cursor.key, au.cursor.forward, au.cursor.along(), au.cursor.length(), v.global_position + Vector3(world.origin_x, 0.0, world.origin_z)])
					var around: Array = traffic.cars.duplicate()
					around.sort_custom(func(x: TrafficCar, y: TrafficCar) -> bool: return x.global_position.distance_squared_to(v.global_position) < y.global_position.distance_squared_to(v.global_position))
					for k in mini(int(Args.number("around", 4.0)), around.size()):
						var o: TrafficCar = around[k]
						var rel := v.global_transform.affine_inverse() * o.global_position
						print("      %s state %d: %.1f m ahead, %.1f m right, facing %.2f, %.0f km/h, lane %.1f>%.1f home %.1f, lead %s gap %.1f, blocked by %s, passing %s, stopped %.0f s, allowed %.1f" % [o.spec_id, o.state, -rel.z, rel.x, o.heading.dot(-v.global_transform.basis.z), o.speed * 3.6, o.lane, o.lane_target, o.lane_home, "player" if o.lead == v else ("car" if o.lead != null else "none"), o.lead_gap, "player" if o.blocked_by == v else ("wreck" if o.blocked_by != null else "-"), o.passing, o.stopped_for, o.allowed])
				if player_stuck > 90.0:
					recoveries += 1
					if Args.has("verbose"):
						print("  player stuck at t=%.0f, %s" % [i / 120.0, world.describe(v.global_position)])
					session.driver.recover()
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
				if Args.has("verbose"):
					var log: Array = past.get_or_add(c, ["      before, %s:" % c.spec_id])
					log.append("t=%.1f at %.1f %.1f %s idx %.1f, %.0f km/h, jd %.0f, turn %s %.1f, conn %s, st %d, lead %s %.1f, stop %.1f, wait %s" % [i / 120.0, c.global_position.x + world.origin_x, c.global_position.z + world.origin_z, c.cursor.key, c.cursor.idx, c.speed * 3.6, c.cursor.to_junction(), c.turn != null, c.turn_s, not c.conn.is_empty(), c.state, (c.lead as TrafficCar).spec_id if is_instance_valid(c.lead) and c.lead is TrafficCar else "-", c.lead_gap, c.stop_gap, c.waiting])
					if log.size() > 14:
						log.remove_at(1)
				if c.speed > 1.0:
					moving += 1
					_touch_solid(world, c)
				if Args.has("verbose") and c.stopped_for > 20.0 and fmod(c.stopped_for, 10.0) < 0.5:
					var j: Dictionary = traffic.junctions.get(c.cursor.junction_ahead(), {})
					var held := ""
					for h: Variant in j.get("holders", []):
						held += " %s%s" % [_call(h), "" if is_instance_valid(h) and (h as TrafficCar).has_lock else "(over)"]
					print("  stopped %.0f s at t=%.0f: %s on %s%s, %.0f m to junction, %s, for %s%s, behind %s at %.1f m, stop %.1f, lane %.1f>%.1f%s; crossing:%s" % [c.stopped_for, i / 120.0, _call(c), c.cursor.key, "+" if c.cursor.forward else "-", c.cursor.to_junction(), ("refused (%s)" % c.refused) if c.waiting else ("has the junction" if c.has_lock else "not waiting"), "%s" % str(traffic._next_road(c.cursor)), " in a turn" if c.in_junction() else "", "the player" if c.lead == v else _call(c.lead), c.lead_gap, c.stop_gap, c.lane, c.lane_target, " passing" if c.passing else "", held])
				if Args.has("verbose") and c.works_wait and c.stopped_for > 40.0 and fmod(c.stopped_for, 20.0) < 0.5:
					_tell_works(traffic, c)
				if c.works_wait:
					worst_works = maxf(worst_works, c.stopped_for)
				elif traffic.signal_state(c.cursor.junction_ahead(), c.cursor.key) < 0:
					worst_jam = maxf(worst_jam, c.stopped_for)
				else:
					worst_light = maxf(worst_light, c.stopped_for)
				for b in range(a + 1, cars.size()):
					var o := cars[b]
					if not o.is_moving_traffic():
						continue
					var d := c.global_position - o.global_position
					if absf(d.y) < 2.0 and Vector2(d.x, d.z).length() < 1.9:
						overlap_seconds += 0.5
						if Args.has("verbose") and told.get([c, o], 0) < 2:
							told[[c, o]] = int(told.get([c, o], 0)) + 1
							for q: TrafficCar in [c, o]:
								print("\n        ".join(past.get(q, [])))
							_tell_sight(traffic, c, o)
							_tell_sight(traffic, o, c)
							print("  overlap at t=%.0f: %s (%.0f km/h, junction in %.0f m) and %s (%.0f km/h, junction in %.0f m), %.1f m apart" % [i / 120.0, c.spec_id, c.speed * 3.6, c.cursor.to_junction(), o.spec_id, o.speed * 3.6, o.cursor.to_junction(), d.length()])
							for q: TrafficCar in [c, o]:
								print("      %s lane %.1f>%.1f home %.1f, passing %s, works wait %s, waiting %s, lock %s, turning %s, facing %.2f, stopped %.0f s, road %s %s, lead gap %.1f, stop gap %.1f" % [q.spec_id, q.lane, q.lane_target, q.lane_home, q.passing, q.works_wait, q.waiting, q.has_lock, not q.conn.is_empty(), q.heading.dot(c.heading), q.stopped_for, q.cursor.key, q.cursor.forward, q.lead_gap, q.stop_gap])
							if not dumped:
								dumped = true
								var pts: PackedFloat64Array = c.cursor.data()["points"]
								var cum := c.cursor.lengths()
								var np := cum.size()
								var i0 := clampi(int(c.cursor.idx) - 8, 0, np - 1)
								for k in range(i0, mini(i0 + 14, np)):
									print("        point %d of %d: (%.1f, %.1f) at %.1f m" % [k, np, pts[k * 2] - world.origin_x, pts[k * 2 + 1] - world.origin_z, cum[k]])
								if not c.conn.is_empty():
									print("        connector %s" % str(c.conn))
							for q: TrafficCar in [c, o]:
								print("      %s state %d at %s heading %s, key %s idx %.2f forward %s, lane %.1f>%.1f home %.1f, passing %s, lead %s gap %.1f, in junction %s, blocked %s, stopped %.0f" % [q.spec_id, q.state, str(q.global_position), str(q.heading), str(q.cursor.key), q.cursor.idx, q.cursor.forward, q.lane, q.lane_target, q.lane_home, q.passing, (q.lead as TrafficCar).spec_id if is_instance_valid(q.lead) and q.lead is TrafficCar else ("player" if q.lead != null else "none"), q.lead_gap, not q.conn.is_empty(), q.blocked_by != null, q.stopped_for])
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
		var need := 0.3 if stand or preset == "rush_hour" else 0.6
		check(moving_sum / maxf(samples, 1.0) > need, "enough of the traffic is moving (%.0f%%, at least %.0f%%)" % [moving_sum / maxf(samples, 1.0) * 100.0, need * 100.0])
	check(worst_jam < 60.0, "nobody stuck on the open road (longest stop %.0f s)" % worst_jam)
	check(worst_works < 150.0, "both directions get their turn at roadworks (longest wait %.0f s)" % worst_works)
	check(worst_light < 240.0, "queues at traffic lights clear (longest wait %.0f s)" % worst_light)
	check(int(s["removed_stuck"]) <= int(minutes / 10.0), "no gridlock cleared by force (%d)" % s["removed_stuck"])
	check(overlap_seconds <= minutes * 0.1, "vehicles do not drive through each other (%.1f s of overlap)" % overlap_seconds)
	check(solid.is_empty(), "nothing solid stands in a lane (at %d places%s)" % [solid.size(), "" if solid.is_empty() else ", such as " + str(solid.values()[0])])
	if not stand:
		check(hard_impacts <= int(minutes / 10.0), "autodrive does not crash into traffic (%d hard knocks of %d touches)" % [hard_impacts, impacts])
		check(recoveries == 0, "the player is never stuck in traffic (%d times, longest stop %.0f s)" % [recoveries, player_worst])
		# 21 km/h with all the stops, and 18 in a full city in the rush hour, where a real one is no faster.
		check(total / 1000.0 > minutes * (0.3 if Args.text("preset", "") == "rush_hour" else 0.35), "the player gets somewhere (%.1f km)" % (total / 1000.0))
	check(world.falls == 0, "never fell through the world (%d)" % world.falls)
	print("TRAFFIC TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
