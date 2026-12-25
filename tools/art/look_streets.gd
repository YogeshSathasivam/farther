extends Node
## Pictures of the people in a real street, and what they cost.
##   tools/godot_run.sh 150 --windowed --resolution 1600x900 res://tools/art/look_streets.tscn -- --quit=140 --start=7 --out=/path/prefix [--time=13] [--weather=fair|rain|snow] [--season=winter] [--views=4] [--wait=8] [--vehicle=bus --board=right|left] [--at=x,z | --centre] [--look=lights,stop,open,bench,herd,bird,seat,close,walk] [--seconds=20 to measure]

func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 7)), "time": Args.number("time", 13.0), "weather": Args.text("weather", "fair"), "season": Args.text("season", "summer")})
	session.hud.hidden_for_photo = true
	var world: World = session.world
	var a := world.atmosphere
	a.set("dynamic_weather", false)
	a.set("time_speed", 0.0)
	var people := world.people as People
	var until := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < until and (not world.is_ready() or people.walkways.ways.is_empty()):
		await get_tree().process_frame
	if people.walkways.ways.is_empty() and not Args.has("look"):
		print("FAILED: no pavements near this start")
		get_tree().quit(1)
		return
	if Args.has("at"): # --at=x,z on the map
		var to := Args.text("at", "0,0").split(",")
		session.vehicle.place(world.teleport(float(to[0]), float(to[1])))
		var more := Time.get_ticks_msec() + 20000
		while Time.get_ticks_msec() < more or not world.is_ready():
			await get_tree().process_frame
	if Args.has("centre"):
		await _to_the_centre(world, people, session)
	if Args.has("seconds"):
		await _measure(people, Args.number("seconds", 20))
	var cam := Camera3D.new()
	get_tree().root.add_child(cam)
	cam.make_current()
	cam.fov = Args.number("fov", 48.0)
	var kinds := [0, 0, 0, 0]
	for id: int in people.walkways.ways:
		kinds[(people.walkways.ways[id] as Walkways.Way).kind] += 1
	print("walkways: %d streets, %d links, %d corners, %d crossings, %d joins" % [kinds[0], kinds[1], kinds[2], kinds[3], people.walkways.joins.size()])
	var streets: Array = people.walkways.ways.values().filter(func(w: Walkways.Way) -> bool: return w.kind == Walkways.Kind.STREET and w.length > 40.0)
	streets.sort_custom(func(p: Walkways.Way, q: Walkways.Way) -> bool: return p.mid.distance_to(Vector2(world.focus_x, world.focus_z)) < q.mid.distance_to(Vector2(world.focus_x, world.focus_z)))
	var most := 0.0
	for v in int(Args.number("views", 4)):
		var w: Walkways.Way = streets[v % streets.size()]
		var s := Walkways.spot(w, minf(14.0 + 7.0 * v, w.length - 20.0))
		var back := 1.0 if w.kerb_right else -1.0
		var ahead := Vector3(s[3], 0.0, s[4]) * (1.0 if v % 2 == 0 else -1.0)
		cam.global_position = world.to_local_pos(s[0], s[1], s[2]) + Vector3.UP * 1.6 + Vector3(-s[4], 0.0, s[3]) * back * (2.6 if v % 3 == 1 else 0.4)
		cam.look_at(cam.global_position + ahead * 10.0 + Vector3.DOWN * 0.9)
		people._filling = true
		var frames := 0
		var sum := 0.0
		var end := Time.get_ticks_msec() + int(1000.0 * Args.number("wait", 8.0))
		while Time.get_ticks_msec() < end:
			await get_tree().process_frame
			frames += 1
			if frames > 60:
				sum += people.last_ms
				most = maxf(most, people.last_ms)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [Args.text("out", "street"), v])
		print("view %d: %d people of %d wanted, by shape %s, %.2f ms a frame (native %.2f), %d fps, %s" % [v, people.folk.size(), people.wanted(), people.crowd.sim.drawn(), sum / maxf(frames - 60, 1), people.crowd.sim.get_usec() / 1000.0, Engine.get_frames_per_second(), people.stats])
	print("longest %.2f ms" % most)
	if Args.has("look"):
		for what: String in Args.text("look", "").split(","):
			await _look(what, session, people, cam)
	if Args.has("board"):
		await _board(session, people, cam)
	session.queue_free()
	await get_tree().process_frame
	get_tree().quit(0)


