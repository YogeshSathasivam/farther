extends Node
## Knock-over scenery and what the car leaves behind, unattended: drives into a
## road sign in a town, then slides to a stop, and checks the sign fell and marks were laid.
##   godot --headless --fixed-fps 30 --path . res://tests/knock_test.tscn -- [--start=6] [--vehicle=coupe]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 6))})
	var world: World = session.world
	world.sync_loading = true
	var v: Vehicle = session.vehicle
	await _wait(3.0)
	var knock: Knockables = world.knock
	var signs: Array = []
	for it: Dictionary in knock.items:
		if it.has("node") and is_instance_valid(it["node"]) and (it["node"] as Node3D).is_inside_tree():
			signs.append(it["node"])
	check(signs.size() > 0, "there are signs to hit near a town (%d)" % signs.size())
	if signs.is_empty():
		_end()
		return
	var here := v.global_position
	signs.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_to(here) < b.global_position.distance_to(here))
	# The nearest that one can drive at: across a street there may well be a hedge or a wall in front of one.
	var target: Node3D = null
	for s: Node3D in signs:
		if _free_before(s, v):
			target = s
			break
	check(target != null, "one of them has a free run-up")
	if target == null:
		_end()
		return
	var at := target.global_position
	var from_dir := target.global_transform.basis.z.normalized()
	from_dir.y = 0.0
	from_dir = from_dir.normalized()
	session.driver.active = false
	v.global_transform = Transform3D(Basis.looking_at(-from_dir, Vector3.UP), at + from_dir * 16.0 + Vector3(0.0, 0.5, 0.0))
	v.linear_velocity = -from_dir * 16.0
	v.angular_velocity = Vector3.ZERO
	v.reset_physics_interpolation()
	v.in_throttle = 0.4
	var knocks := [0.0]
	v.impact.connect(func(strength: float) -> void: knocks[0] = maxf(knocks[0], strength))
	var before := knock.knocked
	var speed_before := 0.0
	var speed_after := -1.0
	for i in int(2.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if Args.has("verbose"):
			_tell(i, v, at)
		if knock.knocked == before:
			speed_before = v.linear_velocity.length()
		elif speed_after < 0.0:
			speed_after = v.linear_velocity.length()
	check(knock.knocked > before, "driving into a sign knocks it over")
	check(knocks[0] > 0.0, "the knock is felt (strength %.1f)" % knocks[0])
	check(speed_after > speed_before * 0.9, "the car carries on (%.1f km/h just before, %.1f just after)" % [speed_before * 3.6, speed_after * 3.6])
	check(v.global_transform.basis.y.y > 0.8, "the car stays upright")
	if not knock.loose.is_empty():
		var body: RigidBody3D = knock.loose[0][0]
		await _wait(3.0)
		check(is_instance_valid(body) and body.global_position.distance_to(at) > 0.5, "the sign was thrown clear (%.1f m)" % body.global_position.distance_to(at))
		check(is_instance_valid(body) and body.global_position.y > at.y - 1.5, "and came to rest on the ground, not under it (%.1f m from where it stood in height)" % (body.global_position.y - at.y))
		check(is_instance_valid(body) and body.global_transform.basis.y.y < 0.9, "and it lies down")

	# A slide: back on the road, at speed, handbrake on and the wheel turned.
	var road: Transform3D = world.recover(v.global_transform)
	v.global_transform = road
	v.linear_velocity = -road.basis.z * 24.0
	v.angular_velocity = Vector3.ZERO
	v.reset_physics_interpolation()
	var laid: int = session.effects.marks_laid
	v.in_throttle = 0.0
	v.in_handbrake = 1.0
	v.in_brake = 1.0
	v.in_steer = 0.5
	await _wait(3.0)
	check(session.effects.marks_laid > laid + 10, "a locked slide lays skid marks (%d pieces)" % (session.effects.marks_laid - laid))
	await _through(session, "pieces", "fence")
	await _through(session, "bush", "bush")
	_end()


## Where the car is, what stands under its wheels and what its body touches.
func _tell(step: int, v: Vehicle, sign: Vector3) -> void:
	var touches := ""
	var state := PhysicsServer3D.body_get_direct_state(v.get_rid())
	for c in state.get_contact_count():
		var p := state.get_contact_local_position(c)
		touches += " [%s at %.2f m, %.2f high, normal %.1v]" % [str((state.get_contact_collider_object(c) as Node).get_path()).right(60), v.global_position.distance_to(p), p.y - sign.y, state.get_contact_local_normal(c)]
	if step % 10 > 0 and touches == "":
		return
	var wheels := ""
	for w in v.wheel_count:
		var p := v.global_transform * Vector3(v.ray_setup[w * 6], 1.0, v.ray_setup[w * 6 + 2])
		var hit := v.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 4.0, 1 | 4, [v.get_rid()]))
		wheels += " %.2f" % ((hit["position"] as Vector3).y - sign.y) if hit else " -"
	print("    %.2f s, %.1f m to the sign, %.1f km/h, pitch %.0f, ground under the wheels%s%s" % [step / 120.0, Vector2(sign.x - v.global_position.x, sign.z - v.global_position.z).length(), v.linear_velocity.length() * 3.6, rad_to_deg(asin(-v.global_transform.basis.z.y)), wheels, touches])


