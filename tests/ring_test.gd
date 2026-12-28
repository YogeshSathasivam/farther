extends Node
## Autodrive once went straight over the island of a roundabout. So here a car, a bus and a lorry with a trailer cross
## several: the smallest and the largest near the middle of the world, two at motorway junctions and some that once went
## wrong. No wheel may leave the tarmac and all must go round the right way.
##   tools/godot_run.sh 420 --headless --fixed-fps 30 res://tests/ring_test.tscn -- [--vehicle=coupe] [--trace]
##   [--at=2795,-2973] only that one, [--list] tells which there are
## With a window and --pictures it saves tests/output/ring_<x>_<vehicle>_<n>.png, seen from straight above.

## Where something once went wrong.
const KNOWN: Array[Vector2] = [Vector2(2784, -2984), Vector2(4730, 1274), Vector2(3062, -1291), Vector2(1221, 4820)]

var failures := 0
var where_to := Vector2.INF # the roundabout to cross next


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var places := KNOWN.duplicate()
	if Args.has("at"):
		var p := Args.text("at").split(",")
		places = [Vector2(p[0].to_float(), p[1].to_float())]
	else:
		var gen := WorldGen.new()
		gen.seed = 20261224
		for p in _pick(gen):
			if places.all(func(q: Vector2) -> bool: return q.distance_to(p) > 10.0):
				places.append(p)
	for p in places:
		where_to = p
		# All three where something once went wrong, and only the longest at the others.
		for id: String in ([Args.text("vehicle")] if Args.has("vehicle") else (["coupe", "bus", "lorry"] if p in KNOWN or Args.has("at") else ["lorry"])):
			await _drive(id)
	where_to = places[0]
	if not Args.has("vehicle") and not Args.has("pictures"):
		# With a real wheel that its motor turns along: nobody holds it, a hand rests on it, and one takes over half way.
		Controls.use_simulated_wheel(true)
		await _drive("coupe", 0.0)
		await _drive("coupe", 0.05)
		await _drive("coupe", 1.0)
		Controls.use_simulated_wheel(false)
	print("RING TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The smallest and the largest roundabout around the middle of the world, and two at motorway junctions.
func _pick(gen: WorldGen) -> Array[Vector2]:
	var small := {}
	var large := {}
	var slips: Array[Vector2] = []
	for ci in range(-3, 4):
		for cj in range(-3, 4):
			for node: Dictionary in gen.get_cell(ci, cj)["nodes"]:
				if int(node["control"]) != 3 or _way_over(gen, node).is_empty():
					continue
				var slip := false
				for a: Array in node["arms"]:
					slip = slip or int(gen.get_road(a[0].x, a[0].y, a[0].z)["kind"]) == 3
				if Args.has("list"):
					print("    roundabout at (%.0f, %.0f), ring %.1f m, %d arms%s" % [node["x"], node["z"], node["ring"], node["arms"].size(), ", a motorway junction" if slip else ""])
				if slip and slips.size() < 2:
					slips.append(Vector2(float(node["x"]), float(node["z"])))
				if small.is_empty() or float(node["ring"]) < float(small["ring"]):
					small = node
				if large.is_empty() or float(node["ring"]) > float(large["ring"]):
					large = node
	var out: Array[Vector2] = []
	for node: Dictionary in [small, large]:
		if not node.is_empty():
			out.append(Vector2(float(node["x"]), float(node["z"])))
	out.append_array(slips)
	return out


## The roundabout nearest to a place, and a way across it.
func _way_over_a_ring(gen: WorldGen, near: Vector2) -> Dictionary:
	var best := INF
	var node := {}
	var cell := Vector2i((near / RoadStreamer.CELL).floor())
	for ci in range(cell.x - 1, cell.x + 2):
		for cj in range(cell.y - 1, cell.y + 2):
			for n: Dictionary in gen.get_cell(ci, cj)["nodes"]:
				var far := near.distance_to(Vector2(float(n["x"]), float(n["z"])))
				if int(n["control"]) == 3 and far < best:
					best = far
					node = n
	return _way_over(gen, node) if not node.is_empty() else {}


## The straightest way across a roundabout that a lorry can take, and a place on the road some way before it.
func _way_over(gen: WorldGen, node: Dictionary) -> Dictionary:
	var best := INF
	var out := {}
	for a: Array in node["arms"]:
		for b: Array in node["arms"]:
			var from := gen.get_road(a[0].x, a[0].y, a[0].z)
			var to := gen.get_road(b[0].x, b[0].y, b[0].z)
			if a[0] == b[0] or not _fits(from) or not _fits(to) or float(from["length"]) < 160.0:
				continue
			# One comes to the junction the other way from how one leaves it.
			if not RoadCursor.may_enter(from, not bool(a[1])) or not RoadCursor.may_enter(to, bool(b[1])):
				continue
			var coming := _place_on(from, a[1], 0.0) - _place_on(from, a[1], 40.0)
			var going := _place_on(to, b[1], 40.0) - _place_on(to, b[1], 0.0)
			var angle := absf(coming.angle_to(going))
			if angle >= best:
				continue
			best = angle
			var at := _place_on(from, a[1], 130.0)
			var on := _place_on(from, a[1], 120.0) - at
			out = {"node": node["id"], "to": b[0], "to_forward": bool(b[1]), "at": at, "facing": Vector3(on.x, 0.0, on.y), "angle": rad_to_deg(coming.angle_to(going)), "ring": float(node["ring"]), "x": float(node["x"]), "z": float(node["z"])}
	return out


func _fits(road: Dictionary) -> bool:
	return not road.is_empty() and float(road["half_width"]) >= 2.9 and int(road["cls"]) != 2 and int(road["rank"]) != 4 and float(road["length"]) > 60.0


## The point of a road so many metres from the end where the junction is.
func _place_on(road: Dictionary, starts: bool, metres: float) -> Vector2:
	var pts: PackedFloat64Array = road["points"]
	var n := pts.size() / 2
	var i := 0 if starts else n - 1
	var step := 1 if starts else -1
	var gone := 0.0
	var here := Vector2(pts[i * 2], pts[i * 2 + 1])
	while gone < metres and i + step >= 0 and i + step < n:
		i += step
		var next := Vector2(pts[i * 2], pts[i * 2 + 1])
		gone += here.distance_to(next)
		here = next
	return here


## Notes what it runs into, and where.
func _on_touch(what: Node, body: WheeledBody, world: World, hits: Dictionary) -> void:
	if what is WheeledBody:
		return
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	for k in state.get_contact_count():
		if state.get_contact_collider_object(k) == what:
			var at := state.get_contact_collider_position(k)
			var from := body.global_transform.affine_inverse() * at
			hits["the %s of %s at (%.1f, %.1f), %.1f m up, pushed %.1f m/s, on the vehicle %.1f right %.1f up %.1f back" % [what.name, what.get_parent().name, at.x + world.origin_x, at.z + world.origin_z, at.y - world.ground_at(at), state.get_contact_impulse(k).length() / body.mass, from.x, from.y, from.z]] = true
			return


func _drive(id: String, grip: float = -1.0) -> void:
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": id, "seed": 20261224, "start": 7, "trailer": "box" if id == "lorry" else ""})
	var world: World = session.world
	world.sync_loading = true
	var ruler := TarmacRuler.new(world)
	session.driver.autodrive_on = true
	var v := session.vehicle
	var way := _way_over_a_ring(world.gen, where_to)
	check(not way.is_empty(), "%s: there is a roundabout to cross" % id)
	if way.is_empty():
		session.queue_free()
		return
	print("  %s over the roundabout at (%.0f, %.0f), ring %.1f m, way out %.0f degrees to the right" % [id, way["x"], way["z"], way["ring"], way["angle"]])
	v.place(world.teleport(way["at"].x, way["at"].y, way["facing"]))
	for i in 30:
		await get_tree().physics_frame
	v.place(world.recover(v.global_transform))
	var auto: Autodrive = session.driver.autodrive
	auto.cursor.plan = {way["node"]: [way["to"], way["to_forward"]]}
	auto.cursor.seat(v.global_position, -v.global_transform.basis.z)
	auto.fresh()
	var hits := {}
	for body: WheeledBody in [v, v.trailer]:
		if body != null:
			body.contact_monitor = true
			body.max_contacts_reported = 8
			body.body_entered.connect(_on_touch.bind(body, world, hits))
	var eye: Camera3D = null
	if Args.has("pictures"):
		eye = Camera3D.new()
		eye.projection = Camera3D.PROJECTION_ORTHOGONAL
		eye.size = 84.0
		eye.far = 400.0
		add_child(eye)
		if session.hud != null:
			session.hud.visible = false
	var ring := {}
	var was := Vector2.ZERO
	var round := 0.0 # degrees gone round it, to the left is positive
	var past := 0.0
	var where := ""
	var top := 0.0
	var wedged := 0.0
	var shot := 0
	var told := false
	var next_shot := 0.0
	var t := 0.0
	var rim: SimWheel = Controls.sim_wheel if grip >= 0.0 else null
	var gap := 0.0
	var quick := 0.0
	var held := -1.0 # when the firm hand took hold
	if rim != null:
		rim.hands_grip = grip if grip < 0.5 else 0.0
		rim.hands_target_deg = 0.0
	for i in 75 * 120:
		await get_tree().physics_frame
		t = i / 120.0
		var here := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		if rim != null and t > 2.0 and held < 0.0:
			gap = maxf(gap, absf(rim.angle_deg - session.driver.rim_for(session.driver.steer)))
			quick = maxf(quick, absf(rim.velocity))
			if not session.driver.autodrive_on:
				break
		if grip > 0.5 and absf(round) > 60.0:
			if held < 0.0:
				held = t
				rim.hands_grip = 1.0
				rim.hands_target_deg = 0.0
			if not session.driver.autodrive_on or t > held + 3.0:
				break
		if ring.is_empty() and i % 30 == 0:
			for n: Dictionary in world.roads.nodes.values():
				if int(n["control"]) == 3 and here.distance_to(Vector2(float(n["x"]), float(n["z"]))) < 75.0:
					ring = n
		wedged = wedged + 1.0 / 120.0 if absf(v.speed) < 0.5 else 0.0
		if i % 6 == 0 and i > 60:
			for body: Node3D in [v, v.trailer]:
				if body == null:
					continue
				var rays: PackedFloat32Array = body.get("ray_setup")
				for w in rays.size() / 6:
					var q: Vector3 = body.global_transform * Vector3(rays[w * 6], 0.0, rays[w * 6 + 2])
					var out: float = ruler.past(q.x + world.origin_x, q.z + world.origin_z)[0]
					if out > past:
						past = out
						where = " with %s %d at (%.1f, %.1f), %.0f km/h, %.1f s" % ["wheel" if body == v else "trailer wheel", w, q.x + world.origin_x, q.z + world.origin_z, v.speed_kmh(), t]
		if ring.is_empty():
			continue
		var middle := Vector2(float(ring["x"]), float(ring["z"]))
		var at := here - middle
		if at.length() < 45.0:
			if was != Vector2.ZERO:
				round -= rad_to_deg(was.angle_to(at))
			was = at
			top = maxf(top, v.speed_kmh())
			if Args.has("trace") and i % 60 == 0 and wedged < 1.0:
				if not told:
					told = true
					var id_of: Vector3i = ring["id"]
					print("      its roads: %s, on road %s" % [ring["arms"], auto.cursor.key])
				var line := "no way"
				if auto.turn != null:
					var ahead := auto.turn.point(auto._turn_s + 4.0) + Vector2(auto.turn.ox, auto.turn.oz) - middle
					line = "at %.1f of %.1f m of its way, %.2f m beside it, room %.2f, the way 4 m on is %.1f m from the middle" % [auto._turn_s, auto.turn.length, auto.turn.beside(here.x, here.y, auto._turn_s), auto.turn.clear, ahead.length()]
				print("      %.1f s: %.1f m from the middle, %.0f degrees round, %.0f km/h, steer %.2f, %s" % [t, at.length(), round, v.speed_kmh(), v.in_steer, line])
			if eye != null and t >= next_shot:
				next_shot = t + (1.6 if id == "coupe" else 2.4)
				eye.global_position = Vector3(middle.x - world.origin_x, v.global_position.y + 150.0, middle.y - world.origin_z)
				eye.global_rotation = Vector3(-PI * 0.5, 0.0, 0.0)
				eye.make_current()
				await RenderingServer.frame_post_draw
				if shot == 0:
					await RenderingServer.frame_post_draw # the first is still seen by the camera before
				get_viewport().get_texture().get_image().save_png("res://tests/output/ring_%.0f_%s_%02d.png" % [middle.x, id, shot])
				shot += 1
		elif was != Vector2.ZERO and at.length() > 60.0:
			break
		if wedged > 15.0:
			break
	var on := session.driver.autodrive_on
	if rim != null:
		var who: String = {0.0: "nobody at the wheel", 0.05: "a light hand on the wheel", 1.0: "until a firm hand takes over"}[grip]
		check(gap < 130.0 and quick < 450.0, "%s: the wheel turns along without spinning (at most %.0f degrees behind, %.0f degrees a second)" % [who, gap, quick])
		if grip > 0.5:
			check(held > 0.0 and not on and t - held < 1.2, "%s: it lets go (%.1f s after)" % [who, t - held])
			session.queue_free()
			for i in 10:
				await get_tree().process_frame
			return
		check(on, "%s: autodrive stays on" % who)
	check(was != Vector2.ZERO, "%s: comes to the roundabout" % id)
	check(was.length() > 40.0 and wedged < 15.0 and round * RoadCursor.side > 25.0, "%s: goes round it the right way and out again (%.0f degrees round, %.0f s, up to %.0f km/h)" % [id, round, t, top])
	check(past < 0.12, "%s: no wheel on the island or over a kerb (at most %.2f m past the tarmac%s)" % [id, past, where])
	check(hits.is_empty(), "%s: touches nothing%s" % [id, "" if hits.is_empty() else ": " + ", ".join(hits.keys())])
	if eye != null:
		eye.queue_free()
	session.queue_free()
	for i in 10:
		await get_tree().process_frame
