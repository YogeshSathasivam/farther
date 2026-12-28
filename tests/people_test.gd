extends Node
## People: they get clear of a car from any side and at any speed, keep to the pavements and off the walls, cross
## only when they may, get into and out of every vehicle, and cost little time.
##   tools/godot_run.sh 150 --headless --fixed-fps 60 res://tests/people_test.tscn

const Pace := preload("res://tests/pace.gd")
const DT := 1.0 / 60.0

var failures := 0


## Stands in for a vehicle where only its size and doors matter.
class Stand:
	extends Node3D
	var linear_velocity := Vector3.ZERO
	var spec: Dictionary
	var doors: Doors

	func _enter_tree() -> void:
		(get_parent() as World).shifted.append(_shift)

	func _exit_tree() -> void:
		(get_parent() as World).shifted.erase(_shift)

	func _shift(by: Vector3) -> void: # stays where it is in the world when the scene's origin moves
		global_position += by


## Doors that open at once when told to; a vehicle without them has doors that are only drawn on.
class Doors extends RefCounted:
	var stuck := false
	var all: Array = []
	var wide := {}

	func names() -> Array:
		return all

	func open(n: String, on: bool = true) -> void:
		wide[n] = on

	func is_open(n: String) -> bool:
		return wide.get(n, false) and not stuck


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	_cars_at_crowds()
	await _in_town()
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## A car goes through 60 people who walk and stand about, straight, turning and sliding.
func _cars_at_crowds() -> void:
	var crowd := PeopleCrowd.new(get_viewport().find_world_3d().scenario)
	var sim := crowd.sim
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var touched := 0
	var gone := 0
	var runs := 0
	var told := 0
	var worst := 9.0
	for kmh: float in [6.0, 15.0, 30.0, 50.0, 80.0, 120.0, 180.0]:
		for turn: float in [0.0, 0.35, -0.9]:
			sim.clear()
			var ids: Array[int] = []
			for i in 60:
				var x := rng.randf_range(-5.0, 5.0)
				var z := rng.randf_range(-60.0, 0.0)
				var id := sim.add(rng.randi() % crowd.cast.names.size(), x, 0.0, z, rng.randf() * TAU, 1.0, crowd.colours(0, rng), i)
				ids.append(id)
				if i % 3 > 0:
					sim.follow(id, PackedFloat64Array([x, 0.0, z, x + rng.randf_range(-3.0, 3.0), 0.0, z + (40.0 if i % 2 == 0 else -40.0)]), 1.35, 0.0, 0.9, 0.9)
				else:
					sim.play(id, PeopleCrowd.Clip.STAND, 0.0)
			# Half of them far away, where people are moved only every fourth frame.
			var eye := Vector3(0.0, 2.0, 10.0 if runs % 2 == 0 else 140.0)
			sim.set_rests(2, 4)
			runs += 1
			var at := Vector2(-1.0, 45.0)
			var way := Vector2(0.0, -1.0)
			var v := kmh / 3.6
			var time := 0.0
			while time < minf(130.0 / v, 12.0):
				time += DT
				way = way.rotated(turn * DT * minf(1.0, 8.0 / v) * (1.0 if fmod(time, 3.0) < 1.5 else -1.0))
				at += way * v * DT
				var nose := way.rotated(turn * 0.5) # sliding a little
				sim.set_threats(PackedFloat64Array([at.x, at.y, way.x * v, way.y * v, nose.x, nose.y, 2.3, 0.95, 1.0]))
				sim.draw(DT, eye, 0.0, 0.0)
				var news := sim.take_news()
				for k in range(0, news.size(), 3):
					told += int(news[k + 1] == 2 or news[k + 1] == 3)
					if news[k + 1] == 4:
						gone += 1
						ids.erase(news[k])
				for id in ids:
					var p := sim.get_place(id)
					var d := Vector2(p[0], p[2]) - at
					var out := maxf(absf(d.dot(nose)) - 2.3, absf(d.dot(nose.orthogonal())) - 0.95)
					worst = minf(worst, out)
					if out < 0.15:
						touched += 1
	_stands_again(crowd)
	_back_on_the_line(crowd)
	sim.clear()
	check(touched == 0, "no car touched anybody in %d runs through 60 people at 6 to 180 km/h (nearest %.2f m)" % [runs, worst])
	check(worst < 1.0, "and they do not run from cars that are far off")
	check(told > runs * 5, "they jumped clear %d times" % told)
	check(gone < runs * 60 * 0.04, "%d of %d had nowhere to go and were taken away" % [gone, runs * 60])