## From street to street towards wherever most people want to be, to the middle of the busiest part.
func _to_the_centre(world: World, people: People, session: DriveSession) -> void:
	for turn in 4:
		var best: Walkways.Way = null
		var most := 0.0
		for w: Walkways.Way in people.walkways.ways.values():
			if w.kind != Walkways.Kind.CROSSING:
				continue
			var sum := 0.0
			for o: Walkways.Way in people.walkways.ways.values():
				if o.kind == Walkways.Kind.STREET and o.mid.distance_to(w.mid) < 170.0:
					sum += o.length * o.lively
			if sum > most:
				most = sum
				best = w
		if best == null:
			return
		print("centre: %.0f m of lively pavement at %.0f %.0f" % [most, best.mid.x, best.mid.y])
		session.vehicle.place(_before(world, best))
		var until := Time.get_ticks_msec() + 25000
		var least := Time.get_ticks_msec() + 5000
		while Time.get_ticks_msec() < least or Time.get_ticks_msec() < until and not (world.is_ready() and people.walkways.settled() and not people._filling):
			await get_tree().process_frame


## On the road a few metres before a crossing, facing it.
func _before(world: World, w: Walkways.Way) -> Transform3D:
	var s := Walkways.spot(w, w.length * 0.5)
	var d := world.roads.get_data(w.road)
	var m := Walkways._mouth(d, w.starts) + Walkways.ACROSS + 9.0
	var length := float(d["length"])
	var r := Walkways._beside(d, minf(m, length) if w.starts else maxf(length - m, 0.0), 0.0, 0.0)
	var way := Vector3(s[0] - r[0], 0.0, s[2] - r[2])
	var along := Vector3(r[3], 0.0, r[4])
	return world.teleport(r[0], r[2], along * signf(along.dot(way)))


## What people cost, frame by frame, with everything as the player has it.
func _measure(people: People, seconds: float) -> void:
	var all: Array[float] = []
	var native := 0.0
	var beasts := 0.0
	var fps := 0.0
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var began := Time.get_ticks_usec()
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		all.append(people.last_ms)
		native += people.crowd.sim.get_usec() / 1000.0
		beasts += (people.world.animals as Animals).last_ms
	fps = all.size() / ((Time.get_ticks_usec() - began) / 1e6)
	var sum := 0.0
	for ms in all:
		sum += ms
	all.sort()
	print("measured: %d people of %d wanted, mean %.2f ms (native %.2f), 99 of 100 under %.2f, longest %.2f, animals %.2f, %.0f fps, %d cars" % [people.folk.size(), people.wanted(), sum / all.size(), native / all.size(), all[int(all.size() * 0.99)], all[-1], beasts / all.size(), fps, (people.world.traffic as Traffic).cars.size()])


## Somebody gets into the player's vehicle, seen from beside it, every half second.
func _board(session: DriveSession, people: People, cam: Camera3D) -> void:
	var car := session.vehicle
	car.freeze = true
	var b := car.global_transform.basis.orthonormalized()
	var side := 1.0 if Args.text("board", "right") == "right" else -1.0
	var p := people.spawn_waiting(car.global_position + b.x * side * 2.6 - b.z * 0.8, -b.x * side, 4)
	cam.global_position = car.global_position + b.x * side * 6.5 - b.z * 2.5 + Vector3.UP * 1.7
	cam.look_at(car.global_position + Vector3.UP * 0.8)
	cam.fov = 44.0
	for i in 40:
		await get_tree().process_frame
	p.board(car)
	for i in 14:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_board%02d.png" % [Args.text("out", "street"), i])
		await get_tree().create_timer(0.5).timeout
	print("boarding: %s" % p.busy)


