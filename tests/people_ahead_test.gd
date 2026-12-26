extends Node
## Autodrive waits for somebody who walks across the road, and for one who stops in the middle of it, but not for ever. People get
## clear of any car by themselves, so what counts is how fast it is when it goes past them.
##   godot --headless --fixed-fps 60 --path . res://tests/people_ahead_test.tscn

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


## Puts somebody this far ahead of the car's middle. across: they walk over the road; otherwise they stand in the lane.
func _somebody(ahead: float, across: bool) -> Person:
	var v := session.vehicle
	var fwd := -v.global_transform.basis.z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var at := v.global_position + fwd * ahead + side * (2.0 if across else 0.0)
	var to := v.global_position + fwd * ahead - side * 9.0
	var wx := at.x + world.origin_x
	var wz := at.z + world.origin_z
	var p: Person = world.people.somebody(PackedFloat64Array([wx, world.gen.surface_at(wx, wz)[6], wz]), 0.0, true, true)
	if p == null:
		return null
	if across:
		var tx := to.x + world.origin_x
		var tz := to.z + world.origin_z
		world.people.walk(p, PackedFloat64Array([tx, world.gen.surface_at(tx, tz)[6], tz]), 1.3)
	else:
		p.busy = "walk"
		p.due = INF
	return p


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": 0})
	world = session.world
	if Args.has("before"): # to see that the test notices: autodrive that knows of nobody
		session.driver.autodrive.blind_to_people = true
	await _wait(1.0)
	for speed: float in [8.0, 13.9, 20.0]:
		for across: bool in [true, false]:
			await _case(speed, across)
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _case(speed: float, across: bool) -> void:
	var v := session.vehicle
	session.driver.autodrive_on = true
	v.linear_velocity = v.linear_velocity.limit_length(3.0)
	for i in 90 * 60: # on a straight piece of open road, at about the speed asked for
		await get_tree().physics_frame
		var c: RoadCursor = session.driver.autodrive.cursor
		if v.speed > speed + 1.0:
			v.linear_velocity = v.linear_velocity.limit_length(speed)
		if v.speed > speed - 0.5 and c.to_junction() > 200.0 and absf(v.angular_velocity.y) < 0.01:
			break
	var from := v.speed
	var p := _somebody(10.0 + from + from * from / 6.0, across)
	if p == null:
		check(false, "somebody is there")
		return
	var nearest := INF
	var hurt := 0.0 # how fast it was when nearest
	var stood := 0.0
	var on := false
	for i in 60 * 60:
		await get_tree().physics_frame
		var at := p.place()
		var rel := v.global_transform.affine_inverse() * world.to_local_pos(at[0], at[1], at[2])
		var gap := maxf(absf(rel.z) - float(v.spec["length"]) * 0.5, absf(rel.x) - float(v.spec["width"]) * 0.5)
		if gap < nearest and stood < 25.0:
			nearest = gap
			hurt = v.speed
		if v.speed < 0.3:
			stood += 1.0 / 60.0
		if not across and stood > 20.0 and p.alive():
			world.people._drop(p) # gone at last
			break
		if across and stood > 0.0 and v.speed > 3.0 or across and i > 60 * 20 and v.speed > 3.0:
			on = true
			break
	if not across:
		await _wait(6.0)
		on = v.speed > 2.0
	# Past somebody who is out of its way already it may go on, with room between them.
	check(nearest < 15.0 and nearest > 0.7 and hurt < from * (1.1 if across else 0.6), "%.0f km/h, somebody %s: never nearer than %.1f m (then at %.1f m/s), stood %.0f s" % [from * 3.6, "walks across" if across else "stands in the lane", nearest, hurt, stood])
	check(on, "and it goes on afterwards")
	if p.alive() and across:
		world.people._drop(p)
	await _wait(1.0)