## Somebody who stood when a car came goes back to the same place, and does not stay in the road.
func _stands_again(crowd: PeopleCrowd) -> void:
	var sim := crowd.sim
	sim.clear()
	var id := sim.add(0, 0.6, 0.0, 0.0, 1.0, 1.0, crowd.colours(0, RandomNumberGenerator.new()), 3)
	sim.play(id, PeopleCrowd.Clip.STAND, 0.0)
	var far := 0.0
	var z := 30.0
	for i in 60 * 12:
		z -= 10.0 * DT
		sim.set_threats(PackedFloat64Array([0.0, z, 0.0, -10.0, 0.0, -1.0, 2.3, 0.95, 1.0]))
		sim.draw(DT, Vector3(0.0, 2.0, 10.0), 0.0, 0.0)
		var p := sim.get_place(id)
		far = maxf(far, Vector2(p[0] - 0.6, p[2]).length())
	var at := sim.get_place(id)
	check(far > 0.5 and Vector2(at[0] - 0.6, at[2]).length() < 0.1 and sim.doing(id) == 0, "somebody who stood jumped %.1f m aside and is back, %.2f m from where they stood" % [far, Vector2(at[0] - 0.6, at[2]).length()])


## Somebody at the end of a short walk who jumped on past it, or back before its start, walks back at once.
func _back_on_the_line(crowd: PeopleCrowd) -> void:
	var sim := crowd.sim
	for side: float in [1.0, -1.0]:
		sim.clear()
		var line := PackedFloat64Array([-2.0, 0.0, 0.0, 0.0, 0.0, 0.0]) if side > 0.0 else PackedFloat64Array([0.0, 0.0, 0.0, 4.0, 0.0, 0.0])
		var id := sim.add(0, line[0], 0.0, 0.0, -PI * 0.5, 1.0, crowd.colours(0, RandomNumberGenerator.new()), 3)
		sim.follow(id, line, 1.1 if side > 0.0 else 0.0, 0.0, 0.5, 0.5)
		var z := 45.0
		var far := 0.0
		var clear_for := 0.0
		var out_for := 0.0
		for i in 60 * 14:
			z -= 10.0 * DT
			sim.set_threats(PackedFloat64Array([-0.6 * side, z, 0.0, -10.0, 0.0, -1.0, 2.3, 0.95, 1.0]))
			sim.draw(DT, Vector3(0.0, 2.0, 10.0), 0.0, 0.0)
			var out := sim.get_place(id)[0] * side
			far = maxf(far, out)
			clear_for += DT if sim.doing(id) == 4 or sim.doing(id) == 5 else 0.0
			out_for += DT if out > 0.35 else 0.0
		check(far > 0.8 and out_for - clear_for < 2.0, "somebody %s of their way jumped %.1f m on, and was back %.1f s after the fright" % ["at the end" if side > 0.0 else "at the start", far, out_for - clear_for])


## New people come as fast on a slow machine: 13 pictures a second here.
func _fills_when_slow(people: People) -> void:
	people.set_process(false)
	var walkers := people.folk.values().filter(func(p: Person) -> bool: return p.spot == null and p.with == null and not p.job)
	for k in mini(100, walkers.size()):
		people._drop(walkers[k])
	var before := people.folk.size()
	for i in 13 * 8:
		await get_tree().physics_frame
		people._process(1.0 / 13.0)
	people.set_process(true)
	check(people.folk.size() > before + 60, "at 13 pictures a second %d of 100 missing people are back after 8 seconds" % (people.folk.size() - before))