## Nothing solid in the 18 m that lead up to a sign, over the width of the car, nor in the 15 m behind it.
func _free_before(sign: Node3D, v: Vehicle) -> bool:
	var out := sign.global_transform.basis.z
	out = Vector3(out.x, 0.0, out.z).normalized()
	var space := sign.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(2.3, 1.0, 18.0)
	var behind := BoxShape3D.new()
	behind.size = Vector3(2.3, 1.0, 14.4)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(Basis.looking_at(-out, Vector3.UP), sign.global_position + out * 9.6 + Vector3.UP * 0.8)
	q.exclude = [v.get_rid()]
	if not space.intersect_shape(q, 1).is_empty():
		return false
	q.shape = behind
	q.transform.origin = sign.global_position - out * 7.8 + Vector3.UP * 0.8
	return space.intersect_shape(q, 1).is_empty()


## In farmland: straight through the nearest thing of a kind.
func _through(session: DriveSession, kind: String, what: String) -> void:
	var world: World = session.world
	var v: Vehicle = session.vehicle
	world.options["start"] = 5
	v.place(world.get_spawn())
	for i in 6:
		world.settle()
		await _wait(0.5)
	var here := v.global_position
	var best: Dictionary = {}
	var at := Vector3.INF
	for it: Dictionary in world.knock.items:
		if not it.has(kind) or (kind == "pieces" and (it["pieces"] as Array).size() < 2) or not is_instance_valid(it["mmi"]) or not (it["mmi"] as Node).is_inside_tree():
			continue
		var p: Vector3 = (it["mmi"] as Node3D).global_transform * (it["local"] as Vector3)
		if p.distance_to(here) < at.distance_to(here):
			at = p
			best = it
	check(not best.is_empty(), "there is a %s to drive through" % what)
	if best.is_empty():
		return
	var along: Vector3 = best["half"] if best.has("half") else Vector3.RIGHT
	var dir := Vector3(-along.z, 0.0, along.x).normalized()
	var from := at - dir * 7.0
	from.y = world.gen.height(from.x + world.origin_x, from.z + world.origin_z) + 0.5
	v.place(Transform3D(Basis.looking_at(dir, Vector3.UP), from))
	v.linear_velocity = dir * 15.0
	v.in_handbrake = 0.0
	v.in_brake = 0.0
	v.in_steer = 0.0
	v.in_throttle = 0.4
	if Args.has("verbose"):
		print("    %s at %v, car from %v, %.0f m from the road start, forward %v" % [what, at, from, at.distance_to(here), dir])
	var before := world.knock.knocked
	var most := 0
	var approach := 0.0 # speed on the last step before it broke
	var after := 0.0 # and a tenth of a second later
	var since := 0
	for i in int(1.2 * Engine.physics_ticks_per_second):
		if since == 0:
			approach = v.linear_velocity.length()
		await get_tree().physics_frame
		if world.knock.knocked > before:
			since += 1
			if since == Engine.physics_ticks_per_second / 10:
				after = v.linear_velocity.length()
		if Args.has("verbose") and i % 15 == 0:
			print("    car %v speed %.1f" % [v.global_position, v.linear_velocity.length()])
		most = maxi(most, world.knock.loose.size())
	check(world.knock.knocked > before, "driving into the %s breaks it (%d knocks)" % [what, world.knock.knocked - before])
	if kind == "pieces":
		check(most >= 4, "and its boards fly apart (%d loose pieces)" % most)
	check(after > approach * 0.85 and v.linear_velocity.length() > 5.0, "the car carries on: %.0f km/h before, %.0f after" % [approach * 3.6, after * 3.6])


func _end() -> void:
	print("KNOCK TEST PASSED" if failures == 0 else "KNOCK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
