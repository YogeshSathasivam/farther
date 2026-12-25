extends Node
## Autodrive takes turns of every kind, and every exit of a roundabout, in a city, a town and a village, and must
## miss none, touch no kerb and hit nothing. One run for each size of vehicle, and one in which the traffic takes them.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/turns_test.tscn -- [--body=car|van|bus|rig|traffic]
##     [--each=3 of a kind in a place] [--place=city|town|village] [--only=12 the number of one turn] [--trace]

const BODIES := {"car": "coupe", "van": "truck", "bus": "bus", "rig": "lorry"}
const PLACES := {"city": 3, "town": 2, "village": 1} # as in WorldGen.get_place()
const KINDS: Array[String] = ["left", "right", "on", "back"]
const KERB := 0.12 # metres a wheel may pass the edge before it counts

var failures := 0
var session: DriveSession
var world: World
var ruler: TarmacRuler
var hits: Dictionary = {}
var number := 0
var tally := {"turns": 0, "missed": 0, "kerbs": 0, "knocks": 0}
var slowest := {}


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var body := Args.text("body", "car")
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": BODIES.get(body, "coupe"), "seed": 20261224, "start": 7, "trailer": "box" if body == "rig" else ""})
	world = session.world
	world.sync_loading = true
	ruler = TarmacRuler.new(world)
	session.driver.autodrive_on = true
	session.vehicle.contact_monitor = true
	session.vehicle.max_contacts_reported = 8
	session.vehicle.body_shape_entered.connect(func(_r: RID, what: Node, shape: int, _mine: int) -> void: _on_hit(what, shape, session.vehicle))
	if session.vehicle.trailer != null:
		session.vehicle.trailer.contact_monitor = true
		session.vehicle.trailer.max_contacts_reported = 8
		session.vehicle.trailer.body_shape_entered.connect(func(_r: RID, what: Node, shape: int, _mine: int) -> void: _on_hit(what, shape, session.vehicle.trailer))
	var each := int(Args.number("each", 3.0))
	for place: String in PLACES:
		if body == "traffic":
			for long: bool in [false, true]:
				for c: Dictionary in _cases(PLACES[place], 1, long):
					number += 1
					if (Args.has("place") and Args.text("place") != place) or (Args.has("only") and not Args.text("only").split("+").has(str(number))):
						continue
					await _traffic(c, place, (["bus", "lorry"] if long else ["hatchback", "truck"])[number % 2])
			continue
		var cases := _cases(PLACES[place], each, body in ["bus", "rig"])
		for c: Dictionary in cases:
			number += 1
			if (Args.has("place") and Args.text("place") != place) or (Args.has("only") and not Args.text("only").split("+").has(str(number))):
				continue
			await _drive(c, place)
	check(int(tally["turns"]) >= (1 if Args.has("only") else 12), "%d turns taken by the %s" % [tally["turns"], body])
	check(int(tally["missed"]) == 0, "%d missed" % tally["missed"])
	check(int(tally["kerbs"]) == 0, "%d with a wheel over the kerb" % tally["kerbs"])
	check(int(tally["knocks"]) == 0, "%d with a knock" % tally["knocks"])
	print("TURNS TEST %s" % ("PASSED" if failures == 0 else "FAILED"))
	get_tree().quit(1 if failures > 0 else 0)


func _on_hit(what: Node, shape: int, who: WheeledBody) -> void:
	if what == session.vehicle or what == session.vehicle.trailer or what.is_in_group("ground"):
		return
	var up := what.get_parent()
	var name_of := "%s of %s in %s %s" % [what.name, up.name, up.get_parent().name if up.get_parent() != null else &"", " ".join(what.get_meta_list())]
	if hits.has(name_of):
		return
	hits[name_of] = true
	if Args.has("trace") and what is CollisionObject3D:
		var body := (what as CollisionObject3D).get_rid()
		var at := PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D * PhysicsServer3D.body_get_shape_transform(body, shape)
		var kind := PhysicsServer3D.body_get_shape(body, shape)
		var there := who.global_transform.affine_inverse() * at.origin
		print("         the %s touches %s: its part %d, kind %d %s, at (%.1f, %.1f), %.1f m to the right, %.1f up and %.1f back from the middle of it" % ["trailer" if who is Trailer else "vehicle", name_of, shape, PhysicsServer3D.shape_get_type(kind), PhysicsServer3D.shape_get_data(kind) if PhysicsServer3D.shape_get_type(kind) != PhysicsServer3D.SHAPE_CONCAVE_POLYGON else "", at.origin.x + world.origin_x, at.origin.z + world.origin_z, there.x, there.y, there.z])