## The renderer must look for people where they are, however far off the scene's origin is, and nobody may be missing in
## the frame in which it moves.
func _where_the_renderer_looks(world: World, people: People) -> void:
	var sim := people.crowd.sim
	var eye := get_viewport().get_camera_3d().global_position
	var lost := 0
	for off: float in [0.0, 700.0, -1500.0]:
		sim.draw(0.001, eye - Vector3(off, 0.0, 0.0), world.origin_x + off, world.origin_z)
		for id: int in people.folk:
			lost += 0 if sim.in_box(id, world.origin_x + off, world.origin_z) else 1
	check(lost == 0, "%d of %d people are where the renderer would not look, with its origin up to 1500 m away" % [lost, people.folk.size()])
	await get_tree().process_frame
	await get_tree().process_frame
	var least := 1.0
	lost = 0
	for by: float in [World.SHIFT, -World.SHIFT]:
		var before := _in_reach(people)
		await get_tree().physics_frame
		world.origin_x += by
		RenderingServer.global_shader_parameter_set("world_origin", Vector3(world.origin_x, 0.0, world.origin_z))
		world.terrain.shift_origin()
		world.water.shift_origin()
		world.roads.shift_origin()
		world._shift_pending += Vector3(-by, 0.0, 0.0)
		world._apply_shift()
		await get_tree().process_frame # comes before anything is drawn
		for i in 5:
			await get_tree().process_frame # what the frame before it has drawn
			least = minf(least, float(_in_reach(people)) / before)
			for id: int in people.folk:
				lost += 0 if sim.in_box(id, world.origin_x, world.origin_z) else 1
			lost += (world.animals as Animals).outside()
	check(least > 0.9 and lost == 0, "when the origin moves, never fewer than %.0f %% of the people are drawn, %d of them where the renderer would not look" % [least * 100.0, lost])


func _in_reach(people: People) -> int:
	var by_shape := people.crowd.sim.drawn()
	return by_shape[0] + by_shape[1] + by_shape[2] + by_shape[3]


