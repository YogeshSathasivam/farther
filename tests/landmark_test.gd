extends Node
## Drives into an airfield, a quarry and a race circuit from the road beside
## them, down the runway and round a whole lap, and checks nothing stands in
## the way and the ground is whole and smooth.
##   godot --headless --fixed-fps 30 --path . res://tests/landmark_test.tscn
## --laps with --vehicle=ID only has autodrive lap the circuit in that vehicle.
## --seed=N looks at another world, --gates only at the ways in, up to --gates=N of each kind.

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## The nearest site of every kind to the middle of the world.
func _find(gen: WorldGen) -> Dictionary:
	var best := {}
	for cj in range(-5, 6):
		for ci in range(-5, 6):
			for dir in 4:
				if not gen.has_road(ci, cj, dir):
					continue
				var s := gen.get_site(ci, cj, dir)
				if s.is_empty():
					continue
				s["far"] = Vector2(float(s["x"]), float(s["z"])).length()
				if not best.has(s["kind"]) or s["far"] < best[s["kind"]]["far"]:
					best[s["kind"]] = s
	return best


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224.0)), "start": 0})
	var world: World = session.world
	world.sync_loading = true
	if Args.has("gates"):
		await _gates(session, world)
		return
	var found := _find(world.gen)
	for kind: int in Landmarks.NAMES:
		check(found.has(kind), "found one: %s" % Landmarks.NAMES[kind])
		if found.has(kind) and (kind == Landmarks.CIRCUIT or not Args.has("laps")):
			if not Args.has("laps"):
				await _visit(session, world, found[kind])
			await _by_itself(session, world, found[kind])
	print("LANDMARK TEST PASSED" if failures == 0 else "LANDMARK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The way in to every site near the middle of the world.
func _gates(session: DriveSession, world: World) -> void:
	var seen := {}
	var most := maxi(int(Args.number("gates", 3.0)), 1)
	for cj in range(-7, 8):
		for ci in range(-7, 8):
			for dir in 4:
				var s := world.gen.get_site(ci, cj, dir) if world.gen.has_road(ci, cj, dir) else {}
				if s.is_empty() or int(seen.get(s["kind"], 0)) >= most:
					continue
				seen[s["kind"]] = int(seen.get(s["kind"], 0)) + 1
				await _way_in(session, world, s, "%s %d, %d, %d, the way in" % [Landmarks.NAMES[s["kind"]], ci, cj, dir])
	for kind: int in Landmarks.NAMES:
		check(seen.has(kind), "found one: %s" % Landmarks.NAMES[kind])
	print("LANDMARK TEST PASSED" if failures == 0 else "LANDMARK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _way_in(session: DriveSession, world: World, s: Dictionary, what: String) -> void:
	var x := Vector3(float(s["ux"]), 0.0, float(s["uz"])) * Landmarks._hand(s)
	var z := Vector3(float(s["vx"]), 0.0, float(s["vz"]))
	var gate := float(s["road_v"]) - 2.0
	session.vehicle.place(world.teleport(float(s["x"]) + z.x * gate, float(s["z"]) + z.z * gate, z))
	world.settle()
	session.driver.active = false
	session.vehicle.in_handbrake = 0.0
	await _follow(world, session.vehicle, s, x, z, PackedVector3Array([Vector3(0.0, 0.0, gate), Vector3(0.0, 0.0, -float(s["half_v"]) + 8.0)]), 14.0, 2.6, what)


func _visit(session: DriveSession, world: World, s: Dictionary) -> void:
	var v: Vehicle = session.vehicle
	var hand := Landmarks._hand(s)
	var x := Vector3(float(s["ux"]), 0.0, float(s["uz"])) * hand
	var z := Vector3(float(s["vx"]), 0.0, float(s["vz"]))
	# From the edge of the road, through the gate.
	var gate := float(s["road_v"]) - 2.0
	var path := PackedVector3Array([Vector3(0.0, 0.0, gate), Vector3(0.0, 0.0, -float(s["half_v"]) + 8.0)])
	var speed := 14.0
	var start := Vector3(float(s["x"]), 0.0, float(s["z"])) + z * gate
	v.place(world.teleport(start.x, start.z, z))
	world.settle()
	session.driver.active = false
	v.in_handbrake = 0.0
	_same_from_nothing(s)
	var name_of := str(Landmarks.NAMES[s["kind"]])
	check(not world.landmarks.near(start.x, start.z).is_empty() and world.landmarks.near(start.x, start.z)[0]["kind"] == s["kind"], "%s: listed as the nearest landmark" % name_of)
	await _follow(world, v, s, x, z, path, speed, 2.6, name_of + ", the way in")
	match int(s["kind"]):
		Landmarks.AIRFIELD:
			await _set_down(world, v, s, x, z, Vector3(-370.0, 0.0, 24.0), Vector3.RIGHT)
			await _follow(world, v, s, x, z, PackedVector3Array([Vector3(-370.0, 0.0, 24.0), Vector3(370.0, 0.0, 24.0)]), 45.0, 1.2, "Airfield, the runway")
		Landmarks.CIRCUIT:
			var line := WorldGen.circuit_line()
			var mirror := hand * (-1.0 if bool(s["flip"]) else 1.0)
			path = PackedVector3Array()
			for k in range(0, line.size() + 1, 3):
				var p := line[k % line.size()]
				path.append(Vector3(p.x * mirror, 0.0, p.y))
			await _set_down(world, v, s, x, z, path[0], (path[1] - path[0]).normalized())
			await _follow(world, v, s, x, z, path, 20.0, 1.2, "Race circuit, a whole lap")
			# Round again and past the line, this time against the clock.
			path.append_array(path.slice(1))
			await _follow(world, v, s, x, z, path, 30.0, 1.6, "Race circuit, timed laps")
			var lap: Dictionary = session.acts.lap
			var ideal := (path.size() / 2) * 9.0 / 30.0
			check(not lap.is_empty() and int(lap["count"]) >= 1, "Race circuit: laps are counted (%s)" % ("%d, last %.1f s" % [lap["count"], lap["last"]] if not lap.is_empty() else "not on a circuit"))
			check(not lap.is_empty() and absf(float(lap["last"]) - ideal) < ideal * 0.15, "Race circuit: the time is right (%.1f s; %.1f s at that speed)" % [float(lap.get("last", 0.0)), ideal])


## Autodrive from where a drive that begins here starts: laps of a circuit, or out to the road.
func _by_itself(session: DriveSession, world: World, s: Dictionary) -> void:
	var v: Vehicle = session.vehicle
	var from := Landmarks.start_of(s)
	var name_of := str(Landmarks.NAMES[s["kind"]])
	v.place(Transform3D(Basis.looking_at(from[2], Vector3.UP), world.to_local_pos(from[0], float(s["y"]) + 0.6, from[1])))
	for i in 150:
		await get_tree().physics_frame
	session.driver.active = true
	session.driver.set_autodrive(true)
	var knocks: int = session.acts.trip_knocks
	v.contact_monitor = true
	v.max_contacts_reported = 8
	var told := func(strength: float) -> void:
		if strength > 2.0:
			var spot := "at (%.1f, %.1f), %.0f km/h" % [v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, v.speed_kmh()]
			print("    a knock of %.1f %s, against %s" % [strength, spot, ", ".join(v.get_colliding_bodies().map(func(b: Node) -> String: return "%s of %s in %s" % [b.name, b.get_parent().name, b.get_parent().get_parent().name]))])
	v.impact.connect(told)
	var before := int(session.acts.lap.get("count", 0))
	var top := 0.0
	var wide := 0.0
	var last: Array[String] = [] # what the last four seconds looked like, told if it leaves the track
	var told_of := 0
	var line := Landmarks.line_of(s) if int(s["kind"]) == Landmarks.CIRCUIT else PackedVector2Array()
	var done := false
	var i := 0
	while i < 150 * Engine.physics_ticks_per_second and not done:
		i += 1
		await get_tree().physics_frame
		top = maxf(top, v.speed)
		var here := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		if Args.has("trace") and i % 60 == 0:
			var auto: Autodrive = session.driver.autodrive
			print("      %.1f s at (%.1f, %.1f), %.0f km/h, heading %.0f, steer %.2f, brake %.2f, way out by %d of %s, turn %s, lap at %d of %d" % [i / 120.0, here.x, here.y, v.speed_kmh(), rad_to_deg(v.global_rotation.y), v.in_steer, v.in_brake, auto._way_at, auto.way_out, "none" if auto.turn == null else "yes", auto._lap_at, auto.circuit.size()])
		if line.is_empty():
			var hit := world.gen.nearest_road(here.x, here.y, 30.0)
			done = Vector2(float(s["x"]) + float(s["vx"]) * float(s["road_v"]), float(s["z"]) + float(s["vz"]) * float(s["road_v"])).distance_to(here) > 60.0 and hit.get("found", false) and Vector2(float(hit["x"]), float(hit["z"])).distance_to(here) < 4.5 and world.landmarks.inside(here.x, here.y).is_empty()
		else:
			if i % 12 == 0:
				var near := INF
				for p in line:
					near = minf(near, p.distance_squared_to(here))
				wide = maxf(wide, sqrt(near))
				var auto: Autodrive = session.driver.autodrive
				last.append("%.1f s at (%.1f, %.1f), %.1f m from the middle, %.0f km/h (wants %.0f), heading %.0f, steer %.2f, lap at %d of %d, way %d, on a site: %s, laps %s, road %s, %d pictures a second" % [i / 120.0, here.x, here.y, sqrt(near), v.speed_kmh(), auto.target_speed * 3.6, rad_to_deg(v.global_rotation.y), v.in_steer, auto._lap_at, auto.circuit.size(), auto._lap_way, not world.landmarks.inside(here.x, here.y).is_empty(), session.acts.lap.get("count", "none"), auto.cursor.key, Engine.get_frames_per_second()])
				if wide > 5.0 and told_of < 60:
					for one in last:
						print("      off the track: ", one)
						told_of += 1
					last.clear()
				elif last.size() > 40:
					last.pop_front()
			done = int(session.acts.lap.get("count", 0)) > before
	session.driver.set_autodrive(false)
	v.impact.disconnect(told)
	check(done, "%s: autodrive %s (%.0f s, up to %.0f km/h)" % [name_of, "drives out to the road" if line.is_empty() else "laps it", float(i) / Engine.physics_ticks_per_second, top * 3.6])
	check(session.acts.trip_knocks == knocks, "%s: autodrive hits nothing" % name_of)
	if not line.is_empty():
		check(wide < 5.0, "%s: autodrive keeps to the track (at most %.1f m from the middle)" % [name_of, wide])
		v.place(world.recover(Transform3D(v.global_basis, v.global_position + Vector3(30.0, 0.0, 30.0))))
		var here := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		var near := INF
		for p in line:
			near = minf(near, p.distance_to(here))
		check(near < 1.0, "%s: back on the road means back on the track" % name_of)


## Whoever asks for the far corners first, with no road loaded yet, must be told of the site.
func _same_from_nothing(s: Dictionary) -> void:
	var worst := 0.0
	for q: Vector2 in [Vector2(-0.95, 0.95), Vector2(0.95, 0.95), Vector2(-0.95, -0.95), Vector2(0.95, -0.95), Vector2(0.0, 0.95)]:
		var gen := WorldGen.new()
		gen.set_seed(int(Args.number("seed", 20261224.0)))
		var u := float(s["half_u"]) * q.x
		var v := float(s["half_v"]) * q.y
		var h := gen.height(float(s["x"]) + float(s["ux"]) * u + float(s["vx"]) * v, float(s["z"]) + float(s["uz"]) * u + float(s["vz"]) * v)
		worst = maxf(worst, absf(h - float(s["y"])))
	check(worst < 0.5, "%s: level at every corner, whatever was loaded first (off by %.2f m)" % [Landmarks.NAMES[s["kind"]], worst])


func _set_down(world: World, v: Vehicle, s: Dictionary, x: Vector3, z: Vector3, at: Vector3, way: Vector3) -> void:
	var p := Vector3(float(s["x"]) - world.origin_x, float(s["y"]) + 0.6, float(s["z"]) - world.origin_z) + x * at.x + z * at.z
	v.place(Transform3D(Basis.looking_at(x * way.x + z * way.z, Vector3.UP), p))
	for i in 30:
		await get_tree().physics_frame


## Holds the car to a line, so that only the ground and what stands on it are under test.
func _follow(world: World, v: Vehicle, s: Dictionary, x: Vector3, z: Vector3, path: PackedVector3Array, speed: float, rough: float, what: String) -> void:
	var falls := world.falls
	var slowest := 1e9
	var low := 1e9
	var high := -1e9
	var jolt := 0.0
	var next := 1
	var i := 0
	var limit := int(120.0 * Engine.physics_ticks_per_second)
	while next < path.size() and i < limit:
		i += 1
		var mid := Vector3(float(s["x"]) - world.origin_x, 0.0, float(s["z"]) - world.origin_z)
		var to := mid + x * path[next].x + z * path[next].z - v.global_position
		to.y = 0.0
		if to.length() < maxf(3.0, speed * 0.15):
			next += 1
			continue
		var t := to.normalized()
		v.linear_velocity = Vector3(t.x * speed, v.linear_velocity.y, t.z * speed)
		v.angular_velocity.y = v.global_basis.z.cross(-t).y * 4.0
		await get_tree().physics_frame
		slowest = minf(slowest, Vector2(v.linear_velocity.x, v.linear_velocity.z).length())
		if i > 60:
			low = minf(low, v.global_position.y - float(s["y"]))
			high = maxf(high, v.global_position.y - float(s["y"]))
			jolt = maxf(jolt, absf(v.linear_velocity.y))
	check(next >= path.size(), "%s: got to the end" % what)
	check(slowest > speed * 0.8, "%s: nothing in the way (slowest %.0f of %.0f km/h)" % [what, slowest * 3.6, speed * 3.6])
	check(jolt < rough, "%s: smooth (at most %.2f m/s up or down, height %.2f to %.2f m)" % [what, jolt, low, high])
	check(world.falls == falls, "%s: never fell through" % what)