func _look(what: String, session: DriveSession, people: People, cam: Camera3D) -> void:
	var world: World = session.world
	var near := Vector2(world.focus_x, world.focus_z)
	var at := Vector3.INF
	var from := Vector3.ZERO
	cam.fov = 50.0
	if what in ["seat", "walk", "close"]:
		await _as_seen(what, session, people, cam)
		return
	match what:
		"lights": # people on both sides of the road and on it, as a driver sees them
			var car := session.vehicle
			var b := car.global_transform.basis.orthonormalized()
			for v: Node in car.find_children("*", "", true, false):
				if v is VehicleVisual:
					(v as VehicleVisual).set_lights(true)
			for i in 7:
				var side := [-5.2, 4.6, 0.6, -4.8, 5.0, -5.4, 4.2][i] as float
				people.spawn_waiting(car.global_position - b.z * (9.0 + i * 7.0) + b.x * side, b.x * (1.0 if i % 2 == 0 else -1.0) + b.z * 0.4, 40 + i)
			at = car.global_position - b.z * 20.0 + Vector3.UP * 0.6
			from = car.global_position + Vector3.UP * 1.25 - b.z * 0.4 - b.x * 0.4
		"stop", "open":
			var best: Gatherings.Spot = null
			for s: Gatherings.Spot in people.gatherings._near:
				if (s.use == Gatherings.Use.STOP) == (what == "stop") and (best == null or s.most > best.most):
					best = s
			if best != null:
				at = world.to_local_pos(best.x, best.y + 0.9, best.z)
				from = at + Vector3(best.face.x, 0.0, best.face.y) * (best.half.y + (7.0 if what == "stop" else 9.0)) + Vector3(3.0, 1.2, 2.0)
		"bench": # the nearest person who sits on one
			var eye := cam.global_position + Vector3(world.origin_x, 0.0, world.origin_z)
			var best := 1e9
			for id: int in people.folk:
				var p: Person = people.folk[id]
				if p.busy != "sit":
					continue
				var q := p.place()
				var d := Vector2(q[0], q[2]).distance_to(Vector2(eye.x, eye.z))
				if d < best:
					best = d
					at = world.to_local_pos(q[0], q[1] + 0.75, q[2])
					from = at + Vector3(-sin(q[3]), 0.12, -cos(q[3])) * 3.4 + Vector3(cos(q[3]), 0.0, -sin(q[3])) * 1.6
		"herd", "bird":
			var list: Array = []
			if what == "bird":
				list = (world.animals as Animals).loose.filter(func(b: Animals.Beast) -> bool: return b.kind == "bird")
			else:
				for h: Variant in (world.animals as Animals).herds.values():
					if h is Dictionary:
						list.append_array((h as Dictionary).get("beasts", []))
			var best := 1e9
			for b: Animals.Beast in list:
				var d := Vector2(b.x, b.z).distance_to(near)
				if d < best:
					best = d
					at = world.to_local_pos(b.x, b.y + 0.8, b.z)
			from = at + Vector3(9.0, 1.8, 7.0) * (0.35 if what == "bird" else 1.0)
	if not at.is_finite():
		print("nothing to see for ", what)
		return
	cam.global_position = from
	cam.look_at(at)
	people._filling = true
	for k in 3:
		await get_tree().create_timer(5.0 if k == 0 else 1.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s%d.png" % [Args.text("out", "street"), what, k])


## What the player sees: from the driver's seat with somebody on the crossing ahead, or people close by as they walk
## ("walk") or wait for a bus ("close"), each from the front at eye height.
func _as_seen(what: String, session: DriveSession, people: People, cam: Camera3D) -> void:
	var world: World = session.world
	var shot := 0
	var seen := {}
	if what == "seat":
		session.rig.mode = CameraRig.MODES.find("Cockpit")
		session.rig.snap()
		session.rig.camera.make_current()
		for v: Node in session.vehicle.find_children("*", "", true, false):
			if v is VehicleVisual:
				(v as VehicleVisual).set_lights(float(world.atmosphere.get("daylight")) < 0.4)
	var until := Time.get_ticks_msec() + 60000
	while shot < Args.number("shots", 3) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
		var best: Person = null
		var near := 28.0 if what == "seat" else 150.0
		var by := session.vehicle.global_position
		var ahead := -session.vehicle.global_transform.basis.z
		for p: Person in people.folk.values():
			if seen.has(p) or p.shown < 1.0 or not p.alive():
				continue
			var q := p.place()
			var o := world.to_local_pos(q[0], q[1], q[2])
			var d := o.distance_to(by)
			var fits := (p.on_crossing != 0 or float(world.atmosphere.get("daylight")) < 0.4) and (o - by).normalized().dot(ahead) > 0.85 if what == "seat" else (p.busy == "stop" if what == "close" else p.busy == "" and people.crowd.sim.doing(p.id) == 1)
			if fits and d < near and d > 5.0:
				near = d
				best = p
		if best == null:
			continue
		seen[best] = true
		if what != "seat":
			for i in 40: # so that the close model and its shadow are there
				var q := best.place()
				var face := Vector3(-sin(q[3]), 0.0, -cos(q[3]))
				var o := world.to_local_pos(q[0], q[1], q[2])
				cam.global_position = o + face * 2.3 + Vector3(face.z, 0.0, -face.x) * 0.9 + Vector3.UP * 1.55
				cam.look_at(o + Vector3.UP * 1.2)
				cam.make_current()
				await get_tree().process_frame
				if not best.alive():
					break
		if not best.alive():
			print("gone while looking")
			continue
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s%d.png" % [Args.text("out", "street"), what, shot])
		var now := best.place()
		var from_car := world.to_local_pos(now[0], now[1], now[2])
		print("%s%d: %s shown %.2f fading %.0f doing %d %.1f m from the camera, busy '%s', drawn %s" % [what, shot, people.crowd.cast.names[best.model], best.shown, best.fading, people.crowd.sim.doing(best.id), from_car.distance_to(get_viewport().get_camera_3d().global_position), best.busy, people.crowd.sim.drawn()])
		shot += 1
		if what == "seat":
			await get_tree().create_timer(3.0).timeout
	print("%s: %d pictures" % [what, shot])
	if what == "seat":
		cam.make_current()
