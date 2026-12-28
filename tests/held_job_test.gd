extends Node
## A job in hand over a break: each trade is begun, brought on its way, left by ending the drive, and gone on with in a
## new drive that knows only the file. Also: another vehicle, places that are gone, and files that make no sense.
##   godot --headless --fixed-fps 30 --path . res://tests/held_job_test.tscn -- [--only=taxi,lorry]

const Pace := preload("res://tests/pace.gd")
var failures := 0
var session: DriveSession
var said: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _begin(vehicle: String, at: Dictionary = {}) -> void:
	await _end()
	said.clear()
	session = DriveSession.new()
	get_tree().root.add_child(session)
	var o := {"scene": "world", "vehicle": vehicle, "seed": 20261224, "start": 7, "career": true}
	if not at.is_empty():
		o["at"] = at
	session.start(o)
	(session.world as World).sync_loading = true
	session.acts.message.connect(func(text: String, _s: float) -> void: said.append(text))
	await _wait(1.5)
	session.acts.duty.taking = false


## As leaving the drive does it: everything goes on file, and nothing of it stays in memory.
func _end() -> void:
	if session != null:
		session.acts.finish()
		session.queue_free()
		session = null
		await get_tree().process_frame
		await get_tree().process_frame
		Career.let_go()


func _until(done: Callable, seconds: float) -> bool:
	for i in int(seconds * Engine.physics_ticks_per_second):
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()


