extends Node
## Switches autodrive on from the odd places a player may be in: at an angle, on the wrong side, across the road, on
## the verge, just before a junction and in one, in a car park, and at speed with the direction last known wrong. It
## must know its direction at once, get to its lane calmly and hit nothing.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/switch_on_test.tscn -- [--vehicle=coupe] [--only=3+7] [--all] [--trace]

var failures := 0
var session: DriveSession
var world: World
var hits: Dictionary = {}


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
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": 6})
	world = session.world
	world.sync_loading = true
	var v := session.vehicle
	v.contact_monitor = true
	v.max_contacts_reported = 8
	v.body_entered.connect(func(what: Node) -> void:
		if not what.is_in_group("ground") and not (what is StaticBody3D and (what as StaticBody3D).collision_layer == 1):
			hits["%s of %s" % [what.name, what.get_parent().name]] = true)
	var home := v.global_transform
	var start := Vector2(home.origin.x + world.origin_x, home.origin.z + world.origin_z)
	# From the lane at the start: metres to the right of it, degrees to the left, km/h, metres before the junction ahead.
	var lane := {"in its lane": [0.0, 0.0, 0.0], "at an angle to the left": [0.0, 40.0, 0.0], "at an angle to the right": [0.0, -40.0, 0.0],
		"on the wrong side": [-4.2, 0.0, 0.0], "across the road": [-2.0, 90.0, 0.0], "on the verge": [4.0, 0.0, 0.0],
		"on the far verge": [-8.0, 20.0, 0.0], "at speed": [-1.0, 3.0, 60.0], "just before a junction": [0.0, 0.0, 0.0, 14.0],
		"at speed before a junction": [0.0, 0.0, 35.0, 45.0], "in a junction": [0.0, 0.0, 0.0, 0.5]}
	var number := 0
	for what: String in lane:
		number += 1
		if not Args.has("only") or Args.text("only").split("+").has(str(number)):
			await _try(number, what, lane[what], start, -home.basis.z)
	number += 1
	if not Args.has("only") or Args.text("only").split("+").has(str(number)):
		await _yards(number)
	number += 1
	if not Args.has("only") or Args.text("only").split("+").has(str(number)):
		await _blocked(number, start, -home.basis.z)
	number += 1
	if not Args.has("only") or Args.text("only").split("+").has(str(number)):
		await _behind(number, start, -home.basis.z)
	number += 1
	if not Args.has("only") or Args.text("only").split("+").has(str(number)):
		await _blocked(number, start, -home.basis.z, 3.0)
	print("SWITCH ON TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## A wall right across the road: it tries a few times, then says so, hands over and stands still until somebody drives.
## between: metres from its tail to a second wall, put there when it has come to the first; it must not back into it.
func _blocked(number: int, start: Vector2, facing: Vector3, between: float = 0.0) -> void:
	var v := session.vehicle
	session.driver.set_autodrive(false)
	v.place(world.teleport(start.x, start.y, facing))
	for i in 20:
		await get_tree().physics_frame
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(60.0, 6.0, 1.0)
	wall.add_child(shape)
	var ahead := RoadCursor.new()
	ahead.roads = world.roads
	ahead.seat(v.global_position, -v.global_transform.basis.z)
	ahead.advance(35.0)
	world.add_child(wall)
	wall.global_transform = Transform3D(Basis.looking_at(ahead.tangent(), Vector3.UP), ahead.point())
	var said: Array[String] = []
	var hear := func(text: String) -> void: said.append(text)
	session.driver.message.connect(hear)
	session.driver.set_autodrive(true)
	var backed := 0
	var second: StaticBody3D = null
	hits.clear()
	var was_back := false
	var t := 0.0
	while t < 120.0 and session.driver.autodrive_on:
		await get_tree().physics_frame
		t += 1.0 / 120.0
		if between > 0.0 and second == null and t > 5.0 and absf(v.speed) < 0.2:
			second = wall.duplicate()
			second.name = "Behind"
			world.add_child(second)
			second.global_transform = Transform3D(v.global_transform.basis, v.global_transform * Vector3(0.0, 0.0, float(v.spec["length"]) * 0.5 + between + 0.5))
		# Backing out is over when it goes forward again, not when it slows down.
		if (v.speed < -0.5 and session.driver.autodrive._tries > 0) if not was_back else (v.speed > 0.3): # not when it bounces off
			was_back = not was_back
			backed += 1 if was_back else 0
			if Args.has("trace"):
				print("    %.1f s: %.1f km/h, tries %d, backing %.1f, turn %s, stuck for %.1f s, steer %.2f" % [t, v.speed_kmh(), session.driver.autodrive._tries, session.driver.autodrive._backing, session.driver.autodrive.turn != null, session.driver.autodrive._stuck_for, v.in_steer])
	check(not session.driver.autodrive_on and backed >= 1 and backed <= 3, "%d a wall across the road%s: it gives up after %.0f s and backing out %d times" % [number, "" if between == 0.0 else " and one behind", t, backed])
	if between > 0.0:
		check(second != null and not hits.keys().any(func(what: String) -> bool: return what.begins_with("Behind")), "and does not back into the one behind (touched %s)" % ", ".join(hits.keys()))
	check(said.any(func(text: String) -> bool: return text.contains("blocked")), "and says why: %s" % ", ".join(said))
	var stood := v.global_position
	var shifts := world.shifts
	for i in 5 * 120:
		await get_tree().physics_frame
	check(world.shifts != shifts or v.global_position.distance_to(stood) < 1.0, "and stands still until somebody drives (%.1f m)" % v.global_position.distance_to(stood))
	session.driver.message.disconnect(hear)
	wall.queue_free()
	if second != null:
		second.queue_free()


## A route to the same place, set off once facing each way along the road: when it begins by turning round the driver is
## told so at once, and otherwise nothing is said about it.
func _behind(number: int, start: Vector2, facing: Vector3) -> void:
	var v := session.vehicle
	var nav := session.nav
	session.driver.set_autodrive(false)
	var said: Array[String] = []
	var hear := func(text: String) -> void: said.append(text)
	session.driver.message.connect(hear)
	var target := {}
	var told := 0
	var quiet := 0
	for way: float in [1.0, -1.0]:
		nav.clear_route()
		v.place(world.teleport(start.x, start.y, facing * way))
		for i in 120:
			await get_tree().physics_frame
		if target.is_empty():
			var places: Array = []
			var take := func(list: Array) -> void: places.assign(list)
			nav.places_found.connect(take)
			nav.find_places(7)
			for i in 600:
				await get_tree().process_frame
				if not places.is_empty():
					break
			nav.places_found.disconnect(take)
			for p: Dictionary in places:
				if float(p["dist"]) > 2000.0 and target.is_empty():
					target = p
			if target.is_empty():
				break
		said.clear()
		nav.go_to(target["cell"], target["name"], target["type"])
		for i in 600:
			await get_tree().process_frame
			if not nav.planning:
				break
		for i in 60:
			await get_tree().physics_frame
		if not nav.has_route:
			continue
		# Does the first piece of the route lead against the way the car faces?
		var back: bool = bool(nav.route[0]["forward"]) != nav.cursor.forward and nav.route[0]["key"] == nav.cursor.key
		var ends: bool = nav.route.size() > 1 and nav.route[0]["key"] == nav.route[1]["key"]
		var spoke := said.any(func(text: String) -> bool: return text.contains("behind you") or text.contains("turns round"))
		print("        to %s, %.1f km: begins backwards %s, turns at the end of the road %s, says: %s" % [target["name"], nav.route_length() / 1000.0, back, ends, ", ".join(said)])
		if back or ends:
			told += 1 if spoke else -9
		else:
			quiet += 1 if not spoke else -9
	nav.clear_route()
	session.driver.message.disconnect(hear)
	check(told == 1 and quiet == 1, "%d a route that begins by turning round says so, and the other way along the road it does not (%d and %d)" % [number, told, quiet])


func _try(number: int, what: String, how: Array, start: Vector2, facing: Vector3) -> void:
	var v := session.vehicle
	session.driver.set_autodrive(false)
	v.place(world.teleport(start.x, start.y, facing))
	for i in 20:
		await get_tree().physics_frame
	var c := RoadCursor.new()
	c.roads = world.roads
	c.seat(v.global_position, -v.global_transform.basis.z)
	if how.size() > 3:
		c.advance(maxf(c.to_junction() - float(how[3]), 0.0))
		v.place(world.teleport(c.lane_point(0.0).x + world.origin_x, c.lane_point(0.0).z + world.origin_z, c.tangent()))
		for i in 20:
			await get_tree().physics_frame
	var at := c.lane_point(c.lane_offset() + float(how[0]))
	var way := c.tangent().rotated(Vector3.UP, deg_to_rad(float(how[1])))
	at.y = world.ground_at(at) + 0.5
	v.place(Transform3D(Basis.looking_at(way, Vector3.UP), at))
	if float(how[2]) > 0.0:
		v.linear_velocity = way * float(how[2]) / 3.6
	else:
		for i in 60:
			await get_tree().physics_frame
	await _judge(number, what, absf(float(how[1])) < 80.0)


## In yards and car parks of every kind, facing any way: it drives out by the way in and touches nothing, or says that
## it cannot and stays off.
func _yards(number: int) -> void:
	var v := session.vehicle
	var from := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
	var out := 0
	var stayed := 0
	for kind: String in ["parking", "depot", "fuel", "bus_depot", "services", "hospital"]:
		var found := world.places.facilities_near(from.x, from.y, 9000.0, [kind])
		for k in mini(found.size(), 2 if Args.has("all") else 1):
			var f: Dictionary = found[k]
			var face := Vector2(sin(float(f["yaw"])), cos(float(f["yaw"])))
			var right := Vector2(-face.y, face.x)
			var name: String = "parking" if kind == "parking" else kind
			var u := float(f["w"]) * 0.5 - float(TownPlan.END_GATES[name]) if name in TownPlan.END_GATES else 0.0
			for turned: float in ([0.0, 70.0, 180.0] if Args.has("all") else [70.0]):
				session.driver.set_autodrive(false)
				var at := Vector2(float(f["x"]), float(f["z"])) + face * (float(f["d"]) * 0.5 - (12.0 if turned == 0.0 else 17.0)) + right * (u if turned != 180.0 else u * 0.4)
				var way := face.rotated(deg_to_rad(turned))
				var what := ""
				# The nearest free place: where it stands at first, or a few metres off.
				var why := ""
				for off: Vector2 in [Vector2.ZERO, Vector2(0.0, -4.0), Vector2(0.0, 4.0), Vector2(-5.0, 0.0), Vector2(-5.0, -5.0), Vector2(-5.0, 5.0), Vector2(-10.0, 0.0), Vector2(0.0, -9.0), Vector2(0.0, 9.0), Vector2(-10.0, -9.0), Vector2(-10.0, 9.0)]:
					var by := at + face * off.x + right * off.y
					var spot := world.teleport(by.x, by.y, Vector3(way.x, 0.0, way.y), 0.0)
					spot.origin.y = maxf(spot.origin.y, float(f["y"]) + 0.8) # its paving may lie above the ground
					v.place(spot)
					for i in 90:
						await get_tree().physics_frame
					what = "in a yard (%s, %.0f degrees to its way out) at (%.0f, %.0f)" % [kind, turned, by.x, by.y]
					var known := YardWay.new(world, TurnWay.body_of(v.spec))
					known.needed(v)
					known._ready_to_look(v)
					why = ""
					if absf(v.global_position.x + world.origin_x - by.x) + absf(v.global_position.z + world.origin_z - by.y) > 1.5:
						why = "pushed aside by what stands there"
					elif known._touches(known._own, Vector2(v.global_position.x, v.global_position.z), way, v.global_position.y + 0.55):
						why = "something stands there"
					else:
						break
				if why != "":
					print("  skip  %d %s: %s" % [number, what, why])
					if Args.has("trace"):
						print("        the yard is %.0f by %.0f m, its way in %.1f to the side" % [f["w"], f["d"], u])
					continue
				var begun := Time.get_ticks_usec()
				hits.clear()
				session.driver.set_autodrive(true)
				var took := (Time.get_ticks_usec() - begun) / 1000.0
				if not session.driver.autodrive_on:
					stayed += 1
					print("  stay  %d %s: says that it cannot (%.0f ms): %s" % [number, what, took, session.driver.autodrive.begin(v)])
					if Args.has("trace"):
						var again := YardWay.new(world, TurnWay.body_of(v.spec))
						again.needed(v)
						again.find(v)
						print("        ", again.tried)
					continue
				out += 1
				print("        a way of %.0f m, worked out in %.0f ms" % [session.driver.autodrive._yard.path.size() * YardWay.STEP if session.driver.autodrive._yard != null else 0.0, took])
				await _judge(number, what, false, 45.0)
	check(out > 0, "%d in yards: gets out of %d by itself, and says so in %d" % [number, out, stayed])


## Switches it on and watches it for a while. known: which way along the road is right is plain from the start.
## within: seconds by which it has to be in its lane.
func _judge(number: int, what: String, known: bool, within: float = 20.0) -> void:
	var v := session.vehicle
	var auto: Autodrive = null
	hits.clear()
	session.driver.set_autodrive(true)
	auto = session.driver.autodrive
	var begin := v.global_transform
	var there := -1.0 # seconds until it was in its lane
	var astray := 0.0 # seconds with the wrong direction in mind
	var far := 0.0 # metres past the edge, once it has been on the road
	var been := false
	var tilt := 0.0
	var gone := 0.0
	for i in int(within + 5.0) * 120:
		await get_tree().physics_frame
		if not session.driver.autodrive_on:
			break
		if auto._yard != null:
			gone += absf(v.speed) / 120.0
			tilt = maxf(tilt, 1.0 - v.global_transform.basis.y.y)
			continue
		if within > 40.0 and there >= 0.0 and i / 120.0 > there + 4.0:
			break
		if not auto.cursor.valid():
			continue
		gone += absf(v.speed) / 120.0
		var fwd := -v.global_transform.basis.z
		if known and i < 600 and auto.turn == null and auto.cursor.tangent().dot(-begin.basis.z) < 0.0 and gone < 15.0:
			astray += 1.0 / 120.0
		tilt = maxf(tilt, 1.0 - v.global_transform.basis.y.y)
		var s := world.gen.surface_at(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		var past := absf(float(s[2])) - float(s[3])
		been = been or past < -1.0
		if been and auto.turn == null and auto.cursor.to_junction() > 25.0 and auto.cursor.length() - auto.cursor.to_junction() > 25.0:
			far = maxf(far, past)
		if there < 0.0 and auto.turn == null and absf(auto._lateral - auto.cursor.lane_offset(auto._lane_no)) < 0.7 and auto.cursor.tangent().dot(fwd) > 0.98 and v.speed > 1.0:
			there = i / 120.0
		if Args.has("trace") and i % 30 == 0:
			print("      %.2f s at (%.1f, %.1f) %.0f km/h, heading %.0f, road %.0f on %s, %.1f from its middle, wants %.1f, %.0f m to go, steer %.2f%s" % [i / 120.0, v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, v.speed_kmh(), rad_to_deg(v.global_rotation.y), rad_to_deg(atan2(-auto.cursor.tangent().x, -auto.cursor.tangent().z)), auto.cursor.key, auto._lateral, auto.lane_wanted(), auto.cursor.to_junction(), v.in_steer, "" if auto.turn == null else ", in a turn at %.1f of %.0f" % [auto._turn_s, auto.turn.length]])
	var ok := there >= 0.0 and there < within and astray < 0.1 and far < 0.6 and hits.is_empty() and tilt < 0.15 and gone > (60.0 if within < 40.0 else 15.0)
	check(ok, "%d %s: in its lane after %.1f s, %.0f m driven%s%s%s" % [number, what, there, gone, "" if astray < 0.1 else ", %.1f s with the wrong direction in mind" % astray, "" if far < 0.6 else ", %.1f m past the edge again" % far, "" if hits.is_empty() else ", hit %s" % ", ".join(hits.keys())])
