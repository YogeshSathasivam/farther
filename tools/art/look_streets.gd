extends Node
## Pictures of the people in a real street, and what they cost.
##   tools/godot_run.sh 150 --windowed --resolution 1600x900 res://tools/art/look_streets.tscn -- --quit=140 --start=7 --out=/path/prefix [--time=13] [--weather=fair|rain|snow] [--season=winter] [--views=4] [--wait=8] [--vehicle=bus --board=right|left] [--at=x,z | --centre] [--look=lights,stop,open,bench,herd,bird,seat,close,walk,feet,cost,districts] [--seconds=20 to measure]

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
	var by_turn := [0.0, 0.0, 0.0, 0.0, 0.0] # the longest with each quarter of the thinking, and with none
	var turn := -1
	var native := 0.0
	var beasts := 0.0
	var fps := 0.0
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var began := Time.get_ticks_usec()
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		all.append(people.last_ms)
		var k := 4 if people._turn_of == turn else people._turn_of
		turn = people._turn_of
		by_turn[k] = maxf(by_turn[k], people.last_ms)
		native += people.crowd.sim.get_usec() / 1000.0
		beasts += (people.world.animals as Animals).last_ms
	print("measured: longest frame when it looks for pavements %.2f, streets %.2f, who is missing %.2f, places %.2f, none of these %.2f ms" % by_turn)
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


## Drives about the town in jumps, and counts who can be seen from the driver's seat in each kind of district.
func _districts(session: DriveSession, people: People, cam: Camera3D) -> void:
	var world: World = session.world
	var from := Vector2(session.vehicle.global_position.x + world.origin_x, session.vehicle.global_position.z + world.origin_z)
	var by := {}
	var n := 0
	for ring in [0, 1, 2, 3]:
		for k in maxi(int(ring) * 6, 1):
			var to := from + Vector2.from_angle(TAU * k / maxf(ring * 6.0, 1.0)) * float(ring) * 330.0
			session.vehicle.place(world.teleport(to.x, to.y))
			session.rig.snap()
			session.rig.camera.make_current()
			var began := Time.get_ticks_msec()
			var first := -1
			await get_tree().process_frame
			while Time.get_ticks_msec() < began + 1500 or Time.get_ticks_msec() < began + 20000 and people.ready_share() < 1.0:
				if first < 0 and Time.get_ticks_msec() > began + 100 and people.folk.size() > 3:
					first = Time.get_ticks_msec() - began
				await get_tree().process_frame
			var full := Time.get_ticks_msec() - began
			cam.global_transform = Transform3D(Basis(Vector3.UP, session.vehicle.global_rotation.y), session.visual.to_global(session.visual.spec["seat"]))
			cam.make_current()
			await get_tree().process_frame
			var near: Walkways.Way = null
			var least := 60.0
			for w: Walkways.Way in people.walkways.ways.values():
				var d := w.mid.distance_to(Vector2(people.eye.x + world.origin_x, people.eye.z + world.origin_z)) - w.length * 0.5
				if d < least:
					least = d
					near = w
			var what: String = LotUse.DISTRICTS[near.district] if near != null else "no pavement"
			var seen := [0, 0]
			for id: int in people.folk:
				var at := (people.folk[id] as Person).place()
				var p := world.to_local_pos(at[0], at[1] + 1.0, at[2])
				if cam.is_position_in_frustum(p):
					seen[0] += 1 if p.distance_to(cam.global_position) < 60.0 else 0
					seen[1] += 1 if p.distance_to(cam.global_position) < 120.0 else 0
			if not by.has(what):
				by[what] = []
			(by[what] as Array).append([seen[0], seen[1], people.folk.size(), people.wanted()])
			print("    %.0f %.0f %s: %d seen within 60 m, %d within 120 m, %d about of %d wanted; first after %d ms, full after %d ms, %d cars" % [people.eye.x + world.origin_x, people.eye.z + world.origin_z, what, seen[0], seen[1], people.folk.size(), people.wanted(), first, full, (world.traffic as Traffic).cars.size()])
			if (by[what] as Array).size() <= 2:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_district%d.png" % [Args.text("out", "street"), n])
				print("    picture %d is that one" % n)
				n += 1
	for what: String in by:
		var sum := [0.0, 0.0]
		var none := 0
		for e: Array in by[what]:
			sum[0] += e[0]
			sum[1] += e[1]
			none += 1 if e[1] == 0 else 0
		print("  %s: %d places, on average %.1f people seen within 60 m and %.1f within 120 m, nobody at %d" % [what, by[what].size(), sum[0] / by[what].size(), sum[1] / by[what].size(), none])


