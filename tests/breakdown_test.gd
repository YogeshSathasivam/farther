extends Node
## Whatever has broken down at the side of a country road, those behind it get past, one after the other. And nothing
## breaks down where they could not: near a junction, or near another that stands on the other side.
##   godot --headless --fixed-fps 30 --path . res://tests/breakdown_test.tscn [-- --verbose]

const SEED := 20261224
const SPOTS := [Vector2(3553, 192), Vector2(3801, 644), Vector2(2762, 1295), Vector2(2340, -1087)]

var failures := 0
var session: DriveSession
var world: World


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _add(id: String, c: RoadCursor) -> TrafficCar:
	var t := world.traffic
	var car := TrafficCar.new()
	car.setup(t, id, Color.GRAY, true)
	car.temporary = false
	car.cursor = c
	c.long = car.trailer != null or car.length > 8.0
	car.cruise = 0.9
	car.headway = 1.3
	car.push = 1.8
	car.ease = 2.8
	var lane := car._lane()
	car.lane = lane
	car.lane_home = lane
	car.lane_target = lane
	t.add_child(car)
	t.cars.append(car)
	return car


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": SEED, "start": 0})
	world = session.world
	world.sync_loading = true
	await _wait(1.0)
	for spot: Vector2 in SPOTS:
		for broken: String in ["truck", "suv"]:
			await _case(spot, broken)
	await _where()
	await _both(SPOTS[1], 440.0)
	print("BREAKDOWN TEST PASSED" if failures == 0 else "BREAKDOWN TEST FAILED (%d)" % failures)
	get_tree().quit(mini(failures, 1))


func _case(spot: Vector2, broken: String) -> void:
	for c: TrafficCar in world.traffic.cars.duplicate():
		world.traffic.cars.erase(c)
		c.queue_free()
	var xf: Transform3D = world.teleport(spot.x, spot.y)
	session.spawn_vehicle(session.vehicle.spec_id, xf)
	await _wait(1.0)
	var c := RoadCursor.new()
	c.roads = world.roads
	if not c.seat(xf.origin, -xf.basis.z):
		check(false, "a road at %s" % spot)
		return
	# The player is out of it: well off the road.
	var off := xf
	off.origin += xf.basis.x * 45.0
	off.origin.y = world.ground_at(off.origin) + 1.0
	session.vehicle.freeze = true
	session.vehicle.global_position = off.origin
	var stands := _break_down(broken, c)
	var line: Array[TrafficCar] = []
	for i in 4:
		var b := c.copy()
		b.set_along(c.along() + (45.0 + 16.0 * i) * (-1.0 if c.forward else 1.0))
		var car := _add(["hatchback", "suv", "pickup", "coupe"][i], b)
		car.snap()
		line.append(car)
	var d := c.data()
	print("%s, a %s on road %s: half %.1f m, lanes %d, lane at %.1f, median %.1f, one way %s, %.0f m to the junction" % [spot, broken, c.key, c.half_width(), c.lanes(), c.lane_offset(), float(d["median"]), d["one_way"], c.to_junction()])
	var t := 0.0
	var past := 0
	while t < 90.0 and past < line.size():
		await _wait(0.5)
		t += 0.5
		past = 0
		for car in line:
			if not is_instance_valid(car) or not world.traffic.cars.has(car):
				past += 1
				continue
			past += int((car.global_position - stands.global_position).dot(stands.heading) > 10.0 or car.cursor.key != c.key)
		if Args.has("verbose") and int(t * 2) % 20 == 0:
			for car in line:
				if is_instance_valid(car):
					print("      t=%d %s: %.1f km/h, lane %.1f to %.1f, gap %.1f to %s, stop %.1f, stood %.1f, passing %s, waiting %s, hold %s, other side clear %s, blocker %s" % [int(t), car.spec["name"], car.speed * 3.6, car.lane, car.lane_target, car.lead_gap, "it" if car.lead == stands else str(car.lead != null), car.stop_gap, car.stopped_for, car.passing, car.waiting, car.hold_lane, world.traffic._lane_clear(car, -car.lane_home, 210.0), world.traffic._is_blocker(car.lead)])
	check(past == line.size(), "%d of %d got past in %d s" % [past, line.size(), int(t)])
	check(stands.state == TrafficCar.State.PARKED and line.all(func(o: Variant) -> bool: return not is_instance_valid(o) or (o as TrafficCar).state == TrafficCar.State.DRIVING), "and nobody touched anybody")


