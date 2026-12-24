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
	var target: Node3D = signs[0]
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
	_end()


func _end() -> void:
	print("KNOCK TEST PASSED" if failures == 0 else "KNOCK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