func _in_town() -> void:
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": int(Args.number("start", 7)), "time": 13.0, "weather": "fair"})
	var world: World = session.world
	world.atmosphere.set("dynamic_weather", false)
	world.atmosphere.set("time_speed", 0.0)
	var people := world.people as People
	Settings.put("people/density", "normal")
	for i in 9000:
		await get_tree().process_frame
		if world.is_ready() and people.walkways.ways.size() > 20 and not people._filling:
			break
	await _to_a_busy_corner(world, people, session)
	var aim := people.wanted()
	check(aim > 40, "the city wants %d people at one o'clock" % aim)
	check(people.folk.size() >= aim * 0.75, "%d are about" % people.folk.size())
	await _fills_when_slow(people)
	var ms := 0.0
	var frames := 0
	var off := 0
	var seen := 0
	var walls := 0
	var red := 0
	var crossing := {}
	var traffic := world.traffic as Traffic
	await _where_the_renderer_looks(world, people)
	var sunk := PackedFloat32Array()
	for id: int in people.folk: # on their way across already: that light was seen by nobody here
		if (people.folk[id] as Person).on_crossing != 0:
			crossing[people.folk[id]] = true
	for i in 60 * 40:
		await get_tree().process_frame
		ms += people.last_ms
		frames += 1
		for id: int in people.folk:
			var p: Person = people.folk[id]
			if p.on_crossing != 0 and not crossing.has(p):
				crossing[p] = true
				var w: Walkways.Way = people.walkways.ways.get(p.on_crossing)
				if w != null and traffic.signals.has(w.node) and traffic.signal_state(w.node, w.road) != Traffic.SIG_RED:
					# They looked in the frame before: a light that changed since then was still red.
					red += int(traffic.signal_state(w.node, w.road) != Traffic.SIG_GREEN or float(traffic.signals[w.node]["t"]) > 0.0)
		if i % 30 != 0:
			continue
		var space := people.get_world_3d().direct_space_state
		for id: int in people.folk:
			var p: Person = people.folk[id]
			if people.crowd.sim.doing(id) >= 4 or p.spot != null or p.busy == "enter" or p.busy == "exit":
				continue
			var at := p.place()
			var near := _nearest(people.walkways, at[0], at[2])
			seen += 1
			if near[0] > 1.35:
				off += 1
				if off < 6 and Args.has("verbose"):
					print("    off the pavement by %.2f: busy '%s', doing %d, way kind %s" % [near[0], p.busy, people.crowd.sim.doing(id), str((near[1] as Walkways.Way).kind)])
			var floor_ := people.ground(at[0], at[1], at[2])
			if absf(floor_ - at[1]) < 1.0: # nothing solid there otherwise: far streets have no floor yet
				sunk.append(floor_ - at[1])
				if absf(floor_ - at[1]) > 0.05 and sunk.size() % 40 == 0 and Args.has("verbose"):
					print("    feet %.3f from the ground: way kind %d, busy '%s', at %.1f %.1f" % [at[1] - floor_, (near[1] as Walkways.Way).kind, p.busy, at[0], at[2]])
			var a := world.to_local_pos(near[2], at[1] + 1.1, near[3])
			var b := world.to_local_pos(at[0], at[1] + 1.1, at[2])
			if a.distance_to(b) > 0.1 and not space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty():
				walls += 1
				if walls < 8 and Args.has("verbose"):
					print("    behind a wall: busy '%s', way kind %d, %.2f off, at %.0f %.0f" % [p.busy, (near[1] as Walkways.Way).kind, near[0], at[0], at[2]])
	check(seen > 1000 and off < seen * 0.004, "%d of %d looks found somebody off the pavement" % [off, seen])
	check(walls == 0, "%d were behind a wall" % walls)
	sunk.sort()
	var deep := 0
	for d in sunk:
		deep += 1 if absf(d) > 0.05 else 0
	print("  ground under the feet: from %.3f to %.3f m, %d of %d looks more than 5 cm out" % [-sunk[sunk.size() * 99 / 100], -sunk[sunk.size() / 100], deep, sunk.size()])
	var waiting := people.folk.values().filter(func(p: Person) -> bool: return p.gate_wait > 0.0).size()
	var longest := 0.0
	for p: Person in people.folk.values():
		longest = maxf(longest, people.clock - p.gate_wait if p.gate_wait > 0.0 else 0.0)
	print("  %d stand at a kerb, one for %.0f seconds" % [waiting, longest])
	check(people.stats["crossed"] > 3 and red == 0, "%d crossings of the road, %d of them against the light" % [people.stats["crossed"], red])
	print("  %.2f ms a frame for %d people (native %.2f)" % [ms / frames, people.folk.size(), people.crowd.sim.get_usec() / 1000.0])
	check(ms / frames < 1.5 * Pace.of_machine(), "time stays small even on a busy machine")
	await _at_stops(world, people)
	print("  %d went into buildings" % people.stats["entered"])
	await _boarding(world, people, session)
	await _held_up(world, people, session)
	await _driven_off(world, people, session)
	await _on_benches(world, people, session)
	aim = people.wanted()
	world.atmosphere.set("time_hours", 3.0)
	check(aim > 20 and people.wanted() < aim * 0.25, "at three at night only %d want to be out" % people.wanted())
	Settings.put("people/density", "off")
	check(people.wanted() == 0, "with nobody chosen, nobody comes")
	Settings.put("people/density", "normal")
	session.queue_free()
	await get_tree().process_frame