## Where a vehicle may break down, along a whole road, with one that stands there already and without.
func _where() -> void:
	print("where a vehicle may break down")
	for car: TrafficCar in world.traffic.cars.duplicate():
		world.traffic.cars.erase(car)
		car.queue_free()
	var xf: Transform3D = world.teleport(SPOTS[1].x, SPOTS[1].y)
	session.spawn_vehicle(session.vehicle.spec_id, xf)
	await _wait(1.0)
	var c := RoadCursor.new()
	c.roads = world.roads
	c.seat(xf.origin, -xf.basis.z)
	var here := c.along()
	var free := 0
	var bad := 0
	for again in 2:
		if again == 1:
			_break_down("truck", c)
		var stands := c.lane_point(0.0)
		free = 0
		for forward: bool in [true, false]:
			for m in range(5, int(c.length()) - 5, 10):
				var at := c.copy()
				at.forward = forward
				at.set_along(m)
				if world.traffic.may_break_down(at):
					free += 1
					bad += int(m < 140 or m > c.length() - 140.0 or again == 1 and at.point().distance_to(stands) < 400.0)
		check(free > 0 and bad == 0, "%s: %d places of %d, none near a junction%s" % ["with one at %.0f m" % here if again == 1 else "on an empty road of %.0f m" % c.length(), free, 2 * int((c.length() - 10.0) / 10.0), " or near it" if again == 1 else ""])


func _both(spot: Vector2, apart: float) -> void:
	for c: TrafficCar in world.traffic.cars.duplicate():
		world.traffic.cars.erase(c)
		c.queue_free()
	var xf: Transform3D = world.teleport(spot.x, spot.y)
	session.spawn_vehicle(session.vehicle.spec_id, xf)
	await _wait(1.0)
	var a := RoadCursor.new()
	a.roads = world.roads
	a.seat(xf.origin, -xf.basis.z)
	session.vehicle.freeze = true
	session.vehicle.global_position += xf.basis.x * 45.0 + Vector3.UP * 20.0
	var b := a.copy()
	b.advance(apart)
	b.forward = not a.forward
	var line: Array[TrafficCar] = []
	var broken: Array[TrafficCar] = []
	for c: RoadCursor in [a, b]:
		broken.append(_break_down("truck", c))
		for i in 3:
			var back := c.copy()
			back.set_along(c.along() + (45.0 + 16.0 * i) * (-1.0 if c.forward else 1.0))
			var car := _add(["hatchback", "suv", "pickup"][i], back)
			car.snap()
			line.append(car)
	print("one on each side, %.0f m apart" % apart)
	var t := 0.0
	var past := 0
	while t < 150.0 and past < line.size():
		await _wait(0.5)
		t += 0.5
		past = 0
		for i in line.size():
			var car: Variant = line[i]
			if not is_instance_valid(car) or not world.traffic.cars.has(car) or (car as TrafficCar).cursor.key != a.key:
				past += 1
				continue
			var by := broken[i / 3]
			past += int((car.global_position - by.global_position).dot(by.heading) > 10.0)
		if Args.has("verbose") and int(t * 2) % 40 == 0:
			for car: Variant in line:
				if is_instance_valid(car):
					print("      t=%d %s: %.1f km/h, lane %.1f to %.1f, gap %.1f to %s, stood %.1f, passing %s, other side clear %s" % [int(t), car.spec["name"], car.speed * 3.6, car.lane, car.lane_target, car.lead_gap, "it" if broken.has(car.lead) else str(car.lead != null), car.stopped_for, car.passing, world.traffic._lane_clear(car, -car.lane_home, 210.0)])
	check(past == line.size(), "%d of %d got past in %d s" % [past, line.size(), int(t)])
	check(line.all(func(o: Variant) -> bool: return not is_instance_valid(o) or (o as TrafficCar).state == TrafficCar.State.DRIVING), "and nobody touched anybody")


func _break_down(id: String, c: RoadCursor) -> TrafficCar:
	var origin := Vector3(world.origin_x, 0.0, world.origin_z)
	var q := c.lane_point(RoadCursor.side * (c.half_width() + 0.7))
	q.y = float(world.gen.surface_at(q.x + world.origin_x, q.z + world.origin_z)[6])
	var stands := _add(id, c)
	stands.park(q + origin, Basis.looking_at(c.tangent(), Vector3.UP), origin, true)
	stands.hazard = true
	return stands
