extends Node
## Autodrive for a long time through everything: from place to place by routes, in traffic. Lists every touch, every
## new route because a turn was missed, every time it gave up and every standstill of more than a minute, with its place.
##   tools/godot_run.sh 560 --headless --fixed-fps 30 res://tests/long_drive_test.tscn -- [--vehicle=bus] [--minutes=20]
##   [--time=22] [--wet] [--trailer=box] [--start=1] [--seed=] [--traffic=realistic] [--quit=600000]

var failures := 0
var session: DriveSession
var world: World
var touches := 0
var hard := 0
var t := 0.0
var _last := {} # what was touched -> when


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _place() -> String:
	var v := session.vehicle
	var c: RoadCursor = session.driver.autodrive.cursor
	return "at (%.0f, %.0f) after %.0f s, %.0f km/h, %s, aside %.1f, road %s, %.0f m to the junction" % [v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, t, v.speed_kmh(), "in a turn" if session.driver.autodrive.turn != null else ("out of a yard" if session.driver.autodrive._yard != null else "on the road"), session.driver.autodrive.pass_shift, c.key if c.valid() else "none", c.to_junction() if c.valid() else -1.0]


func _on_touch(what: Node, who: WheeledBody) -> void:
	if what == null or what == session.vehicle or what == session.vehicle.trailer:
		return
	var up := what.get_parent()
	var name_of := "%s of %s in %s" % [(what as TrafficCar).spec_id if what is TrafficCar else String(what.name), up.name, up.get_parent().name if up.get_parent() != null else &""]
	if t - float(_last.get(name_of, -99.0)) < 5.0:
		return
	_last[name_of] = t
	touches += 1
	var push := 0.0
	var state := PhysicsServer3D.body_get_direct_state(who.get_rid())
	var spot := Vector3.ZERO
	for k in state.get_contact_count():
		if state.get_contact_collider_object(k) == what:
			push += state.get_contact_impulse(k).length()
			spot = who.global_transform.affine_inverse() * state.get_contact_local_position(k)
	print("  TOUCH  the %s and %s, %.2f m/s of push, %.1f m to the right, %.1f up, %.1f back; %s%s" % ["trailer" if who is Trailer else "vehicle", name_of, push / who.mass, spot.x, spot.y, spot.z, _place(), "" if not (what is TrafficCar) else ", its %.0f km/h, facing %.1f, state %d" % [(what as TrafficCar).speed * 3.6, (what as TrafficCar).heading.dot(-who.global_transform.basis.z), (what as TrafficCar).state]])