## To the crossing with the most others near it: that is where a town is a town.
func _to_a_busy_corner(world: World, people: People, session: DriveSession) -> void:
	var over: Array = people.walkways.ways.values().filter(func(w: Walkways.Way) -> bool: return w.kind == Walkways.Kind.CROSSING)
	var here := Vector2(world.focus_x, world.focus_z)
	var by := over.map(func(w: Walkways.Way) -> int: return roundi(w.mid.distance_to(here)))
	by.sort()
	print("  the nearest crossing is %d m from the start, there are %d" % [by[0] if not by.is_empty() else -1, by.size()])
	var best: Walkways.Way = null
	var most := 0
	for w: Walkways.Way in over:
		var n := over.filter(func(o: Walkways.Way) -> bool: return o.mid.distance_to(w.mid) < 120.0).size()
		if n > most:
			most = n
			best = w
	if best == null:
		return
	session.vehicle.place(world.teleport(best.mid.x + 30.0, best.mid.y))
	for i in 9000:
		await get_tree().process_frame
		if i > 60 and world.is_ready() and people.walkways.settled() and not people._filling:
			break


## Distance to the nearest way, the way, and the point on it.
func _nearest(ways: Walkways, x: float, z: float) -> Array:
	var best: Array = [1e12, null, 0.0, 0.0]
	var p := Vector2(x, z)
	for id: int in ways.ways:
		var w: Walkways.Way = ways.ways[id]
		if w.mid.distance_to(p) > w.length * 0.5 + 6.0:
			continue
		for i in w.points.size() / 3 - 1:
			var a := Vector2(w.points[i * 3], w.points[i * 3 + 2])
			var b := Vector2(w.points[i * 3 + 3], w.points[i * 3 + 5])
			var l := b - a
			var t := clampf((p - a).dot(l) / maxf(l.length_squared(), 1e-9), 0.0, 1.0)
			var q := a + l * t
			if q.distance_to(p) < best[0]:
				best = [q.distance_to(p), w, q.x, q.y]
	return best


## At the nearest bus stop somebody waits, stands on the ground, and nobody inside the shelter's posts.
func _at_stops(world: World, people: People) -> void:
	var before := get_viewport().get_camera_3d()
	var cam := Camera3D.new()
	world.add_child(cam)
	var best: Gatherings.Spot = null
	for s: Gatherings.Spot in people.gatherings._near:
		if s.use == Gatherings.Use.STOP and (best == null or s.most > best.most):
			best = s
	if best == null:
		print("  no bus stop near this start")
		return
	cam.make_current()
	cam.global_position = world.to_local_pos(best.x + best.face.x * 9.0, best.y + 2.0, best.z + best.face.y * 9.0)
	people._filling = true
	var most := 0
	for i in 60 * 12:
		await get_tree().process_frame
		most = maxi(most, people.gatherings.waiting_at(best.id).size())
	var stuck := 0
	for p: Person in people.gatherings.waiting_at(best.id):
		var at := p.place()
		if not people.gatherings._free(at[0], at[1], at[2]) or absf(people.ground(at[0], at[1], at[2]) - at[1]) > 0.1:
			stuck += 1
	check(most > 0 and stuck == 0, "%d wait at the bus stop, %d of them in a wall or off the ground" % [most, stuck])
	before.make_current()
	cam.queue_free()