## Turns to take in the nearest place of a type: some of every kind, spread over the place, and one roundabout by
## every exit, back the way it came included.
func _cases(type: int, each: int, long: bool) -> Array[Dictionary]:
	var gen := world.gen
	var found := {}
	var rings: Array[Dictionary] = []
	for ring in 9:
		for ci in range(-ring, ring + 1):
			for cj in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring or (not found.is_empty() and not rings.is_empty()):
					continue
				if int(gen.get_place(ci, cj).get("type", 0)) != type:
					continue
				for node: Dictionary in gen.get_cell(ci, cj)["nodes"]:
					var ways := _ways(node, long)
					if int(node["control"]) == 3:
						if rings.is_empty() and ways.size() >= 4:
							var first: Vector3i = ways[0]["from"]
							for w in ways:
								if w["from"] == first:
									w["kind"] = "round"
									rings.append(w)
						continue
					for w in ways:
						if not found.has(w["kind"]):
							found[w["kind"]] = []
						found[w["kind"]].append(w)
	var out: Array[Dictionary] = []
	for kind: String in KINDS:
		var list: Array = found.get(kind, [])
		for i in mini(each if kind != "back" else 1, list.size()):
			out.append(list[int((i + 0.5) * list.size() / each) % list.size()])
	out.append_array(rings)
	return out


