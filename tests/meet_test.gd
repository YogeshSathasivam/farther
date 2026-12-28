extends Node
## Autodrive and one vehicle of the traffic meet at a junction without lights: from every road, by every way out, a
## little sooner or later each time. --at=x,z on a road that leads to it, --id=suv, --vehicle=coupe, --mine=0 (one road)

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": 7})
	var world: World = session.world
	world.sync_loading = true
	session.driver.autodrive_on = true
	var v: Vehicle = session.vehicle
	var auto: Autodrive = session.driver.autodrive
	var traffic: Traffic = world.traffic
	if world.people != null:
		auto.blind_to_people = true
	var where := Args.text("at", "-1802,1").split_floats(",")
	var hit := [0.0]
	v.impact.connect(func(dv: float) -> void: hit[0] = maxf(hit[0], dv))
	v.place(world.teleport(where[0], where[1], Vector3.FORWARD))
	for i in 60:
		await get_tree().physics_frame
	var near := world.gen.nearest_road(where[0], where[1], 60.0)
	var probe := RoadCursor.new()
	probe.roads = world.roads
	probe.key = near["key"]
	probe.forward = Args.number("forward", 1) > 0.5
	var node := probe.junction_ahead()
	var arms: Array = world.roads.roads_at(node)
	print("  junction %s with %s" % [node, arms])
	var id := Args.text("id", "suv")
	var met := 0
	var touched := 0
	for mine: Array in arms:
		if Args.has("mine") and arms.find(mine) != int(Args.number("mine", 0)):
			continue
		for theirs: Array in arms:
			for out: Array in arms:
				if theirs[0] == mine[0] or out[0] == theirs[0]:
					continue
				for my_out: Array in arms:
					if my_out[0] == mine[0]:
						continue
					for step in int(Args.number("steps", 5)):
						if Args.has("case") and Args.text("case") != "%d,%d,%d,%d" % [arms.find(my_out), arms.find(theirs), arms.find(out), step]:
							continue
						var bad := await _meet(world, session, node, mine, my_out, theirs, out, 14.0 + step * float(Args.number("by", 11.0)), id, hit)
						met += 1 if bad != 2 else 0
						touched += 1 if bad == 1 else 0
	print("met %d times, %d of them badly" % [met, touched])
	print("MEET TEST %s" % ("PASSED" if touched == 0 and met > 0 else "FAILED"))
	get_tree().quit(0 if touched == 0 and met > 0 else 1)


## Someone on the way to the junction from this road, so many metres before it.
func _coming(world: World, arm: Array, back: float) -> RoadCursor:
	var c := RoadCursor.new()
	c.roads = world.roads
	c.key = arm[0]
	c.forward = not bool(arm[1])
	var at := maxf(c.length() - back, 4.0)
	c.set_along(at if c.forward else c.length() - at)
	return c


## 0 went well, 1 touched, 2 never met.
func _meet(world: World, session: DriveSession, node: Vector3i, mine: Array, my_out: Array, theirs: Array, out: Array, back: float, id: String, hit: Array) -> int:
	var v: Vehicle = session.vehicle
	var auto: Autodrive = session.driver.autodrive
	var traffic: Traffic = world.traffic
	var c := _coming(world, mine, 60.0)
	auto.cursor.plan = {node: [my_out[0], bool(my_out[1])]}
	var p := c.lane_point(c.lane_offset())
	v.place(world.teleport(p.x + world.origin_x, p.z + world.origin_z, c.tangent(), 0.0))
	for i in 10:
		await get_tree().physics_frame
	auto.cursor.plan = {node: [my_out[0], bool(my_out[1])]}
	v.linear_velocity = -v.global_transform.basis.z * 9.0
	hit[0] = 0.0
	var car := TrafficCar.new()
	car.setup(traffic, id, Color.WHITE, true)
	car.cursor = _coming(world, theirs, back)
	car.cursor.plan = {node: [out[0], bool(out[1])]}
	car.temporary = false
	car.lane = car._lane()
	car.lane_home = car.lane
	traffic.add_child(car)
	traffic.cars.append(car)
	traffic._look_ahead(car)
	car.speed = 7.0
	car.snap()
	var log: Array[String] = []
	var closest := INF
	for i in 14 * 120:
		await get_tree().physics_frame
		if not is_instance_valid(car) or not traffic.cars.has(car):
			break
		var d := car.global_position.distance_to(v.global_position)
		closest = minf(closest, d)
		if d > 12.0:
			hit[0] = 0.0 # it has only just been put on the road, or ran over something
		if i % 24 == 0:
			var rel := v.global_transform.affine_inverse() * car.global_position
			log.append("      %.1f s: mine %.0f km/h of %.0f, %.0f m before it; its %.0f km/h, %.0f m before it, waiting %s, lock %s; it is %.1f ahead, %.1f right, facing %.2f; crossed %s, obstacle %s" % [i / 120.0, v.speed_kmh(), auto.target_speed * 3.6, auto.cursor.to_junction() if auto.cursor.key == mine[0] else -1.0, car.speed * 3.6, car.cursor.to_junction() if car.cursor.key == theirs[0] else -1.0, car.waiting, car.has_lock, -rel.z, rel.x, car.heading.dot(-v.global_transform.basis.z), traffic._crossed(node, auto.cursor) if auto.cursor.key == mine[0] else false, traffic.obstacle_for(v)])
		if hit[0] > 1.0:
			break
		if auto.cursor.key != mine[0] and car.cursor.key != theirs[0] and d > 25.0:
			break
	if hit[0] > 1.0:
		print("  BAD  from %s to %s, it from %s to %s, %.0f m before: knock %.1f" % [mine[0], my_out[0], theirs[0], out[0], back, hit[0]])
		print("\n".join(log.slice(-40 if Args.has("case") else -22)))
	if is_instance_valid(car) and traffic.cars.has(car):
		traffic.remove(car)
	return 1 if hit[0] > 1.0 else (0 if closest < 15.0 else 2)