## In a part of the city with benches: does anybody sit down, and on the bench itself?
func _on_benches(world: World, people: People, session: DriveSession) -> void:
	var sitting: Array = []
	var seen := {}
	# From street to street, until some of those near have benches.
	for i in 14:
		if world.towns.call("benches_near", world.focus_x, world.focus_z, 60.0).size() > 1:
			break
		var best: Walkways.Way = null
		for id: int in people.walkways.ways:
			var w: Walkways.Way = people.walkways.ways[id]
			if w.kind != Walkways.Kind.STREET or seen.has(Vector2i(w.mid / 90.0)):
				continue
			if best == null or w.lively > best.lively + 0.01 or w.lively > best.lively - 0.01 and w.mid.distance_to(Vector2(world.focus_x, world.focus_z)) < best.mid.distance_to(Vector2(world.focus_x, world.focus_z)):
				best = w
		if best == null:
			break
		seen[Vector2i(best.mid / 90.0)] = true
		session.vehicle.place(world.teleport(best.mid.x, best.mid.y))
		for k in 60 * 6:
			await get_tree().process_frame
	print("  %d benches within 60 m after %d moves" % [world.towns.call("benches_near", world.focus_x, world.focus_z, 60.0).size(), seen.size()])
	for i in 60 * 40:
		await get_tree().process_frame
		if i % 30 == 0 and world.is_ready():
			sitting = people.folk.values().filter(func(p: Person) -> bool: return p.busy == "sit")
			if sitting.size() > 3:
				break
	var off := 0
	for p: Person in sitting:
		var at := p.place()
		var on := false
		for b: Array in world.towns.call("benches_near", at[0], at[2], 40.0): # a bench may stand past the edge of the square it belongs to
			on = on or Vector2(float(b[0]) - at[0], float(b[2]) - at[2]).length() < 0.8 and absf(float(b[1]) - at[1]) < 0.3
		off += int(not on)
	check(sitting.size() > 0 and off == 0, "%d sit on benches, %d of them beside one" % [sitting.size(), off])
	# Whoever a car frightens off a bench goes on along the pavement beside it, not across the town.
	for p: Person in sitting:
		people.crowd.sim.set_sit(p.id, -1.0, 0.0, 0.25)
		p.busy = "about"
	var walks := {}
	var astray := {}
	for i in 60 * 24:
		await get_tree().process_frame
		if i % 30 != 0:
			continue
		for p: Person in sitting:
			if not p.alive() or p.fading < 0.0:
				continue
			if p.busy == "" and people.walkways.ways.has(p.way): # some go in at a door later on; in a park with no pavement near they stand
				walks[p] = true
			# All have thought about it after 20 seconds at the latest.
			if p.busy == "stroll" or i > 60 * 20 and p.spot != null or p.busy == "" and p.way != 0 and not people.walkways.ways.has(p.way):
				astray[p] = true
	check(walks.size() > 0 and astray.is_empty(), "%d got up and walked on along a pavement, %d went anywhere else" % [walks.size(), astray.size()])


func _held_up(world: World, people: People, session: DriveSession) -> void:
	var road := session.vehicle.global_transform
	for what: String in ["by doors that stay shut", "by people in the way", "by a car that will not stop driving past them", "by a bus that moves on"]:
		var v := Stand.new()
		v.spec = VehicleSpecs.get_spec("bus")
		v.doors = Doors.new()
		v.doors.all = (v.spec["doors"] as Array).map(func(d: Dictionary) -> String: return d["name"])
		v.doors.stuck = what.contains("doors")
		world.add_child(v)
		v.global_transform = road.translated_local(Vector3(0.0, 0.0, -14.0))
		var p := people.spawn_waiting(v.to_global(Vector3(4.0, 0.0, -3.0)), Vector3.LEFT, 5)
		var said := {}
		p.boarded.connect(func() -> void: said["in"] = true)
		p.left.connect(func() -> void: said["out"] = true)
		p.board(v)
		var crowd: Array[Person] = []
		if what.contains("people"):
			for i in 14:
				var o := people.spawn_waiting(v.to_global(People._stand_at(p.door) + Vector3(0.1 + 0.45 * (i / 5), 0.0, 0.5 * (i % 5) - 1.0)), Vector3.LEFT, 20 + i)
				if o != null:
					crowd.append(o)
		var took := PackedFloat32Array([0.0, 0.0])
		for part in 2:
			var word: String = ["in", "out"][part]
			while took[part] < 90.0 and not said.has(word) and p.alive():
				await get_tree().process_frame
				took[part] += DT
				if what.contains("car"):
					var z := fposmod(took[part] * 9.0, 40.0) - 20.0
					session.vehicle.global_transform = v.global_transform.translated_local(Vector3(4.0, 0.3, -z))
					session.vehicle.linear_velocity = v.global_transform.basis.z * -9.0
				elif what.contains("moves on") and part == 0 and took[0] > 1.0 and took[0] < 3.0:
					v.global_position += v.global_transform.basis.z * -1.3 * DT
			if part == 0 and said.has("in"):
				p.leave(v, null, [v.to_global(Vector3(4.5, 0.0, 2.0))])
			elif part == 0:
				break
		check(said.has("in") and said.has("out"), "in after %.0f s and out after %.0f s when held up %s%s" % [took[0], took[1], what, "" if said.has("out") else ": alive %s, busy '%s', stage %d" % [p.alive(), p.busy, p.stage]])
		for o in crowd + [p]:
			o.release()
			if o.alive():
				people._drop(o)
		v.queue_free()
	session.vehicle.global_transform = road
	session.vehicle.linear_velocity = Vector3.ZERO
	print("  %d were simply there after waiting too long" % people.stats["late"])