func _look(what: String, session: DriveSession, people: People, cam: Camera3D) -> void:
	if what == "districts":
		await _districts(session, people, cam)
		return
	var world: World = session.world
	var near := Vector2(world.focus_x, world.focus_z)
	var at := Vector3.INF
	var from := Vector3.ZERO
	cam.fov = 50.0
	if what == "feet":
		await _sit(session, people, cam)
		await _feet(world, people, cam)
		return
	if what == "cost":
		await _sit(session, people, cam)
		await _cost(session, people, cam)
		return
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
		var bones := []
		for b in [0, 5, 27, 31]:
			bones.append("%.2v" % people.crowd.sim.get_joint(best.id, b))
		var broken := people.folk.keys().filter(func(id: int) -> bool: return not people.crowd.sim.get_joint(id, 0).is_finite()).size()
		print("    id %d, feet at %.1f %.2f %.1f, ground %.2f, yaw %.2f, carries %d, joints %s, broken in all %d, camera %.1v" % [best.id, now[0], now[1], now[2], people.ground(now[0], now[1], now[2]), now[3], best.carries, bones, broken, get_viewport().get_camera_3d().global_position])
		shot += 1
		if what == "seat":
			await get_tree().create_timer(3.0).timeout
	print("%s: %d pictures" % [what, shot])
	if what == "seat":
		cam.make_current()


## Puts the camera where the driver's eyes are, where the mirrors are drawn too, and waits until everything round it is there.
func _sit(session: DriveSession, people: People, cam: Camera3D) -> void:
	cam.global_transform = Transform3D(Basis(Vector3.UP, session.vehicle.global_rotation.y), session.visual.to_global(session.visual.spec["seat"]))
	cam.make_current()
	var until := Time.get_ticks_msec() + 30000
	await get_tree().create_timer(6.0).timeout
	while Time.get_ticks_msec() < until and people.folk.size() < people.wanted() * 0.9:
		await get_tree().process_frame
	print("sitting: %d people of %d wanted, %.0f m from the origin" % [people.folk.size(), people.wanted(), Vector2(cam.global_position.x, cam.global_position.z).length()])