func _run() -> void:
	Traffic.apply_preset("empty")
	var c := Career.me()
	for l: String in Economy.LICENCES:
		if not c.has_licence(l):
			c.licences.append(l)
	c.xp = Economy.xp_for(5)
	c.home_seed = 0
	c._dirty = true
	c.save(true)
	for trade in Args.text("only", "taxi,delivery,truck,lorry,bus,rest").replace("+", ",").split(","):
		if trade == "rest":
			await _gone()
			await _at_once()
			_everywhere()
			_nonsense()
		else:
			await _trade(trade)
	await _end()
	Career.tidy_up()
	print("HELD JOB TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Takes an offer and brings it to the way with the load on board, without driving there.
func _on_the_way(trade: String) -> bool:
	var duty := session.acts.duty
	var kind := "truck" if trade == "lorry" else trade
	await _until(func() -> bool: return not duty.board.is_empty() and not duty.searching, 30.0)
	var pick := {}
	for o: Dictionary in duty.board.get(kind, []):
		if pick.is_empty() and duty.cannot(o) == "":
			pick = o
	if pick.is_empty() or not duty.start(pick):
		check(false, "%s: a job to begin with" % trade)
		return false
	var job := duty.job
	for i in 12:
		var s := job.step()
		if s["do"] in ["via", "stop"] and job.clock_on:
			break
		if s["do"] == "hitch":
			await _until(func() -> bool: return duty.waiting_trailer != null, 3.0)
			await duty.hitch_now()
			await _until(func() -> bool: return job.step().get("do", "") != "hitch", 5.0)
			continue
		if s["do"] == "board":
			for n in int(pick.get("people", 1)):
				var r := Rider.new()
				duty.add_child(r)
				r.ride(session.world, n)
				job.riders.append(r)
		if trade == "bus" and s["do"] == "call":
			job.clock_on = true
			(job as BusJob).on_board = 9
			(job as BusJob).carried = 9
			job.steps[job.at]["gap"] = 0.3
			(job as BusJob)._gaps.append(0.3)
			job.score.loaded = true
		job.next()
	return true


func _trade(trade: String) -> void:
	print(trade)
	var id: String = {"taxi": "taxi", "delivery": "hatchback", "truck": "truck", "lorry": "lorry", "bus": "bus"}[trade]
	await _begin(id)
	if not await _on_the_way(trade):
		return
	var job := session.acts.duty.job
	job.time = 125.0
	job.driven = 640.0
	job.score.knocks = 2.5
	job.score.speeding = 1
	job.score.rough = 0.4
	await _wait(5.0)
	var was := {"title": job.title, "at": job.at, "pay": job.pay, "riders": job.riders.size(), "km": job.km, "line": job.line, "trailer": session.vehicle.trailer != null, "steps": job.steps.size()}
	var rating := Career.me().rating(job.trade)
	await _end()
	var c := Career.me()
	check(not HeldJob.about(c.held).is_empty() and c.held["title"] == was["title"], "the job is on file (%d bytes): %s" % [JSON.stringify(c.held).length(), HeldJob.about(c.held)])
	check(c.home_seed == 20261224, "the next drive is in the same world (%d)" % c.home_seed)
	await _begin(id, c.at)
	var duty := session.acts.duty
	await _until(func() -> bool: return duty.job != null, 20.0)
	job = duty.job
	check(job != null and job.title == was["title"] and job.at == was["at"] and job.steps.size() == was["steps"], "it goes on at the same step: %s" % (job.line if job != null else str(said)))
	if job == null:
		return
	check(job.time >= 124.0 and job.time < 150.0 and job.driven >= 639.0 and absf(job.score.knocks - 2.5) < 0.6 and job.score.speeding == 1 and job.clock_on and job.score.loaded, "with the time, the way driven and the faults: %.0f s, %.0f m, knocks %.1f, over the limit %d" % [job.time, job.driven, job.score.knocks, job.score.speeding])
	check(job.pay >= int(was["pay"]) and job.riders.size() == was["riders"] and (session.vehicle.trailer != null) == was["trailer"], "the pay (%d), who rides along (%d) and the trailer (%s)" % [job.pay, job.riders.size(), session.vehicle.trailer != null])
	if job is BusJob:
		check((job as BusJob).on_board == 9 and (job as BusJob).carried == 9, "and the passengers: %d" % (job as BusJob).on_board)
	check(is_equal_approx(Career.me().rating(job.trade), rating), "the break costs nothing")
	check(await _until(func() -> bool: return session.nav.has_route, 15.0), "the way is found again: %.1f km" % (session.nav.remaining / 1000.0))
	await _wait(2.0)
	check(session.vehicle.global_transform.basis.y.y > 0.97 and session.vehicle.linear_velocity.length() < 3.0, "the vehicle stands well")
	# To the end, from here.
	var ended := [{}]
	duty.job_ended.connect(func(s: Dictionary) -> void: ended[0] = s)
	job.driven = job.km * 1000.0
	for i in 40:
		if duty.job == null:
			break
		if job.step()["do"] == "leave":
			await _until(func() -> bool: return duty.job == null or job.step().get("do", "") != "leave", 20.0)
		elif job.step()["do"] == "unhitch":
			duty.unhitch()
			await _until(func() -> bool: return duty.job == null, 5.0)
		else:
			job.next()
	check(not (ended[0] as Dictionary).is_empty() and int(ended[0]["total"]) > 0, "and it is paid: %s" % ended[0].get("total", "nothing"))
	check(Career.me().held.is_empty(), "nothing is left on file of it")


## Another vehicle, or places that a new version of the world no longer has: somebody else does it, at no cost.
func _gone() -> void:
	print("places that are gone")
	for how: String in ["vehicle", "road"]:
		await _begin("hatchback")
		if not await _on_the_way("delivery"):
			return
		await _wait(1.0)
		var rating := Career.me().rating("delivery")
		await _end()
		var c := Career.me()
		if how == "road":
			var o := HeldJob.offer_of(c.held)
			o["drops"][0]["road"] = Vector3i(2, 0, 99999)
			c.held["offer"] = JSON.from_native(o)
		await _begin("taxi" if how == "vehicle" else "hatchback", c.at)
		c = Career.me()
		await _until(func() -> bool: return c.held.is_empty(), 20.0)
		var word := said.filter(func(t: String) -> bool: return "colleague" in t)
		check(session.acts.duty.job == null and c.held.is_empty() and is_equal_approx(c.rating("delivery"), rating) and word.size() == 1, "%s: %s" % [how, word])


## Every place that a job can lead to is found again from what the file keeps of it, near and far, also where a town
## reaches over the edge of its cell of the world. The same for every yard one can stand in, and its bays.
func _everywhere() -> void:
	var link: WorldLink = session.acts.duty.link
	var kinds := ["cafe", "services", "station", "hospital", "depot", "bus_depot", "bus_stop", "parking", "taxi_rank", "fuel"]
	var seen := {}
	var bad: Array[String] = []
	var yards := 0
	var over := 0
	for from: Vector2 in [Vector2(1069.0, 1589.0), Vector2(-16000.0, 9000.0), Vector2(24000.0, -21000.0)]:
		for s: Dictionary in link.facility_spots(from.x, from.y, 9000.0, kinds):
			if seen.has(s["id"]):
				continue
			seen[s["id"]] = true
			var kept: Dictionary = JSON.to_native(JSON.parse_string(JSON.stringify(JSON.from_native(s))))
			if Vector2i(int(floor(float(s["x"]) / Places.CELL)), int(floor(float(s["z"]) / Places.CELL))) != Vector2i(s["id"].x, s["id"].y):
				over += 1
			if not HeldJob._spot_there(kept, link):
				bad.append("%s %s" % [s["name"], s["id"]])
			if s["kind"] == "depot":
				yards += 1
				var f := link.places.facility(s["id"])
				link.know_yards(float(f["x"]), float(f["z"])) # far from the vehicle nobody has looked yet
				if link.yard_at(float(f["x"]), float(f["z"])).get("id") != s["id"]:
					bad.append("the yard of %s %s" % [s["name"], s["id"]])
				for b: Dictionary in f.get("bays", []):
					if not HeldJob._bay_there(JSON.to_native(JSON.parse_string(JSON.stringify(JSON.from_native(b)))), link):
						bad.append("a bay of %s %s" % [s["name"], s["id"]])
						break
	check(seen.size() > 300 and over > 10 and yards > 5 and bad.is_empty(), "%d places, %d of them over an edge, and %d yards are found again: %d missing %s" % [seen.size(), over, yards, bad.size(), bad.slice(0, 6)])


## Asking for a yard far away, of which nothing is known, never holds up the drive: the answer comes a moment later.
func _at_once() -> void:
	var link: WorldLink = session.acts.duty.link
	var yard := {}
	var worst := 0.0
	var asked := 0
	for k in 8:
		var at := Vector2(150000.0 + k * 7000.0, -120000.0)
		if link.yards_known(at.x, at.y):
			continue
		var t := Time.get_ticks_usec()
		link.yard_at(at.x, at.y)
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		asked += 1
	check(asked > 5 and worst < 5.0 * Pace.of_machine(), "%d questions about yards in places not known are answered at once: %.2f ms at the most" % [asked, worst])
	# And one that is there is found as soon as the thread is done.
	for n in range(4, 30):
		var other := WorldLink.new(link.gen) # knows nothing of what this one does, and may wait
		for f: Dictionary in other.places.facilities_near(n * 30000.0, 90000.0, 6000.0, ["depot"]):
			if not link.yards_known(float(f["x"]), float(f["z"])):
				yard = f
				break
		if not yard.is_empty():
			break
	if yard.is_empty():
		check(false, "there is a yard far away to try this with")
		return
	var x := float(yard["x"])
	var z := float(yard["z"])
	var first := link.yard_at(x, z).is_empty()
	var found := false
	var since := Time.get_ticks_msec() # by the clock on the wall, which the thread goes by
	while not found and Time.get_ticks_msec() - since < 60000:
		await get_tree().physics_frame
		found = link.yard_at(x, z).get("id") == yard["id"]
	check(first and found, "a yard far away is not known at first, and found a moment later")


## Whatever stands in the file, the career opens.
func _nonsense() -> void:
	print("files that make no sense")
	var c := Career.new()
	for held: Variant in [7, "job", [], {}, {"v": 1}, {"v": 99, "title": "a", "line": "b", "vehicle": "taxi", "offer": {}}, {"v": 1, "title": "a", "line": "b", "vehicle": "taxi", "offer": {"trade": "taxi"}, "job": {}, "score": []}, {"v": 1, "title": 3, "line": "b", "vehicle": "taxi", "offer": JSON.from_native({"trade": "taxi"}), "job": {}, "score": {}}]:
		var d := c._give()
		d["held"] = held
		c._take(d)
		if not c.held.is_empty():
			check(false, "taken for a job: %s" % str(held))
	check(true, "none of them is taken for a job")
	var old := c._give()
	old.erase("held")
	old["money"] = 4321
	c._take(old)
	check(c.money == 4321 and c.held.is_empty(), "a file from before there were held jobs opens as it was")