## A bus that drives off for good takes nobody along who is still outside, and puts nobody down who is still inside.
func _driven_off(world: World, people: People, session: DriveSession) -> void:
	var road := session.vehicle.global_transform.translated_local(Vector3(0.0, 0.0, -14.0))
	for opens in [true, false]:
		for after: float in [1.0, 3.6, 4.3, 5.2, 7.0]:
			var v := Stand.new()
			v.spec = VehicleSpecs.get_spec("bus")
			v.doors = Doors.new()
			v.doors.all = (v.spec["doors"] as Array).map(func(d: Dictionary) -> String: return d["name"]) if opens else []
			world.add_child(v)
			v.global_transform = road
			var p := people.spawn_waiting(v.to_global(Vector3(4.0, 0.0, -3.0)), Vector3.LEFT, 5)
			var home := p.place()
			var said := {}
			for word: String in ["boarded", "left", "left_behind", "arrived"]:
				p.connect(word, func() -> void: said[word] = said.get(word, 0) + 1)
			p.board(v)
			var time := 0.0
			var wrong := 0
			while time < 60.0 and not said.has("arrived") and not (said.has("boarded") and time > 12.0):
				await get_tree().process_frame
				time += DT
				_drive(v, time > after)
				if said.has("left_behind") and p.vehicle != null:
					wrong += 1
			if said.has("left_behind"):
				var at := p.place()
				check(not said.has("boarded") and wrong == 0 and p.busy == "wait" and p.shown > 0.99 and Vector2(at[0] - home[0], at[2] - home[2]).length() < 0.6, "left behind by a bus that drives off after %.1f s, and waiting again after %.0f s" % [after, time])
			else:
				check(said.get("boarded", 0) == 1 and p.busy == "ride", "already inside when the bus drives off after %.1f s" % after)
				# Getting out: only when it stands, and never beside it while it moves.
				p.leave(v, null, [v.to_global(Vector3(4.5, 0.0, 2.0))])
				var beside := 0
				var sat := 0
				time = 0.0
				while time < 70.0 and not said.has("left"):
					await get_tree().process_frame
					time += DT
					_drive(v, time < 5.0 or time > 6.0 + after * 0.5 and time < 14.0)
					if p.busy == "ride" or p.busy == "leave" and p.stage < 0:
						sat += 1
					if v.linear_velocity.length() > 0.6 and p.vehicle == null and p.busy != "off" and not said.has("left"):
						beside += 1
				check(said.has("left") and time > 5.0 and sat > 200 and beside == 0, "getting out of a bus that stands only for %.1f s and then again: out after %.0f s" % [after * 0.5 + 1.0, time])
			p.release()
			if p.alive():
				people._drop(p)
			v.queue_free()


