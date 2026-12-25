extends Node
## Trains and level crossings: do trains keep to their timetable without jumps, come and go only out of sight,
## are barriers down in good time and up again soon, and what happens to a car that stands on the tracks?
##   godot --headless --fixed-fps 30 --path . res://tests/trains_test.tscn [-- --seed=7]

var failures := 0
var session: DriveSession
var world: World
var rails: Rails


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": int(Args.number("seed", 20261224)), "start": 0})
	world = session.world
	world.sync_loading = true
	rails = world.rails
	_timetables()
	var q := _find()
	check(not q.is_empty(), "found a level crossing")
	if not q.is_empty():
		await _go(q)
		var c := _crossing(q)
		check(c != null, "it is known where its road is loaded, with its barriers: %s" % (c != null and c.gear != null))
		if c != null:
			_ahead(c)
			_feel(c)
			await _drive(c)
			await _stand(c)
			# Nothing touches anything while the trains only pass, so the thirteen minutes go by without physics.
			PhysicsServer3D.set_active(false)
			var began := Time.get_ticks_msec()
			await _passing(c)
			print("        watched in %.0f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	print("TRAINS TEST PASSED" if failures == 0 else "TRAINS TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The sums of the timetable, for every line about.
func _timetables() -> void:
	var gen := world.gen
	var n := 0
	var back := 0
	var ends := 0.0
	var fast := 0.0
	var slow := INF
	var pull := 0.0
	for key: Vector3i in gen.get_rails_near(-20000.0, -20000.0, 20000.0, 20000.0):
		var d := gen.get_rail(key.x, key.y, key.z)
		var times := RailTimes.new(d)
		n += 1
		for kind in 2:
			for dir: int in [1, -1]:
				var last := times.at(kind, dir, 0.0)
				var last_v := times.pace(kind, dir, 0.0)
				ends = maxf(ends, absf(last - (times.from if dir > 0 else times.to)))
				ends = maxf(ends, absf(times.at(kind, dir, RailTimes.PERIOD) - (times.to if dir > 0 else times.from)))
				var top: float = times.speed[Vector2i(kind, dir)]
				fast = maxf(fast, top)
				slow = minf(slow, top)
				for t in range(1, int(RailTimes.PERIOD) + 1):
					var p := times.at(kind, dir, t)
					if (p - last) * dir < -0.001 or absf(p - last) > maxf(top, RailTimes.SEAM) + 0.1:
						back += 1
					var v := times.pace(kind, dir, t)
					pull = maxf(pull, absf(v - last_v))
					last_v = v
					last = p
	check(n > 0 and back == 0 and ends < 1.0, "%d timetables: from end to end in twelve minutes, never backwards (%d), %.2f m off at the ends" % [n, back, ends])
	check(fast < 56.0 and slow > 6.0 and pull < 1.7, "at most %.0f and at least %.0f km/h on the way, gathering speed by at most %.2f m/s in a second" % [fast * 3.6, slow * 3.6, pull])


func _find() -> Dictionary:
	for ring in 8:
		for cj in range(-ring, ring + 1):
			for ci in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring:
					continue
				for dir in 4:
					if world.gen.has_road(ci, cj, dir):
						for q: Dictionary in world.gen.get_road(ci, cj, dir).get("rail_crosses", []):
							if int(q["kind"]) == 0:
								q["road"] = Vector3i(ci, cj, dir)
								return q
	return {}


func _go(q: Dictionary) -> void:
	var way := Vector3(-float(q["tz"]), 0.0, float(q["tx"]))
	session.vehicle.place(world.teleport(float(q["x"]) + way.x * 60.0, float(q["z"]) + way.z * 60.0, way))
	session.vehicle.in_handbrake = 1.0
	world.settle()
	for i in 30:
		await get_tree().physics_frame


func _crossing(q: Dictionary) -> Rails.Crossing:
	for c: Rails.Crossing in rails._roads.get(q["road"], []):
		if Vector2(c.x - float(q["x"]), c.z - float(q["z"])).length() < 1.0:
			return c
	return null


## What a driver is told who comes from either side.
func _ahead(c: Rails.Crossing) -> void:
	var good := true
	var told := []
	for forward: bool in [true, false]:
		var cursor := RoadCursor.new()
		cursor.roads = world.roads
		cursor.key = Vector3i(c.id.x, c.id.y, c.id.z)
		cursor.forward = forward
		cursor.set_along(c.at - 60.0 if forward else c.at + 60.0)
		var a := rails.crossing_ahead(cursor, 150.0)
		told.append(a)
		good = good and a.size() == 3 and float(a[0]) > 35.0 and float(a[0]) < 58.0 and float(a[1]) > 60.0 and float(a[1]) < 80.0
		good = good and rails.crossing_ahead(cursor, 20.0).is_empty()
		cursor.set_along(c.at + 40.0 if forward else c.at - 40.0)
		good = good and (rails.crossing_ahead(cursor, 30.0).is_empty())
	check(good, "drivers are told how far it is from 60 m away on either side: %s" % [told])


## The way over the rails as the wheels feel it: steps and kinks along both wheel tracks.
func _feel(c: Rails.Crossing) -> void:
	var space := world.get_world_3d().direct_space_state
	var step := 0.0
	var kink := 0.0
	var holes := 0
	var road := Vector3(c.rx, 0.0, c.rz)
	var mid := world.to_local_pos(c.x, c.y, c.z)
	for side: float in [-2.6, -1.0, 1.0, 2.6]:
		var ys := PackedFloat32Array()
		for i in range(-60, 61):
			var p := mid + road * i * 0.25 + Vector3(-road.z, 0.0, road.x) * side
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 3.0, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty():
				holes += 1
			else:
				ys.append((hit["position"] as Vector3).y)
		for i in range(1, ys.size() - 1):
			step = maxf(step, absf(ys[i + 1] - ys[i]))
			kink = maxf(kink, absf(ys[i + 1] - 2.0 * ys[i] + ys[i - 1]))
	check(holes == 0 and kink < 0.03 and step < 0.05, "smooth to drive over: no holes (%d), at most %.3f m up or down in 25 cm and %.3f m of kink" % [holes, step, kink])


## Watches everything for more than a whole period.
func _passing(c: Rails.Crossing) -> void:
	var warned := INF # least seconds from lights to train
	var down := INF # least seconds the barriers were down before one came
	var open_under := 0
	var up := 0.0 # most seconds until open again after the last one
	var trains := 0
	var popped := PackedStringArray()
	var jump := 0.0
	var lights_on := -1.0
	var down_at := -1.0
	var was := false
	var clear_at := -1.0
	var shut := 0.0
	var before := {}
	var on_line := 0
	var dt := 0.0
	var began := rails.clock
	var busy := 0
	var hauling := 0
	var longest := 0
	var most := 0
	var here := Vector2(world.focus_x, world.focus_z)
	for i in 26000:
		if rails.clock - began > 780.0:
			break
		var last := rails.clock
		await get_tree().process_frame
		dt = rails.clock - last
		var t0 := Time.get_ticks_usec()
		rails._work_crossings(0.0)
		busy += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		rails.trains.work(0.0)
		t0 = Time.get_ticks_usec() - t0
		hauling += t0
		longest = maxi(longest, t0)
		most += 1
		if c.lights and lights_on < 0.0:
			lights_on = rails.clock
		if not c.lights:
			lights_on = -1.0
		if c.arm >= 1.0:
			shut += dt
			if down_at < 0.0:
				down_at = rails.clock
		else:
			down_at = -1.0
		# A train on the crossing, by where its cars really stand.
		var there := false
		var now := {}
		for t: Trains.Train in rails.trains.live.values():
			now[t.cars[0].get_instance_id() ^ t.cars[-1].get_instance_id()] = [t.at, t.gap, t.id[0], t.fade]
			for k in t.cars.size():
				var p: Vector3 = (t.cars[k] as Node3D).position
				if Vector2(p.x + world.origin_x - c.x, p.z + world.origin_z - c.z).length() < t.lengths[k] * 0.5 + c.half_width + 1.0:
					there = true
		for id: int in now:
			if before.has(id):
				if before[id][2] == now[id][2]:
					jump = maxf(jump, absf(float(before[id][0]) - float(now[id][0])) - 56.0 * dt)
			elif i > 5 and float(now[id][1]) < Trains.SEEN - 60.0:
				popped.append("came %.0f m away" % float(now[id][1]))
		for id: int in before:
			if not now.has(id) and float(before[id][1]) < Trains.SEEN - 60.0:
				popped.append("went %.0f m away" % float(before[id][1]))
		before = now
		if there and not was:
			trains += 1
			warned = minf(warned, rails.clock - lights_on if lights_on >= 0.0 else 0.0)
			down = minf(down, rails.clock - down_at if down_at >= 0.0 else 0.0)
		if there:
			on_line += 1
			if c.state != 2 or c.arm < 1.0:
				open_under += 1
			clear_at = rails.clock
		elif clear_at > 0.0 and c.state == 0:
			up = maxf(up, rails.clock - clear_at)
			clear_at = -1.0
		was = there
	check(trains >= 2, "%d trains went over the crossing in thirteen minutes" % trains)
	check(open_under == 0, "the barriers were down all the while (%d of %d moments not)" % [open_under, on_line])
	check(warned > 20.0 and down > 8.0, "lights at least %.0f s before a train, barriers down %.0f s before" % [warned, down])
	check(up > 0.0 and up < 75.0 and shut < 360.0, "open again at most %.0f s after the last one; shut for %.0f of 780 s" % [up, shut])
	check(popped.is_empty(), "trains come and go out of sight only: %s" % ", ".join(popped.slice(0, 5)))
	check(jump < 0.5, "and never jump (%.2f m)" % maxf(jump, 0.0))
	print("        crossings take %.3f ms a frame, trains %.3f ms, at most %.2f ms" % [busy / 1000.0 / maxf(most, 1), hauling / 1000.0 / maxf(most, 1), longest / 1000.0])


## The car drives itself towards the crossing from both sides while a train is due: it waits at the line and goes on after.
func _drive(c: Rails.Crossing) -> void:
	var line: Rails.Line = rails.lines[c.line]
	var car := session.vehicle
	var nose := float(car.spec["length"]) * 0.5
	for way: float in [1.0, -1.0]:
		var road := Vector3(c.rx, 0.0, c.rz) * way
		var right := Vector3(-road.z, 0.0, road.x) * RoadCursor.side
		var from := Vector2(c.x, c.z) - Vector2(road.x, road.z) * (c.reach + 75.0) + Vector2(right.x, right.z) * 1.8
		car.place(world.teleport(from.x, from.y, road))
		world.settle()
		# A passenger train is here in twenty seconds, and the car in about eight.
		var when: float = line.times.when(0, 1, clampf(c.rail_s, line.times.from + 1.0, line.times.to - 1.0))
		rails.clock += fposmod(when - 20.0 - RailTimes.phase(0, rails.clock).y, RailTimes.PERIOD)
		session.driver.autodrive_on = true
		var over_shut := 0
		var stood := 0.0
		var nearest := INF
		var over := false
		var until := rails.clock + 150.0
		while rails.clock < until and not over:
			await get_tree().physics_frame
			var here := Vector2(car.global_position.x + world.origin_x - c.x, car.global_position.z + world.origin_z - c.z)
			var on := here.dot(Vector2(road.x, road.z))
			if absf(on) < c.reach + nose and c.arm >= 1.0:
				over_shut += 1
			if on < 0.0 and c.state == 2 and absf(car.speed) < 0.2:
				stood += 1.0 / Engine.physics_ticks_per_second
				nearest = minf(nearest, -on - c.reach - Rails.STAND - nose)
			over = on > c.reach + nose + 5.0
		session.driver.autodrive_on = false
		check(over_shut == 0 and stood > 3.0 and nearest > -0.5 and nearest < 6.0 and over, "driving itself it waits %.0f s at the barriers, %.1f m before the line, then goes over: %s (on a closed crossing %d moments)" % [stood, nearest, over, over_shut])


## The car is left on the tracks.
func _stand(c: Rails.Crossing) -> void:
	var line: Rails.Line = rails.lines[c.line]
	var car := session.vehicle
	for kind in 2:
		var pose := line.path.pose(c.rail_s, 1, 2.0, world.origin_x, world.origin_z)
		# Across the track that trains use which go up the line.
		car.place(Transform3D(Basis.looking_at(Vector3(c.rx, 0.0, c.rz), Vector3.UP), pose.origin + Vector3.UP * 0.7))
		car.in_handbrake = 1.0
		var phase := RailTimes.phase(kind, rails.clock)
		var when: float = line.times.when(kind, 1, clampf(c.rail_s, line.times.from + 1.0, line.times.to - 1.0))
		# Once with room to stop and once without.
		var ahead := 45.0 if kind == 0 else 7.0
		rails.clock += fposmod(when - ahead - phase.y, RailTimes.PERIOD)
		var hits: int = rails.trains.hits
		var least := INF
		var health := true
		var until := rails.clock + ahead + 80.0
		while rails.clock < until:
			await get_tree().physics_frame
			car.in_handbrake = 1.0
			for t: Trains.Train in rails.trains.live.values():
				if t.id[0] == c.line and int(t.id[1]) == kind and int(t.id[2]) == 1:
					least = minf(least, t.speed)
			health = health and car.global_position.is_finite() and car.global_position.y > c.y - 30.0
		var gap := line.path.gap(car.global_position.x + world.origin_x, car.global_position.z + world.origin_z)
		var met: int = rails.trains.hits - hits
		print("        %s: slowest %.1f m/s, met %d times, the car is %.1f m from the line" % [["passenger train", "goods train"][kind], least, met, gap])
		check(health and least < 1.0 and (met == 0 or gap > 4.0), "%s: it stops, and a car that was hit is off the tracks and whole" % ("with time to brake" if kind == 0 else "right in front of a train"))
