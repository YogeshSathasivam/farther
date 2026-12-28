extends Node
## A train runs into a vehicle on a level crossing. Whatever it is, however it stands and however fast the train
## comes: it is hit once, no train ever runs through it, it ends upright beside the line, clear of both tracks, and
## drives away by itself. A trailer goes with its lorry, and one that was left there is cleared as well.
##   godot --headless --fixed-fps 60 --path . res://tests/train_hit_test.tscn [-- --vehicle=lorry --trailer=box --seed=7]

const SLOW := 7.0 # metres per second: the slowest goods train, and the fastest there is
const FAST := 50.0
const IN_THE_TRAIN := 0.25 # metres it may overlap for a moment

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
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "trailer": Args.text("trailer", ""), "cargo": 1.0, "seed": int(Args.number("seed", 20261224)), "start": 0})
	world = session.world
	world.sync_loading = true
	rails = world.rails
	session.driver.set_process(false) # the test has the pedals
	session.driver.set_physics_process(false)
	var c := await _crossing()
	check(c != null, "found a level crossing")
	if c != null:
		for kind: int in [1, 0] if not Args.has("left") else []:
			for turned: float in [0.0, 40.0 if float(session.vehicle.spec["length"]) < 6.0 else 22.0]: # a long one is between the posts
				for part: float in [0.0, 0.7, -0.7]:
					await _hit(c, kind, SLOW if kind == 1 else FAST, turned, part)
		if Args.text("trailer", "") != "":
			for kind: int in [1, 0]:
				await _left(c, kind, SLOW if kind == 1 else FAST)
	print("TRAIN HIT TEST PASSED" if failures == 0 else "TRAIN HIT TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _crossing() -> Rails.Crossing:
	for ring in 8:
		for cj in range(-ring, ring + 1):
			for ci in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring:
					continue
				for dir in 4:
					if not world.gen.has_road(ci, cj, dir):
						continue
					for q: Dictionary in world.gen.get_road(ci, cj, dir).get("rail_crosses", []):
						if int(q["kind"]) != 0:
							continue
						var way := Vector3(-float(q["tz"]), 0.0, float(q["tx"]))
						session.vehicle.place(world.teleport(float(q["x"]) + way.x * 60.0, float(q["z"]) + way.z * 60.0, way))
						world.settle()
						for i in 30:
							await get_tree().physics_frame
						for c: Rails.Crossing in rails._roads.get(Vector3i(ci, cj, dir), []):
							if Vector2(c.x - float(q["x"]), c.z - float(q["z"])).length() < 1.0:
								return c
	return null


## Sends a train of one kind at the crossing so that its front is there in a moment, at a speed.
func _send(c: Rails.Crossing, kind: int, speed: float) -> void:
	var line: Rails.Line = rails.lines[c.line]
	var half: float = 46.0 if kind == RailTimes.PASSENGER else rails.trains.freight_half
	var there := clampf(c.rail_s - half - speed * 1.5 - 14.0, line.times.from + 1.0, line.times.to - 1.0)
	rails.clock += fposmod(line.times.when(kind, 1, there) - RailTimes.phase(kind, rails.clock).y, RailTimes.PERIOD)


## Takes the vehicle out of the way until the trains of the case before are gone.
func _ready_for(c: Rails.Crossing, kind: int, speed: float, road: Vector3) -> void:
	var pose := rails.lines[c.line].path.pose(c.rail_s, 1, 2.0, world.origin_x, world.origin_z) as Transform3D
	session.vehicle.place(Transform3D(Basis.looking_at(road, Vector3.UP), pose.origin + road * 60.0 + Vector3.UP * 0.7))
	_send(c, kind, speed)
	for i in 12:
		await get_tree().physics_frame


func _train(c: Rails.Crossing, kind: int) -> Trains.Train:
	for t: Trains.Train in rails.trains.live.values():
		if t.id[0] == c.line and int(t.id[1]) == kind and int(t.id[2]) == 1:
			return t
	return null


## How deep any of these is inside a train, and how far they all are from the way of one, at the least.
func _where(c: Rails.Crossing, bodies: Array) -> Vector2:
	var line: Rails.Line = rails.lines[c.line]
	var deep := 0.0
	var free := INF
	for p: WheeledBody in bodies:
		var s := line.path.nearest(p.global_position.x + world.origin_x, p.global_position.z + world.origin_z)
		for dir: int in [1, -1]:
			var shape := Shunt.corners(p, line.path.pose(s, dir, 2.0, world.origin_x, world.origin_z))
			var lo := INF
			var hi := -INF
			for q in shape:
				lo = minf(lo, q.x)
				hi = maxf(hi, q.x)
			free = minf(free, maxf(lo, -hi) - Shunt.TRAIN)
			for t: Trains.Train in rails.trains.live.values():
				if t.id[0] != c.line or int(t.id[2]) != dir:
					continue
				var reach := Shunt.inside(shape, Shunt.TRAIN)
				var nose := (s - t.at) * dir
				if reach.x < INF and nose + reach.y > -t.half and nose + reach.x < t.half:
					# The shorter way out: back from its front, or off to a side.
					deep = maxf(deep, minf(t.half - nose - reach.x, minf(hi + Shunt.TRAIN, Shunt.TRAIN - lo)))
	return Vector2(deep, free)


func _hit(c: Rails.Crossing, kind: int, speed: float, turned: float, part: float) -> void:
	var car := session.vehicle
	var line: Rails.Line = rails.lines[c.line]
	var pose := line.path.pose(c.rail_s, 1, 2.0, world.origin_x, world.origin_z)
	var road := Vector3(c.rx, 0.0, c.rz).rotated(Vector3.UP, deg_to_rad(turned))
	# With its middle on the track, its front, or its back. With a trailer the back is that of the trailer.
	var whole := float(car.spec["length"]) * 0.5
	var bodies: Array = [car]
	var shift := part * whole
	if is_instance_valid(car.trailer):
		bodies.append(car.trailer)
		shift = {0.0: 4.0, 0.7: 13.0}.get(part, -1.5)
	car.in_handbrake = 1.0
	car.in_throttle = 0.0
	await _ready_for(c, kind, speed, road)
	car.place(Transform3D(Basis.looking_at(road, Vector3.UP), pose.origin + road * shift + Vector3.UP * 0.7))
	var hits: int = rails.trains.hits
	var deep := 0.0
	var after := 0.0
	var stuck := {} # what it touches while it sets off
	var waited := 0.0
	var longest := 0.0
	while after < 11.0 and waited < 12.0:
		await get_tree().physics_frame
		var dt := 1.0 / Engine.physics_ticks_per_second
		var t := _train(c, kind)
		if rails.trains.hits == hits:
			waited += dt
			if t != null:
				var pace := line.times.pace(kind, 1, line.times.when(kind, 1, clampf(t.at, line.times.from + 1.0, line.times.to - 1.0)))
				t.share = speed / maxf(pace, 1.0) # nobody at its brakes
		else:
			after += dt
			for one in rails.trains.shunts:
				if one.held < 0.0:
					longest = after
		deep = maxf(deep, _where(c, bodies).x)
	var free := _where(c, bodies).y
	var up := INF
	for p: WheeledBody in bodies:
		up = minf(up, p.global_transform.basis.y.y)
	var ends := Vector2(car.global_position.x + world.origin_x - c.x, car.global_position.z + world.origin_z - c.z).length()
	var met: int = rails.trains.hits - hits
	var from := car.global_position
	var away := 0.0
	var helped := false
	var last := from
	for way: int in [0, 1, 0]: # ahead, or back out, or ahead from the road where it was put
		if away > 3.0:
			break
		from = car.global_position
		car.sim.set_drive_mode(1 if way == 0 else -1)
		car.in_handbrake = 0.0
		for i in 120 * 7:
			await get_tree().physics_frame
			car.in_throttle = 0.6
			for b: Node in car.get_colliding_bodies():
				stuck["%s of %s at %s layer %d" % [b.name.validate_node_name().rstrip("0123456789_"), b.get_parent().get_parent().name, (b as Node3D).global_position.snapped(Vector3.ONE), b.get("collision_layer")]] = true
			car.in_clutch = 0.0
			if car.global_position.distance_to(last) > 5.0: # not driven: it has been put on the road
				helped = true
				last = car.global_position
				from = last
				away = 0.0
			last = car.global_position
			away = maxf(away, last.distance_to(from))
			if away > 3.0:
				break
	car.in_throttle = 0.0
	car.sim.set_drive_mode(1)
	var good := met == 1 and deep < IN_THE_TRAIN and free > 0.4 and up > 0.8 and away > 3.0
	if not good:
		print("        it touches ", stuck.keys())
	check(good, "%s at %2.0f km/h, %s, turned by %2.0f: hit %d times, at most %.2f m inside the train, %.1f m beside it after %.1f s, upright %.2f, drives on %.1f m%s, %.0f m from the crossing" % [["passenger train", "goods train"][kind], speed * 3.6, {0.0: "its middle on the track", 0.7: "its back on the track"}.get(part, "its front on the track"), turned, met, deep, free, longest, up, away, " after it was put on the road" if helped else "", ends])


## A trailer is left on the line. The lorry has gone on.
func _left(c: Rails.Crossing, kind: int, speed: float) -> void:
	var car := session.vehicle
	var line: Rails.Line = rails.lines[c.line]
	var pose := line.path.pose(c.rail_s, 1, 2.0, world.origin_x, world.origin_z)
	var road := Vector3(c.rx, 0.0, c.rz)
	await _ready_for(c, kind, speed, road)
	car.place(Transform3D(Basis.looking_at(road, Vector3.UP), pose.origin + road * 12.0 + Vector3.UP * 0.7))
	await get_tree().physics_frame
	var left := car.trailer
	car.unhitch()
	car.place(Transform3D(Basis.looking_at(road, Vector3.UP), pose.origin + road * 45.0 + Vector3.UP * 0.7))
	var hits: int = rails.trains.hits
	var deep := 0.0
	for i in 120 * 14:
		await get_tree().physics_frame
		var t := _train(c, kind)
		if t != null and rails.trains.hits == hits:
			t.share = speed / maxf(line.times.pace(kind, 1, line.times.when(kind, 1, clampf(t.at, line.times.from + 1.0, line.times.to - 1.0))), 1.0)
		deep = maxf(deep, _where(c, [left]).x)
	var free := _where(c, [left]).y
	var met: int = rails.trains.hits - hits
	check(met == 1 and deep < IN_THE_TRAIN and free > 0.4 and left.global_transform.basis.y.y > 0.8, "a trailer left on the line, %.0f km/h: hit %d times, at most %.2f m inside the train, %.1f m beside it" % [speed * 3.6, met, deep, free])
	left.join(car)
	await get_tree().physics_frame