func _ways(node: Dictionary, long: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var gen := world.gen
	for a: Array in node["arms"]:
		for b: Array in node["arms"]:
			var ka: Vector3i = a[0]
			var kb: Vector3i = b[0]
			var ring := int(node["control"]) == 3
			if ka == kb and not ring and not bool(node["dead_end"]):
				continue
			var da := gen.get_road(ka.x, ka.y, ka.z)
			var db := gen.get_road(kb.x, kb.y, kb.z)
			if da.is_empty() or db.is_empty() or (bool(da["one_way"]) and a[1]) or (bool(db["one_way"]) and not b[1]):
				continue
			if float(da["length"]) < 70.0:
				continue
			if long and (ka == kb or int(da["cls"]) == 2 or int(db["cls"]) == 2 or float(da["half_width"]) < 2.9 or float(db["half_width"]) < 2.9 or int(da["rank"]) == 4 or int(db["rank"]) == 4):
				continue
			var turn := (-_away(da, a[1])).angle_to(_away(db, b[1]))
			var kind := "back" if ka == kb else ("on" if absf(turn) < 0.45 else ("right" if turn > 0.0 else "left"))
			if long and absf(turn) > 1.9 and not ring:
				continue # no lorry is sent round a corner this sharp
			out.append({"node": node["id"], "from": ka, "from_forward": not a[1], "to": kb, "to_forward": bool(b[1]), "kind": kind, "angle": rad_to_deg(turn), "x": node["x"], "z": node["z"]})
	return out


func _away(d: Dictionary, starts: bool) -> Vector2:
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	var k := mini(3, n - 1)
	var a := 0 if starts else n - 1
	var b := k if starts else n - 1 - k
	return Vector2(pts[b * 2] - pts[a * 2], pts[b * 2 + 1] - pts[a * 2 + 1]).normalized()


func _drive(c: Dictionary, place: String) -> void:
	var v := session.vehicle
	var auto: Autodrive = session.driver.autodrive
	var from := world.gen.get_road(c["from"].x, c["from"].y, c["from"].z)
	# Start some way before it, in the lane, at a stand.
	var pts: PackedFloat64Array = from["points"]
	var n := pts.size() / 2
	var gone := 0.0
	var i := n - 1 if c["from_forward"] else 0
	var step := -1 if c["from_forward"] else 1
	var want := minf(110.0 if session.vehicle.trailer == null else 130.0, float(from["length"]) - 30.0)
	while gone < want and i + step > 0 and i + step < n - 1:
		gone += Vector2(pts[(i + step) * 2] - pts[i * 2], pts[(i + step) * 2 + 1] - pts[i * 2 + 1]).length()
		i += step
	var facing := Vector3(pts[(i - step) * 2] - pts[i * 2], 0.0, pts[(i - step) * 2 + 1] - pts[i * 2 + 1])
	v.place(world.teleport(pts[i * 2], pts[i * 2 + 1], facing))
	for k in 30:
		await get_tree().physics_frame
	v.place(world.recover(v.global_transform))
	auto.cursor.plan = {c["node"]: [c["to"], c["to_forward"]]}
	auto.cursor.seat(v.global_position, -v.global_transform.basis.z)
	auto.turn = null
	auto.fresh()
	hits.clear()
	var kerb := 0.0
	var where := ""
	var done := false
	var wrong := false
	var t := 0.0
	var clear := INF
	var top := 0.0
	for k in 60 * 120:
		await get_tree().physics_frame
		t = k / 120.0
		if auto.turn != null and auto.turn.node == c["node"]:
			clear = auto.turn.clear
			top = maxf(top, v.speed_kmh())
		if k % 6 == 0 and k > 60:
			for body: Array in [[v, ""], [v.trailer, "trailer "]]:
				if body[0] == null:
					continue
				var xf: Transform3D = body[0].global_transform
				var rays: PackedFloat32Array = body[0].ray_setup
				for w in rays.size() / 6:
					var q := xf * Vector3(rays[w * 6], 0.0, rays[w * 6 + 2])
					var out: float = ruler.past(q.x + world.origin_x, q.z + world.origin_z)[0]
					if out > kerb:
						kerb = out
						where = "%swheel %d at (%.1f, %.1f), %.0f km/h" % [body[1], w, q.x + world.origin_x, q.z + world.origin_z, v.speed_kmh()]
		if Args.has("trace") and k % 30 == 0:
			var ac := auto.cursor
			print("      %.2f s (%.1f, %.1f) %.1f km/h of %.1f, steer %.2f, %s, off %.2f, lane %.1f, %.0f m to go on %s" % [t, v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, v.speed_kmh(), auto.target_speed * 3.6, session.driver.steer, "turn %.1f of %.1f" % [auto._turn_s, auto.turn.length] if auto.turn != null else "road", auto.turn.beside((v.global_transform * Vector3(0, 0, auto._body["rear"])).x + world.origin_x, (v.global_transform * Vector3(0, 0, auto._body["rear"])).z + world.origin_z, auto._turn_s) if auto.turn != null else auto._lateral, auto._lane_at, ac.to_junction(), ac.key])
			if auto.turn != null and auto.turn.awkward:
				print("         turning back: facing %.0f, %s" % [rad_to_deg(v.global_rotation.y), auto.told])
		if auto.cursor.key == c["to"] and auto.cursor.forward == c["to_forward"] and (auto.turn == null or auto.turn.node != c["node"]):
			if auto.cursor.length() - auto.cursor.to_junction() > minf(45.0 if v.trailer == null else 60.0, auto.cursor.length() * 0.45):
				done = true
				break
		elif auto.cursor.key != c["from"] and auto.cursor.key != c["to"]:
			wrong = true
			break
	tally["turns"] += 1
	tally["missed"] += 0 if done else 1
	tally["kerbs"] += 1 if kerb > KERB else 0
	tally["knocks"] += 0 if hits.is_empty() else 1
	print("  %s %3d %-7s %-5s %4.0f degrees at (%.0f, %.0f), planned with %.2f m to spare: %.0f s, up to %.0f km/h in it%s%s%s" % [
		"ok  " if done and kerb <= KERB and hits.is_empty() else "BAD ", number, place, c["kind"], c["angle"], c["x"], c["z"], clear, t, top,
		"" if done else (", MISSED it" if wrong else ", NEVER got through it"), "" if kerb <= KERB else ", %.2f m over the kerb with %s" % [kerb, where], "" if hits.is_empty() else ", HIT %s" % ", ".join(hits.keys().map(func(k: Variant) -> String: return str(k)))])


## One vehicle of the traffic takes a turn.
func _traffic(c: Dictionary, place: String, id: String) -> void:
	var traffic: Node = world.traffic
	session.vehicle.freeze = true
	session.vehicle.global_transform = world.teleport(float(c["x"]) + 90.0, float(c["z"]) + 90.0, Vector3.FORWARD, 0.0)
	for k in 20:
		await get_tree().physics_frame
	var car := TrafficCar.new()
	car.setup(traffic, id, Color.WHITE, true)
	var at := RoadCursor.new()
	at.roads = world.roads
	at.key = c["from"]
	at.forward = c["from_forward"]
	at.set_along(maxf(at.length() - 65.0, 25.0) if at.forward else minf(65.0, at.length() - 25.0))
	at.plan = {c["node"]: [c["to"], c["to_forward"]]}
	car.cursor = at
	car.temporary = false
	car.lane = car._lane()
	car.lane_home = car.lane
	car.lane_target = car.lane
	traffic.add_child(car)
	traffic.cars.append(car)
	traffic._look_ahead(car)
	car.speed = 6.0
	car.snap()
	var kerb := 0.0
	var where := ""
	var done := false
	var known := false
	var swing := 0.0
	var t := 0.0
	var was := car.heading
	for k in 90 * 120: # people who cross at the ways out may hold it up more than once
		await get_tree().physics_frame
		t = k / 120.0
		if not is_instance_valid(car) or not traffic.cars.has(car):
			break
		swing = maxf(swing, absf(was.angle_to(car.heading)) * 120.0)
		was = car.heading
		known = known or car.turn != null
		if Args.has("trace") and k % 30 == 0:
			print("      %.2f s (%.1f, %.1f) %.1f km/h, %s, lane %.1f, %.0f m to go on %s, waiting %s" % [t, car.global_position.x + world.origin_x, car.global_position.z + world.origin_z, car.speed * 3.6, "turn %.1f of %.1f" % [car.turn_s, car.turn.length] if car.turn != null else "road", car.lane, car.cursor.to_junction(), car.cursor.key, car.waiting])
			print("        allowed %.1f m/s, behind %s by %.1f m, to stop in %.1f m" % [car.allowed, car.lead, car.lead_gap, car.stop_gap])
		if k % 6 == 0:
			var wheels: Array[Vector3] = []
			for a: Dictionary in VehicleSpecs.axles(car.spec):
				for side: float in [-0.5, 0.5]:
					wheels.append(car.global_transform * Vector3(float(a["track"]) * side, 0.0, a["z"]))
			if car.trailer != null:
				for z: float in car.trailer.spec["axles"]:
					for side: float in [-0.5, 0.5]:
						wheels.append(car.trailer.global_transform * Vector3(float(car.trailer.spec["track"]) * side, 0.0, z))
			for w in wheels.size():
				var out: float = ruler.past(wheels[w].x + world.origin_x, wheels[w].z + world.origin_z)[0]
				if out > kerb:
					kerb = out
					where = "wheel %d at (%.1f, %.1f)" % [w, wheels[w].x + world.origin_x, wheels[w].z + world.origin_z]
		if known and car.cursor.key == c["to"] and car.cursor.forward == c["to_forward"] and not car.in_junction() and car.cursor.length() - car.cursor.to_junction() > minf(35.0, car.cursor.length() * 0.45):
			done = true
			break
	tally["turns"] += 1
	tally["missed"] += 0 if done and known else 1
	tally["kerbs"] += 1 if kerb > KERB else 0
	print("  %s %3d %-7s %-5s %4.0f degrees at (%.0f, %.0f), %s: %.0f s, turning %.0f degrees a second at most%s%s%s" % [
		"ok  " if done and known and kerb <= KERB else "BAD ", number, place, c["kind"], c["angle"], c["x"], c["z"], id, t, rad_to_deg(swing), "" if done else ", NEVER got through it", "" if known else ", knew no way", "" if kerb <= KERB else ", %.2f m over the kerb with %s" % [kerb, where]])
	if is_instance_valid(car) and traffic.cars.has(car):
		traffic.remove(car)