func _drive(v: Stand, on: bool) -> void:
	var most := 7.0 if on else 0.0
	v.linear_velocity = v.global_transform.basis.z * -move_toward(v.linear_velocity.length(), most, 2.5 * DT if on else 6.0 * DT)
	v.global_position += v.linear_velocity * DT


func _boarding(world: World, people: People, session: DriveSession) -> void:
	var road := session.vehicle.global_transform
	var traffic := world.traffic as Traffic
	for k in VehicleSpecs.ORDER.size() + 3:
		var tight := k == VehicleSpecs.ORDER.size() + 2 # a taxi with a parked car a metre from its side
		var id: String = "taxi" if tight else VehicleSpecs.ORDER[k % VehicleSpecs.ORDER.size()]
		var opens := tight or k < VehicleSpecs.ORDER.size()
		var v := Stand.new()
		v.spec = VehicleSpecs.get_spec(id)
		if opens:
			v.doors = Doors.new()
			v.doors.all = (v.spec.get("doors", []) as Array).map(func(d: Dictionary) -> String: return d["name"])
			if v.doors.all.is_empty():
				v.doors.all = [""] # the one beside the passenger's seat
		world.add_child(v)
		v.global_transform = road.translated_local(Vector3(0.0, 0.0, -14.0))
		# The jobs clear the bays where people get in, and so does this.
		for c: TrafficCar in traffic.cars.duplicate():
			if not c.temporary and c.global_position.distance_to(v.global_position) < 9.0:
				traffic.remove(c)
				world.towns.set("parked_count", int(world.towns.get("parked_count")) - 1)
		var beside: TrafficCar = null
		if tight:
			var at := v.to_global(Vector3(float(v.spec["width"]) * 0.5 + 0.95 + float(VehicleSpecs.get_spec("pickup")["width"]) * 0.5, 0.0, 1.1))
			beside = traffic.add_parked(at + Vector3(world.origin_x, 0.0, world.origin_z), -v.global_transform.basis.z, 0.7)
			await get_tree().process_frame
		var p := people.spawn_waiting(v.to_global(Vector3(4.0, 0.0, -3.0)), Vector3.LEFT, 11)
		var said := {}
		p.boarded.connect(func() -> void: said["in"] = true)
		p.left.connect(func() -> void: said["out"] = true)
		p.board(v)
		var most := 0.0
		var stage := 0
		var last := Vector3.INF
		for i in 60 * 30:
			await get_tree().process_frame
			if p.busy == "board":
				var hips := p.inside + Basis(Vector3.UP, p.inside_yaw) * people.crowd.sim.get_joint(p.id, 0)
				if last != Vector3.INF and p.shown > 0.05:
					if hips.distance_to(last) > most:
						most = hips.distance_to(last)
						stage = p.stage
				last = hips
			if said.has("in"):
				break
		var seated := said.has("in") and p.busy == "ride"
		if seated:
			# A drive round the corner, then out again.
			for i in 30:
				v.global_position += v.global_transform.basis.z * -0.1
				await get_tree().process_frame
			p.leave(v, null, [v.to_global(Vector3(4.5, 0.0, 2.0))])
			for i in 60 * 45: # an old person needs 18 s to get out of a bus when nobody is in the way
				await get_tree().process_frame
				if said.has("out"):
					break
		var shut := v.doors == null or not v.doors.wide.values().has(true)
		check(seated and said.has("out") and most < 0.1 and p.shown > 0.99 and shut, "in and out of the %s%s, never more than %.2f m at once (step %d)" % [id, " beside a parked car" if tight else ("" if opens else " with doors that stay shut"), most, stage])
		if not (seated and said.has("out") and p.shown > 0.99 and shut):
			print("    seated %s, out %s, shown %.2f, doors shut %s, busy '%s', stage %d" % [seated, said.has("out"), p.shown, shut, p.busy, p.stage])
		p.release()
		if p.alive():
			people._drop(p)
		if beside != null:
			traffic.remove(beside)
		v.queue_free()