func _run() -> void:
	await get_tree().process_frame
	var minutes := Args.number("minutes", 20.0)
	Traffic.apply_preset(Args.text("traffic", "realistic"))
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 1)), "time": Args.number("time", 13.0), "weather": "fair", "trailer": Args.text("trailer", "")})
	if Args.has("shuffle"): # other traffic than usual
		(session.world.get("traffic") as Traffic)._rng.seed = int(Args.number("shuffle", 1))
	world = session.world
	world.sync_loading = true
	if world.atmosphere != null:
		world.atmosphere.set("dynamic_weather", false)
		if Args.has("wet"):
			world.atmosphere.call("set_weather", "rain")
			world.wetness = 1.0
	for i in 240:
		await get_tree().physics_frame
	var v := session.vehicle
	var nav := session.nav
	var auto: Autodrive = session.driver.autodrive
	for body: WheeledBody in [v, v.trailer]:
		if body != null:
			body.contact_monitor = true
			body.max_contacts_reported = 8
			body.body_entered.connect(_on_touch.bind(body))
	v.impact.connect(func(dv: float) -> void:
		if dv > 3.0:
			hard += 1
			print("  HARD   knock of %.1f m/s %s" % [dv, _place()]))
	var given_up := [0]
	session.driver.message.connect(func(text: String) -> void:
		if text.contains("blocked") or text.contains("cannot start"):
			given_up[0] += 1
			print("  GIVES UP  \"%s\" %s" % [text, _place()]))
	var arrived := [0]
	nav.arrived.connect(func(place: String) -> void:
		arrived[0] += 1
		print("    arrived at %s after %.0f s" % [place, t]))
	session.driver.set_autodrive(true)
	var been := {}
	var kinds := {} # metres on each kind of road
	var still := 0.0
	var spot := Vector2.INF
	var stands := 0
	var seen := nav.replans
	var missed := 0
	var gone := 0.0
	var next_ask := 0.0
	var stander: TrafficCar = null
	var queue: Array[TrafficCar] = []
	var stander_at := Transform3D.IDENTITY
	var off := 0.0
	for i in int(minutes * 60.0 * 120.0):
		await get_tree().physics_frame
		t = i / 120.0
		var here := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		gone += absf(v.speed) / 120.0
		if Args.has("queue"): # three wait on the road that it turns into in several goes, the first so many metres before the junction
			var on := auto._moves
			if queue.is_empty() and i % 15 == 0 and auto.turn != null and on.size() > 60 and auto._move * 10 > on.size() / 6 * 6 and on[auto._move * 6 + 4] > 0.0:
				var back := Args.number("queue", 16.0)
				var made: Array[TrafficCar] = []
				var free := true
				for id: String in ["muscle", "hatchback", "lorry"]:
					var one := TrafficCar.new()
					one.setup(world.traffic, id, Color.WHITE, true)
					var on_road := RoadCursor.new()
					on_road.roads = world.roads
					on_road.key = auto.turn.to
					on_road.forward = not auto.turn.to_forward
					back += one.length * 0.5
					on_road.set_along(on_road.length() - back if on_road.forward else back)
					back += one.length * 0.5 + 2.0
					one.cursor = on_road
					one.temporary = false
					one.lane = one._lane()
					one.lane_home = one.lane
					one.lane_target = one.lane
					var there := on_road.lane_point(one.lane) - v.global_position
					var beside := absf(there.dot(v.global_transform.basis.x))
					free = free and (beside > one.half_w + 1.27 + 0.3 or absf(there.dot(v.global_transform.basis.z)) > one.length * 0.5 + 7.0)
					made.append(one)
				for one in made:
					if not free: # the bus still swings through there: a moment later
						one.free()
						continue
					world.traffic.add_child(one)
					(world.traffic as Traffic).cars.append(one)
					one.snap()
					queue.append(one)
				if free:
					print("  a queue stands there from %.0f s on, %s" % [t, queue.map(func(q: TrafficCar) -> String: var w := v.global_transform.affine_inverse() * q.global_position; return "%.1f ahead %.1f right" % [-w.z, w.x])])
			for q in queue:
				if is_instance_valid(q):
					q.speed = 0.0
					q.back_wait = 99.0
					q.back_off = 0.0
					q.stopped_for = maxf(q.stopped_for, 5.0)
		if Args.has("stander"): # somebody stands beside the way out of a turn in several goes, and cannot roll back
			var goes := auto._moves
			if stander == null and v.speed > 0.3 and goes.size() > 60 and auto._move * 10 > goes.size() / 6 * 8 - 4 and goes[auto._move * 6 + 4] > 0.0:
				stander = (world.traffic as Traffic).add_parked(v.global_transform * Vector3(-Args.number("stander", 2.75), 0.0, -7.4) + Vector3(world.origin_x, 0.0, world.origin_z), v.global_transform.basis.z, 0.5)
				stander.state = TrafficCar.State.DRIVING
				stander.cursor = auto.cursor.copy()
				stander.set_physics_process(false)
				stander_at = stander.global_transform
				print("  a %s stands beside it from %.0f s on" % [stander.spec_id, t])
			if stander != null and is_instance_valid(stander):
				stander.global_transform = stander_at.translated(Vector3.ZERO)
				stander.speed = 0.0
				stander.stopped_for += 1.0 / 120.0
				stander.back_off = 0.0
				stander.back_wait = 99.0
		if Args.has("trace") and i % 180 == 0 and i / 120.0 > Args.number("trace", 0.0): # what autodrive is about, and who stands around it
			var tr: Traffic = world.traffic
			print("  %.1f s %.1f km/h of %.1f, pedals %.2f %.2f, move %d of %d gear %.0f, patience %.1f, balked %d, blocked %.1f tries %d, \"%s\", turn s %.1f" % [i / 120.0, v.speed_kmh(), auto.target_speed * 3.6, v.in_throttle, v.in_brake, auto._move, auto._moves.size() / 6, auto._moves[auto._move * 6 + 4] if auto._move * 6 + 4 < auto._moves.size() else 0.0, auto._patience, auto._balked, auto._blocked, auto._tries, auto.told, auto._turn_s])
			for c in tr.cars:
				var r := v.global_transform.affine_inverse() * c.global_position
				if r.length() < 26.0:
					print("        %s %.1f ahead %.1f right, facing %.1f, %.0f km/h, stopped %.0f, waits %s \"%s\", rolls back %.1f again in %.1f, room behind %s, trailer %s" % [c.spec_id, -r.z, r.x, c.heading.dot(-v.global_transform.basis.z), c.speed * 3.6, c.stopped_for, c.waiting, c.refused, c.back_off, c.back_wait, tr.room_behind(c) if c.back_off > 0.0 else "?", c.trailer != null])
		if Args.has("watch") and i % 60 == 0:
			var by := Args.text("watch").split_floats(",") # x, z: tells all about it there, twice a second
			if here.distance_to(Vector2(by[0], by[1])) < 30.0:
				print("    %s; uphill %.3f, speed %.2f, wants %.2f, pedals %.2f %.2f, steer %.2f, backing %.1f, tries %d, in its way %s" % [_place(), -v.global_transform.basis.z.y, v.speed, auto.target_speed, v.in_throttle, v.in_brake, v.in_steer, auto._backing, auto._tries, world.traffic.obstacle_for(v)])
				for car: TrafficCar in world.traffic.cars if i % 600 == 0 else ([] as Array[TrafficCar]):
					var to := car.global_position - v.global_position
					if to.length() < 28.0 and car.cursor != null:
						var name_of: Callable = func(x: Object) -> String: return "nobody" if x == null or not is_instance_valid(x) else ("the player" if x == v else "%s %d" % [(x as TrafficCar).spec_id if x is TrafficCar else x.get_class(), x.get_instance_id() % 1000])
						print("        %s: %.1f m ahead, %.1f right, facing %.1f, %.0f km/h, stopped %.0f s, on %s, %.0f m to go, next %s, waits %s, has the junction %s, refused '%s', behind %s at %.1f, in a turn %s, squeezes by %s" % [name_of.call(car), to.dot(-v.global_transform.basis.z), to.dot(v.global_transform.basis.x), car.heading.dot(-v.global_transform.basis.z), car.speed * 3.6, car.stopped_for, car.cursor.key, car.cursor.to_junction(), world.traffic._next_road(car.cursor), car.waiting, car.has_lock, car.refused, name_of.call(car.lead), car.lead_gap, car.turn != null, name_of.call(car.squeezing)])
		if auto.cursor.valid():
			var d := auto.cursor.data()
			var kind := "motorway" if int(d.get("kind", 0)) == 2 else ("slip road" if int(d.get("kind", 0)) == 3 else ("town" if auto.cursor.built_up() else "country"))
			kinds[kind] = float(kinds.get(kind, 0.0)) + absf(v.speed) / 120.0
		if nav.replans != seen:
			seen = nav.replans
			missed += 1
			print("  MISSED  new route: %s; %s" % [nav.replan_reason, _place()])
		# Standing, or creeping to and fro on the spot.
		if here.distance_to(spot) > 5.0:
			if still > 60.0:
				print("         and got on after %.0f s" % still)
			spot = here
			still = 0.0
		else:
			var was := still
			still += 1.0 / 120.0
			if was <= 60.0 and still > 60.0:
				stands += 1
				var traffic: Traffic = world.traffic
				print("  STANDS  for a minute %s; in its way %s, wants %.0f km/h, pedals %.2f %.2f, signal %d, lane %.1f, aside %.1f" % [_place(), str(traffic.obstacle_for(v)), auto.target_speed * 3.6, v.in_throttle, v.in_brake, traffic.signal_state(auto.cursor.junction_ahead(), auto.cursor.key) if auto.cursor.valid() else -9, auto.lane_wanted(), auto.pass_shift])
				print("           touches %s, blocked %.1f after %d tries, backing %.1f, stood %.0f s for people, steer %.2f, hill %.2f" % [v.get_colliding_bodies().map(func(b: Node) -> String: return "%s of %s" % [b.name, b.get_parent().name]), auto._blocked, auto._tries, auto._backing, auto._for_people, v.in_steer, -v.global_transform.basis.z.y])
				var around: Array = traffic.cars.duplicate()
				around.sort_custom(func(x: TrafficCar, y: TrafficCar) -> bool: return x.global_position.distance_squared_to(v.global_position) < y.global_position.distance_squared_to(v.global_position))
				for k in mini(4, around.size()):
					var o: TrafficCar = around[k]
					var rel := v.global_transform.affine_inverse() * o.global_position
					print("           %s state %d, %.1f m ahead, %.1f m right, facing %.1f, %.0f km/h, stopped %.0f s" % [o.spec_id, o.state, -rel.z, rel.x, o.heading.dot(-v.global_transform.basis.z), o.speed * 3.6, o.stopped_for])
			if still > 180.0:
				print("         given up on after 3 minutes, put back on the road")
				session.driver.recover()
				still = 0.0
				spot = Vector2.INF
		off = off + 1.0 / 120.0 if not session.driver.autodrive_on else 0.0
		if off > 3.0:
			session.driver.recover()
			for k in 60:
				await get_tree().physics_frame
			session.driver.set_autodrive(true)
			off = 0.0
		# On to the next place: towns, cities and villages in turn, not one that it has been to.
		if not nav.has_route and not nav.planning and t >= next_ask:
			next_ask = t + 6.0
			var best := {}
			var best_score := INF
			var wish: int = [3, 1, 2][been.size() % 3]
			for p: Dictionary in world.places.places_near(here.x, here.y, 9000.0):
				var far := here.distance_to(Vector2(float(p["x"]), float(p["z"])))
				if been.has(p["name"]) or far < 1500.0:
					continue
				var score := far + (0.0 if int(p["type"]) == wish else 6000.0)
				if score < best_score:
					best_score = score
					best = p
			if not best.is_empty():
				been[best["name"]] = true
				print("    %.0f s: off to %s, kind %d, %.1f km away" % [t, best["name"], best["type"], here.distance_to(Vector2(float(best["x"]), float(best["z"]))) / 1000.0])
				nav.go_to(best["cell"], best["name"], best["type"])
				session.driver.set_autodrive(true)
	var ways := ""
	for kind: String in kinds:
		ways += "%s %.1f km, " % [kind, float(kinds[kind]) / 1000.0]
	print("%s drove %.1f km in %.0f minutes: %s%d places reached" % [Args.text("vehicle", "coupe"), gone / 1000.0, minutes, ways, arrived[0]])
	check(gone > minutes * 350.0, "gets on (%.1f km)" % (gone / 1000.0))
	check(touches == 0, "touches nothing (%d)" % touches)
	check(not Args.has("queue") or not queue.is_empty(), "the queue it was to pass was there")
	check(hard == 0, "no hard knock (%d)" % hard)
	check(missed == 0, "misses no turn (%d)" % missed)
	check(stands == 0, "never stands for more than a minute (%d)" % stands)
	check(given_up[0] == 0, "never gives up (%d)" % given_up[0])
	print("LONG DRIVE TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