## Compares the feet of everybody near with the solid ground and with the ground that is drawn, for a while.
func _feet(world: World, people: People, cam: Camera3D) -> void:
	var shots := 0
	var solid := {} # mesh -> TriangleMesh
	var out := {}
	var over := PackedFloat32Array()
	for turn in 12:
		for i in 60:
			await get_tree().process_frame
		var meshes: Array[MeshInstance3D] = []
		for n: Node in world.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.get_meta("part", "") not in ["glass", "cut"] and mi.is_visible_in_tree() and mi.mesh != null and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				meshes.append(mi)
		var eye := get_viewport().get_camera_3d().global_position
		for p: Person in people.folk.values():
			var at := p.place()
			var here := world.to_local_pos(at[0], at[1], at[2])
			if here.distance_to(eye) > 90.0 or p.vehicle != null or p.busy.contains("bench") or p.busy == "sit":
				continue
			var hit := people.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(here + Vector3.UP, here + Vector3.DOWN * 1.5, 1))
			var drawn := -INF
			var by := ""
			for mi in meshes:
				var inv := mi.global_transform.affine_inverse()
				var a := inv * (here + Vector3.UP * 0.6)
				var b := inv * (here + Vector3.DOWN * 0.8)
				if not mi.mesh.get_aabb().grow(0.1).intersects_segment(a, b):
					continue
				if not solid.has(mi.mesh):
					solid[mi.mesh] = mi.mesh.generate_triangle_mesh()
				var t: TriangleMesh = solid[mi.mesh]
				var h: Dictionary = t.intersect_segment(a, b) if t != null else {}
				if not h.is_empty() and (mi.global_transform * (h["position"] as Vector3)).y > drawn:
					drawn = (mi.global_transform * (h["position"] as Vector3)).y
					by = String(world.get_path_to(mi))
			if hit.is_empty() or drawn == -INF:
				continue
			var ray := (hit["position"] as Vector3).y
			over.append(here.y - drawn)
			var key := "%.0f %.0f" % [at[0], at[2]]
			if absf(here.y - drawn) > 0.06 and shots < 12 and p.busy != "enter" and not out.has(key) and here.distance_to(eye) < 75.0:
				var keep := cam.global_transform
				var side := Basis(Vector3.UP, at[3]) * Vector3(1.3, 0.0, -1.7)
				cam.look_at_from_position(here + side + Vector3.UP * 0.9, here + Vector3.UP * 0.2)
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%d.png" % [Args.text("out", "feet"), shots])
				cam.global_transform = keep
				print("    picture %d: %s, %.3f under what is drawn" % [shots, key, drawn - here.y])
				shots += 1
			if maxf(absf(here.y - drawn), absf(here.y - ray)) > 0.04 and not out.has(key):
				out[key] = "    %s: feet over drawn %.3f, over solid %.3f, drawn by %s, solid %s, busy '%s', %.1f m away" % [key, here.y - drawn, here.y - ray, by, world.get_path_to(hit["collider"]), p.busy, here.distance_to(eye)]
	over.sort()
	print("feet: %d looks, over the drawn ground from %.3f to %.3f m (middle 98 %%), %d places more than 4 cm out" % [over.size(), over[over.size() / 100], over[over.size() * 99 / 100], out.size()])
	for key: String in out:
		print(out[key])


## What the renderer draws in each direction and in the mirrors, with people and without.
func _cost(session: DriveSession, people: People, cam: Camera3D) -> void:
	var views := {"main": get_viewport().get_viewport_rid()}
	for v: Node in session.find_children("*", "SubViewport", true, false):
		if (v as SubViewport).get_camera_3d() != null:
			views[String(v.name)] = (v as SubViewport).get_viewport_rid()
	print("cost: views %s, preset %s" % [views.keys(), Settings.v("graphics/preset")])
	if Args.has("own-shadows"): # as it would be without the simple ones
		people.crowd.sim.set_shadows(false, 0.0)
	var at := cam.global_position
	var ahead := session.vehicle.global_rotation.y
	cam.fov = 60.0
	for mode in ["normal", "off"]:
		Settings.put("people/density", mode)
		await get_tree().create_timer(1.0 if mode == "normal" else 8.0).timeout
		for turn in 4:
			cam.global_transform = Transform3D(Basis(Vector3.UP, ahead + turn * PI * 0.5), at)
			cam.make_current()
			var sum := {}
			await get_tree().create_timer(2.0).timeout
			for i in 40:
				await RenderingServer.frame_post_draw
				if i < 10:
					continue
				for v: String in views:
					for t in 2:
						for k in [RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME]:
							sum[[v, t, k]] = float(sum.get([v, t, k], 0.0)) + RenderingServer.viewport_get_render_info(views[v], t, k) / 30.0
			var line := "cost: people %s (%d), turned %d deg:" % [mode, people.folk.size(), turn * 90]
			for v: String in views:
				line += "  %s %.0f draws %.0f k tri, shadows %.0f draws %.0f k tri" % [v, sum[[v, 0, 2]], sum[[v, 0, 1]] / 1000.0, sum[[v, 1, 2]], sum[[v, 1, 1]] / 1000.0]
			print(line)
