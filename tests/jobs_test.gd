extends Node
## Whole jobs in the real world, unattended: a taxi trip, a parcel, a load and a bus line, each from the offer to the
## pay, on autodrive, with the career keeping the books in a file of its own.
##   godot --headless --fixed-fps 30 --path . res://tests/jobs_test.tscn -- [--only=taxi,bus] [--start=7] [--minutes=9] [--verbose]
## With --hand somebody drives it who drives well, with the keys: then it has to earn full marks and full pay.

const HandDriver := preload("res://tests/hand_driver.gd")

var failures := 0
var session: DriveSession
var said: Array[String] = []
var _idle := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _begin(vehicle: String, career: bool = true) -> void:
	if session != null:
		session.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": vehicle, "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 7)), "career": career})
	(session.world as World).sync_loading = true
	session.acts.message.connect(func(text: String, _s: float) -> void:
		said.append(text)
		if Args.has("verbose"):
			print("    says: ", text))
	await _wait(2.0)
	var duty := session.acts.duty
	duty.taking = false
	for i in 900:
		await get_tree().process_frame
		if not duty.board.is_empty():
			break


func _run() -> void:
	Traffic.apply_preset(Args.text("traffic", "empty"))
	var c := Career.me()
	for l: String in Economy.LICENCES:
		if not c.has_licence(l):
			c.licences.append(l)
	c.xp = Economy.xp_for(5)
	var only := Args.text("only", "taxi,delivery,truck,bus").replace("+", ",").split(",")
	for trade in only:
		var id: String = {"taxi": "taxi", "delivery": "hatchback", "truck": "truck", "lorry": "lorry", "bus": "bus"}[trade]
		await _begin(id)
		await _job("truck" if trade == "lorry" else trade)
	Career.tidy_up()
	print("JOBS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## A place on a route, so many metres before its last road ends, and the way to face there.
func _before_end(route: Array, metres: float) -> Dictionary:
	for i in range(route.size() - 1, -1, -1):
		var leg: Dictionary = route[i]
		var long := float(leg["length"])
		if metres < long - 30.0:
			var k: Vector3i = leg["key"]
			var pts: PackedFloat64Array = session.world.gen.get_road(k.x, k.y, k.z)["points"]
			var n := pts.size() / 2
			var q := clampi(int((long - metres) / long * n), 2, n - 3)
			if not leg["forward"]:
				q = n - 1 - q
			var on := 1 if leg["forward"] else -1
			var way := Vector2(pts[(q + on) * 2] - pts[q * 2], pts[(q + on) * 2 + 1] - pts[q * 2 + 1]).normalized()
			var lane := Vector2(-way.y, way.x) * RoadCursor.side * 1.8
			return {"x": pts[q * 2] + lane.x, "z": pts[q * 2 + 1] + lane.y, "facing": Vector3(way.x, 0.0, way.y), "lift": 0.6, "road": true}
		metres = maxf(metres - long, 40.0)
	return {}


## How much room there is under a lorry and its trailer, every two metres from the front, and where the trailer touches.
func _ground_under(v: Vehicle) -> void:
	var space := v.get_world_3d().direct_space_state
	for part: RigidBody3D in [v, v.trailer]:
		var half := float(part.get("spec")["length"]) * 0.5
		var line := ""
		var z := -half
		while z <= half:
			var from := part.to_global(Vector3(0.0, 1.0, z))
			var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 4.0, 0xffffffff, [v.get_rid(), v.trailer.get_rid()])
			var hit := space.intersect_ray(q)
			line += "%.2f " % (from.y - (hit["position"] as Vector3).y - 1.0) if not hit.is_empty() else "- "
			z += 2.0
		print("          ground below %s: %s" % ["the lorry" if part == v else "the trailer", line])
	var state := PhysicsServer3D.body_get_direct_state(v.trailer.get_rid())
	for i in mini(state.get_contact_count(), 4):
		print("          the trailer touches %s with %s" % [state.get_contact_collider_object(i), v.trailer.to_local(state.get_contact_local_position(i))])


