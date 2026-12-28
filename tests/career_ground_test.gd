extends "res://tests/ground_test.gd"
## The career's own jumps, looked at like all others when the dark lifts: a job that wants another vehicle, a truck put
## into its bay, a lorry put in front of its trailer, and a job in hand from last time.
##   tools/godot_run.sh 170 --windowed --resolution 1280x720 res://tests/career_ground_test.tscn


func _until(done: Callable, seconds: float) -> bool:
	var from := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - from < seconds * 1000.0:
		await get_tree().process_frame
	return done.call()


func _drive(opts: Dictionary) -> void:
	main.begin_drive(opts)
	await _until(func() -> bool: return main.session != null and main.loading == null, 90.0)


func _offer(duty: Duty, trade: String, trailer: bool) -> Dictionary:
	for o: Dictionary in duty.board.get(trade, []):
		if (o["kind"] in ["trailer", "trailer_cold", "heavy", "haul"]) == trailer:
			return o
	return {}


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	main.heedless = true
	add_child(main)
	await _until(func() -> bool: return main.menu != null, 30.0)
	var c := Career.me()
	for l: String in Economy.LICENCES:
		if not c.has_licence(l):
			c.licences.append(l)
	c.xp = Economy.xp_for(5)
	c.home_seed = 20261224
	c.save(true)
	await _drive({"scene": "world", "vehicle": "taxi", "career": true, "seed": 20261224, "start": 7})
	var s: DriveSession = main.session
	var duty := s.acts.duty
	duty.taking = false
	await _until(func() -> bool: return not duty.board.is_empty() and not duty.searching, 40.0)
	for id: String in ["truck", "lorry"]:
		var offer := _offer(duty, "truck", id == "lorry")
		if offer.is_empty():
			print("        no job for the %s here" % id)
			continue
		if duty.job != null:
			duty.cancel()
			await _until(func() -> bool: return duty.job == null and duty.result.is_empty(), 12.0)
		_way = "a job that wants the %s" % id
		var before := _lifts
		duty.begin_with(id, offer)
		await _settled(s)
		check(await _until(func() -> bool: return duty.job != null, 10.0) and s.vehicle.spec_id == id and _lifts == before + 1, "%s: it has begun, after one moment of black" % _way)
		if duty.job == null:
			continue
		# To the yard as if it had been driven there, then the helper.
		_way = "the yard, with the %s" % id
		var from: Dictionary = offer["from"]
		s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, Vector3(from["x"], 0.0, from["z"])), Vector3.FORWARD, 400.0))
		await _settled(s)
		var there := _step_of(duty.job, "hitch" if id == "lorry" else "dock")
		if there < 1:
			check(false, "%s: there is something to be done there" % _way)
			duty.cancel()
			continue
		if duty.job.at != there: # it may have noticed by itself that it is there
			duty.job.at = there - 1
			duty.job.next()
		_way = "the helper, with the %s" % id
		await _until(func() -> bool: return id != "lorry" or duty.waiting_trailer != null, 10.0)
		before = _lifts
		duty.job.park_for_me()
		await _settled(s)
		await _until(func() -> bool: return not duty.moving, 5.0)
		check(_lifts == before + 1, "%s: one moment of black" % _way)
		check(s.vehicle.global_transform.basis.y.y > 0.97 and s.vehicle.linear_velocity.length() < 2.0, "%s: it stands well" % _way)
		if id == "lorry":
			check(s.vehicle.trailer != null, "the trailer is on")
	# Left in the middle of a job, and gone on with.
	_way = "a job from last time"
	var title: String = duty.job.title if duty.job != null else ""
	main.show_menu()
	await _until(func() -> bool: return main.session == null and main.menu != null, 30.0)
	c = Career.me()
	if title != "" and not c.held.is_empty():
		await _drive({"scene": "world", "vehicle": c.held["vehicle"], "career": true, "seed": 20261224, "at": c.at})
		duty = main.session.acts.duty
		check(await _until(func() -> bool: return duty.job != null, 20.0) and duty.job.title == title, "it goes on: %s" % title)
	else:
		check(false, "a job is on file")
	print("career ground test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	_stop = true
	Career.tidy_up()
	main.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if failures > 0 else 0)


func _step_of(job: Job, what: String) -> int:
	for i in job.steps.size():
		if job.steps[i]["do"] == what:
			return i
	return -1