func _job(trade: String) -> void:
	print(trade)
	var duty := session.acts.duty
	var career := duty.career
	var list: Array = duty.board.get(trade, [])
	check(not list.is_empty(), "there is work (%d offers)" % list.size())
	for o: Dictionary in list:
		print("    %s | %s | %s | %.1f km | %s | %.1f km away" % [o["title"], o["line"], o["sub"], o["km"], Economy.money(o["pay"]), float(o["away"]) / 1000.0])
	if list.is_empty():
		return
	var fit := list.filter(func(o: Dictionary) -> bool: return duty.cannot(o) == "")
	if not fit.is_empty():
		list = fit
	# The shortest of them, to save time.
	if Args.has("kind"):
		var same := list.filter(func(o: Dictionary) -> bool: return o.get("kind", "") == Args.text("kind", ""))
		list = same if not same.is_empty() else list
	var pick: Dictionary = list[0]
	for o: Dictionary in list:
		if float(o["km"]) + float(o["away"]) / 1000.0 < float(pick["km"]) + float(pick["away"]) / 1000.0:
			pick = o
	var money := career.money
	var xp := career.xp
	var jobs := career.jobs_done(trade)
	duty.vehicle.fuel = 0.8
	var taken := duty.start(pick)
	check(taken, "it is taken" if taken else "it is taken (%s)" % duty.cannot(pick))
	if not taken:
		return
	var job := duty.job
	var ended := [{}]
	var over := [false]
	duty.job_ended.connect(func(s: Dictionary) -> void:
		ended[0] = s
		over[0] = true)
	await _wait(1.0)
	var cards := {}
	var hand: HandDriver = HandDriver.new(session) if Args.has("hand") or Args.has("keys") else null
	session.driver.set_autodrive(hand == null)
	var t := 0.0
	var limit := Args.number("minutes", 9.0) * 60.0
	var last := 0.0
	# What the career costs is measured by calling it from here.
	duty.set_physics_process(false)
	var spent := 0
	var worst := 0
	var calls := 0
	var over_two := 0
	var noise_over := 0
	var stood := 0.0
	var skipped := -1
	var helped_at := -1
	var set_off := -1.0
	var replans := session.nav.replans
	if Args.has("verbose"):
		var hit := func(strength: float) -> void:
			var v := session.vehicle
			var names: Array[String] = []
			for b: Node3D in v.get_colliding_bodies():
				var owns: Node = b.get_parent()
				while owns != null and String(owns.name).begins_with("@"):
					owns = owns.get_parent()
				names.append("%s in %s" % [b.name, owns.name if owns != null else &"nothing"])
			var c: RoadCursor = session.driver.autodrive.cursor
			print("        hits with %.1f at t=%d: %s; %.1f m beside road %s (half %.1f), %.0f m along of %.0f, at %.0f, %.0f" % [strength, int(session.acts.duty.job.time) if session.acts.duty.job != null else -1, names, c.follow(v.global_position) if c.valid() else INF, c.key, c.half_width() if c.valid() else 0.0, c.along() if c.valid() else 0.0, c.length() if c.valid() else 0.0, v.global_position.x + session.world.origin_x, v.global_position.z + session.world.origin_z])
			# Where it touches, as seen from the gate of the yard: metres to the side of its middle, and out of it.
			var state := PhysicsServer3D.body_get_direct_state(v.get_rid())
			var me := session.acts.duty.where()
			var yard := session.acts.duty.link.yard_at(me.x, me.y, 14.0)
			for i in mini(state.get_contact_count(), 4):
				var p := state.get_contact_collider_position(i)
				var at := Vector2(p.x + session.world.origin_x, p.z + session.world.origin_z)
				if not yard.is_empty():
					var g := WorldLink.gate(yard)
					var out := (g[2] - g[1]).normalized()
					print("          touches at %.1f to the side of the gate, %.1f outside, %.1f up; the nose points %.0f degrees past the way in" % [(at - g[1]).dot(Vector2(-out.y, out.x)), (at - g[1]).dot(out), p.y - v.global_position.y, rad_to_deg(Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).angle_to(-out))])
			for b: Node3D in v.get_colliding_bodies():
				if not b is CollisionObject3D:
					continue
				if b is TrafficCar:
					var car := b as TrafficCar
					print("          a %s car, facing %.0f against %.0f, %s, it goes %.1f m/s" % ["passing" if car.temporary else "parked", car.global_rotation_degrees.y, v.global_rotation_degrees.y, car.get("state") if "state" in car else "", car.linear_velocity.length()])
				var o := b as CollisionObject3D
				for id in o.get_shape_owners():
					var tf: Transform3D = o.global_transform * o.shape_owner_get_transform(id)
					var shape := o.shape_owner_get_shape(id, 0)
					var room := tf * shape.get_debug_mesh().get_aabb()
					if room.size.length() < 60.0 and room.grow(1.2).intersects(AABB(v.global_position, Vector3.ZERO).grow(float(v.spec["length"]) * 0.5)):
						print("          %s %s with its middle at %.1f, %.1f, %.1f up, in %s" % [shape.get_class(), room.size, room.get_center().x + session.world.origin_x, room.get_center().z + session.world.origin_z, room.get_center().y - v.global_position.y, o.get_parent().get_parent().name])
			if hand != null:
				print("        " + hand.where())
		session.vehicle.impact.connect(hit)
		job.score.noticed.connect(func(what: String, _words: String) -> void:
			print("        noticed %s at t=%d on %s: junction %s, %.1f m to it, line %.1f, red for %.1f; %s" % [what, int(job.time), session.nav.cursor.key, job.score._node, job.score._to_node, job.score._line, job.score._red_for, hand.where() if hand != null else ""]))
	while t < limit and not over[0]:
		await get_tree().physics_frame
		# A long way in parts: with --skip=1.5 the middle of it is left out, all but the first and last so many kilometres.
		if Args.has("skip") and session.nav.has_route and duty.job != null and duty.job.step().get("do", "") == "stop" and not session.moving and duty.link.yard_at(duty.where().x, duty.where().y).is_empty():
			var some := Args.number("skip", 1.5) * 1000.0
			if skipped != duty.job.at and session.nav.remaining > some * 2.0 + 500.0:
				if set_off < 0.0 or set_off < session.nav.remaining:
					set_off = session.nav.remaining
				elif set_off - session.nav.remaining > some:
					skipped = duty.job.at
					set_off = -1.0
					var spot := _before_end(session.nav.route, some)
					print("    t=%d  %.1f km are left out" % [int(t), (session.nav.remaining - some) / 1000.0])
					session.take(func() -> Dictionary: return spot)
		if hand != null:
			hand.step(1.0 / Engine.physics_ticks_per_second)
		var t0 := Time.get_ticks_usec()
		duty._physics_process(1.0 / Engine.physics_ticks_per_second)
		var us := Time.get_ticks_usec() - t0
		var n0 := Time.get_ticks_usec()
		for i in 1500: # about as long as a step of the career takes, to see what the machine itself holds up
			_idle += i
		noise_over += int(Time.get_ticks_usec() - n0 > 2000)
		spent += us
		worst = maxi(worst, us)
		over_two += int(us > 2000)
		if us > 2000 and Args.has("verbose"):
			print("        %.1f ms at t=%d: step %d, planning %s, second %.2f, kerb %s" % [us / 1000.0, int(t), duty.job.at if duty.job != null else -1, session.nav.planning, duty._second, duty.job != null and not duty.job._kerb.is_empty()])
		calls += 1
		stood = stood + 1.0 / Engine.physics_ticks_per_second if absf(session.vehicle.speed) < 0.6 else 0.0
		if stood > 100.0:
			print("    it has stood still for a long time at %.0f, %.0f, for: %s" % [session.vehicle.global_position.x + session.world.origin_x, session.vehicle.global_position.z + session.world.origin_z, duty.job.step() if duty.job != null else {}])
			break
		t += 1.0 / Engine.physics_ticks_per_second
		if duty.job != null:
			var card := duty.job.card()
			if not cards.has(card.get("line", "")):
				cards[card.get("line", "")] = true
				print("    t=%d  %s%s" % [int(t), card["line"], "   [%s]" % str(card["time_left"]) if card.has("time_left") else ""])
			# On autodrive bays are for the helper; steering a truck backwards is not what autodrive does.
			if duty.help.get("id", "") == "park" and (hand == null or hand.gave_up) and absf(duty.vehicle.speed) < 0.5 and helped_at != duty.job.at and not session.moving:
				helped_at = duty.job.at # once for each bay
				duty.use_long()
			elif duty.help.get("id", "") in ["hitch", "unhitch"]:
				duty.use()
			if hand == null and not session.driver.autodrive_on and duty.job != null and not (duty.job.step().get("do", "") in ["dock", "hitch"]):
				session.driver.set_autodrive(true)
		if session.nav.replans != replans:
			replans = session.nav.replans
			if Args.has("verbose"):
				var ac: RoadCursor = session.driver.autodrive.cursor
				print("        new way at t=%d: %s; autodrive is on %s, %.1f m beside it, going %d km/h" % [int(t), session.nav.replan_reason, ac.key, ac.follow(session.vehicle.global_position) if ac.valid() else INF, int(session.vehicle.speed_kmh())])
		if Args.has("verbose") and session.vehicle.trailer != null and not session.vehicle.trailer.contact_monitor:
			session.vehicle.trailer.contact_monitor = true
			session.vehicle.trailer.max_contacts_reported = 4
		if Args.has("verbose") and t - last > 15.0:
			last = t
			var a: Autodrive = session.driver.autodrive
			var v := session.vehicle
			if absf(v.speed) < 0.5 and duty.job != null and duty.job.step().get("do", "") in ["via", "stop"]:
				var ob: Array = a.obstacle_ahead.call(v) if a.obstacle_ahead.is_valid() else []
				print("        stands: throttle %.2f brake %.2f hand %.2f steer %.2f, %.1f m from the road, facing %.2f, ahead %s, halt %s, auto %s, frozen %s, up %.2f, touches %d" % [v.in_throttle, v.in_brake, v.in_handbrake, v.in_steer, a.cursor.follow(v.global_position) if a.cursor.valid() else INF, a.cursor.tangent().dot(-v.global_transform.basis.z) if a.cursor.valid() else 0.0, ob, a.halt, session.driver.autodrive_on, v.frozen_input, v.global_transform.basis.y.y, v.get_contact_count()])
			if duty.job != null and not duty.job._kerb.is_empty():
				print("        beside the marked place: %s" % ParkingJudge.compare(v.global_transform, Job._standing(duty.job._kerb), true))
			if v.trailer != null and v.trailer.get_contact_count() > 0:
				_ground_under(v)
			if v.trailer != null and absf(v.speed) < 1.0:
				var tx: Transform3D = v.trailer.global_transform
				print("        lorry at %.1f, %.1f facing %.0f, trailer at %.1f, %.1f facing %.0f, it touches %s, wheel slip rear %.2f" % [v.global_position.x + session.world.origin_x, v.global_position.z + session.world.origin_z, v.global_rotation_degrees.y, tx.origin.x + session.world.origin_x, tx.origin.z + session.world.origin_z, v.trailer.global_rotation_degrees.y, v.trailer.get_colliding_bodies().map(func(b: Node) -> String: return "%s at %s" % [b.name, (b as Node3D).global_position + Vector3(session.world.origin_x, 0, session.world.origin_z)]), absf(v.out[Vehicle.O_REAR_SLIDE])])
			print("      t=%d %.1f km to go, %s in %d m, %d km/h, step %d, kerb %.2f" % [int(t), session.nav.remaining / 1000.0, session.nav.turn, int(session.nav.turn_dist), int(session.vehicle.speed_kmh()), duty.job.at if duty.job != null else -1, session.driver.autodrive._kerb])
	duty.set_physics_process(true)
	if hand != null:
		hand.let_go()
		if hand.keys:
			print("    steered with %d presses of a key" % hand.presses)
	print("    the career takes %.3f ms a step, %.1f ms at worst, over 2 ms %d times in %d (a short loop that does nothing: %d times)" % [spent / 1000.0 / maxi(calls, 1), worst / 1000.0, over_two, calls, noise_over])
	check(over[0] and not (ended[0] as Dictionary).is_empty(), "it is done after %d s" % int(t))
	if (ended[0] as Dictionary).is_empty():
		return
	var s: Dictionary = ended[0]
	print("    ride: rough %.2f, care %.2f, harsh %s, knocks %.1f, over the limit %d, red %d" % [job.score.rough, job.score.care, job.score.harsh, job.score.knocks, job.score.speeding, job.score.reds])
	print("    %.1f stars, %s, %s" % [s["stars"], s["words"], s["lines"]])
	check(int(s["total"]) > 0 and career.money == money + int(s["total"]), "it pays %s, and the money is there" % Economy.money(s["total"]))
	check(career.xp > xp and career.jobs_done(trade) == jobs + 1, "with %d experience, and the rating is now %.2f" % [career.xp - xp, career.rating(trade)])
	if hand != null and Args.has("skip"):
		check(float(s["stars"]) >= 4.7, "somebody who drives well gets full marks")
		check(not job.helped, "without the helper") # the pay goes by the way driven, and some of that was left out
	elif hand != null:
		check(float(s["stars"]) >= 4.7, "somebody who drives well gets full marks")
		var due := int(pick["pay"]) * (0.8 if job.helped else 1.0) * (Economy.LENT_SHARE if duty.lent else 1.0)
		check(int(s["total"]) >= int(due) - 5, "and the full pay" + (", the lent vehicle's share taken off" if duty.lent else "") + (", but for the helper who parked it" if job.helped else ""))
	else:
		check(int(s["total"]) < int(pick["pay"]) * 1.2, "autodrive does not earn the full pay")
		check(float(s["stars"]) > 2.5, "autodrive drives it decently")
	check(session.acts.current == "" and session.acts.job == null and not session.nav.has_route, "nothing is left over")
	check(duty.vehicle.fuel < 0.8, "fuel was used: %.1f %s for %.1f km" % [(0.8 - duty.vehicle.fuel) * duty.fuel.tank, duty.fuel.unit(), s["km"]])
	career.settle()
	var kept := Career._read(career.path)
	check(int(kept.get("money", -1)) == career.money, "and it is on file")
