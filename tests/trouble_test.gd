extends Node
## Everything that can go wrong with a job in hand, for each trade: the tank runs dry (also at a bay), hard knocks, a
## roll-over, far off the way, a storm at night, midnight, settings changed on the way. The job goes on every time,
## nobody gets stuck, and it is paid in the end.
##   godot --headless --fixed-fps 30 --path . res://tests/trouble_test.tscn -- [--only=taxi,truck,lorry,bus,delivery]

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
	for trade in Args.text("only", "taxi,delivery,truck,lorry,bus").replace("+", ",").split(","):
		await _trade(trade)
	session.acts.finish()
	session.queue_free()
	Career.tidy_up()
	print("TROUBLE TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _trade(trade: String) -> void:
	print(trade)
	if session != null:
		session.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	session = DriveSession.new()
	get_tree().root.add_child(session)
	var id: String = {"taxi": "taxi", "delivery": "hatchback", "truck": "truck", "lorry": "lorry", "bus": "bus"}[trade]
	session.start({"scene": "world", "vehicle": id, "seed": int(Args.number("seed", 20261224)), "start": 7, "career": true, "time": 21.0, "weather": "fair"})
	(session.world as World).sync_loading = true
	session.acts.message.connect(func(text: String, _s: float) -> void: said.append(text))
	await _wait(1.5)
	var duty := session.acts.duty
	var v := session.vehicle
	var c := duty.career
	duty.taking = false
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0}
	await _until(func() -> bool: return not duty.board.is_empty() and not duty.searching, 30.0)
	var kind := "truck" if trade == "lorry" else trade
	var pick := {}
	for o: Dictionary in duty.board.get(kind, []):
		if duty.cannot(o) == "" and (pick.is_empty() or o.has("bay_to") and not pick.has("bay_to")):
			pick = o
	if pick.is_empty() or not duty.start(pick):
		check(false, "a job to begin with")
		return
	var job := duty.job
	var ended := [{}]
	duty.job_ended.connect(func(s: Dictionary) -> void: ended[0] = s, CONNECT_ONE_SHOT)
	print("    %s | %s | %.1f km | %s" % [pick["title"], pick["line"], pick["km"], "lent" if duty.lent else "one's own"])
	await _wait(1.0)

	# Dry. The one button calls for help, whatever else is going on.
	await _dry(duty, c, "on the way there")
	if pick.has("bay_from"):
		while duty.job != null and not job.step().get("do", "") in ["dock", "hitch"]:
			job.next()
			await get_tree().physics_frame
		var bay: Dictionary = job.step()["bay"]
		var f := Vector2(sin(float(bay["yaw"])), cos(float(bay["yaw"])))
		await session.take(func() -> Dictionary: return {"x": float(bay["x"]) + f.x * 20.0, "z": float(bay["z"]) + f.y * 20.0, "facing": Vector3(f.x, 0.0, f.y), "lift": 0.4})
		await _until(func() -> bool: return not duty.docking.is_empty(), 6.0)
		await _dry(duty, c, "at the bay")
		check(duty.help.get("id", "") != "" or v.trailer != null, "and the bay goes on after that")
	# On to the drive with everything on board.
	while duty.job != null and not (job.step()["do"] in ["via", "stop"] and job.clock_on):
		if job.step()["do"] == "board" and job.riders.is_empty():
			var r := Rider.new()
			duty.add_child(r)
			r.ride(session.world, 3)
			job.riders.append(r)
		if job.step()["do"] == "hitch":
			await _until(func() -> bool: return duty.waiting_trailer != null, 4.0)
			await duty.hitch_now()
			await _until(func() -> bool: return job.step()["do"] != "hitch", 5.0)
			continue
		if job is BusJob and job.step()["do"] == "call":
			job.clock_on = true
			(job as BusJob).on_board = 5
			(job as BusJob).carried = 5
			job.score.loaded = true
		job.next()
		await get_tree().physics_frame
	check(duty.job == job, "it is on its way: %s" % job.line)
	if duty.job == null:
		return

	if v.trailer != null:
		await _out_of_the_yard(duty, v)

	# Two hard knocks and a roll-over.
	var before := job.score.knocks
	v.impact.emit(5.0)
	await _wait(1.0)
	v.impact.emit(7.0)
	await _wait(0.5)
	check(job.score.knocks > before and duty.job == job, "after two hard knocks it goes on (%.1f)" % job.score.knocks)
	if v.trailer == null:
		var over := v.global_transform
		over.basis = over.basis.rotated(over.basis.z.normalized(), PI * 0.98)
		over.origin.y += 2.2
		v.place(over)
		await _wait(2.0)
	Controls.action.emit("reset")
	await _wait(3.0)
	check(v.global_transform.basis.y.y > 0.95 and duty.job == job, "back on the road and upright (%.2f)" % v.global_transform.basis.y.y)
	check(v.trailer != null if trade == "lorry" and pick.has("trailer") else true, "with everything it had")

	# Far off the way, in a storm in the middle of the night.
	var a: Node = session.world.atmosphere
	a.set("time_hours", 23.98)
	a.set("time_speed", 60.0)
	a.call("set_weather", "storm")
	var here := duty.where()
	var far: Array = duty.link.places.facilities_near(here.x + 3500.0, here.y + 1500.0, 4000.0, ["fuel", "bus_stop", "parking"])
	if not far.is_empty():
		var at: Dictionary = far[0]
		await session.take(func() -> Dictionary: return {"x": at["x"], "z": at["z"], "facing": Vector3.FORWARD, "lift": 0.6, "road": true})
		var there := await _until(func() -> bool: return session.nav.has_route and not session.nav.planning, 20.0)
		check(there and duty.job == job, "from %.1f km away the way is found again: %.1f km" % [duty.where().distance_to(here) / 1000.0, session.nav.remaining / 1000.0])
	await _wait(4.0)
	check(fposmod(float(a.get("time_hours")), 24.0) < 3.0 and duty.job == job, "past midnight, in a storm (%s)" % a.call("clock"))
	a.set("time_speed", 1.0)

	# Settings changed on the way.
	for key: String in ["career/fuel", "career/wear", "career/breaks"]:
		Settings.put(key, false)
	await _wait(0.5)
	check(not v.fuel_used and duty.job == job, "without fuel, wear and breaks it goes on")
	for key: String in ["career/fuel", "career/wear", "career/breaks"]:
		Settings.put(key, true)
	await _wait(0.5)
	check(v.fuel_used and v.fuel > 0.0, "and with them again (%.2f in the tank)" % v.fuel)
	check(duty.next_vehicle() == "", "the vehicle cannot be changed with a job in hand")

	if not duty.lent:
		await _broke(duty, c)
	# To the end, whatever it looks like by now.
	c.owed = 100000
	var money := c.money
	job.driven = job.km * 1000.0
	job.score.metres = job.driven
	for i in 60:
		if duty.job == null:
			break
		if job is BusJob and job.step().get("do", "") == "call":
			(job as BusJob).on_board = 0
		job.next()
		await get_tree().physics_frame
	var s: Dictionary = ended[0]
	check(not s.is_empty() and int(s.get("total", 0)) > 0 and c.money == money + int(s["total"]), "it is paid all the same: %s, %.1f stars, %s" % [s.get("total", 0), s.get("stars", 0.0), s.get("words", [])])
	var back := 0
	for l: Array in s.get("lines", []):
		if String(l[0]).begins_with("Paid back"):
			back = -int(l[1])
	check(back > 0 and c.owed == 100000 - back and absi(back - ceili((int(s.get("total", 0)) + back) * Economy.CREDIT_BACK)) <= 1, "a quarter of it, %d cr, went to what was owed, and the card says so" % back)
	c.owed = 0
	await _wait(2.0)
	var riders := duty.get_children().filter(func(n: Node) -> bool: return n is Rider and not n.is_queued_for_deletion() and (n as Rider).state in [Rider.WAITING, Rider.COMING, Rider.RIDING]).size()
	check(duty.job == null and riders == 0 and v.trailer == null and duty.docking.is_empty() and c.held.is_empty(), "and nothing is left over")
	var odd := said.filter(func(t: String) -> bool: return t.contains("%") and not t.contains("% ") and not t.ends_with("%") or t.contains("<null>") or t.contains("{") or t.contains("  "))
	check(odd.is_empty(), "%d things were said, all of them in order %s" % [said.size(), odd])
	said.clear()


## Without a credit in the purse: help and enough to go on with all the same, to be paid later.
func _broke(duty: Duty, c: Career) -> void:
	var v := duty.vehicle
	var had := c.money
	c.money = 0
	c.owed = 0
	v.fuel = 0.0
	await _wait(0.4)
	duty.use()
	await _wait(6.7)
	check(v.fuel > 0.25 and c.money == 0 and c.owed == Economy.HELP_PRICE, "without money help comes too: %d cr to pay later" % c.owed)
	v.fuel = 0.05
	duty._start_filling()
	var n := 0
	while duty.filling and n < 3000:
		duty._fill()
		n += 1
	check(absf(v.fuel - Economy.CREDIT_FUEL) < 0.03 and c.money == 0 and c.owed > Economy.HELP_PRICE, "and a tank %d%% full, %d cr owed now" % [roundi(v.fuel * 100.0), c.owed])
	c.owed = Economy.CREDIT_MOST
	v.fuel = 0.0
	await _wait(0.4)
	duty.use()
	await _wait(6.7)
	check(v.fuel > 0.25 and c.owed == Economy.CREDIT_MOST, "beyond the limit it is on the house")
	c.owed = 0
	c.money = had
	said.clear()


## With a trailer just hitched by hand, autodrive can be switched on in the yard, and finds its way out by the gate.
func _out_of_the_yard(duty: Duty, v: Vehicle) -> void:
	var yard := duty.link.yard_at(duty.where().x, duty.where().y, 0.0)
	check(not yard.is_empty(), "the lorry stands in a yard with its trailer")
	await _wait(1.5)
	session.driver.set_autodrive(true)
	check(session.driver.autodrive_on, "autodrive can be switched on there")
	var hits := [0]
	var count := func(_strength: float) -> void: hits[0] += 1
	v.impact.connect(count)
	var out := await _until(func() -> bool: return duty.link.yard_at(duty.where().x, duty.where().y, 12.0).is_empty(), 150.0)
	check(out and hits[0] == 0, "and it drives out of %s, with %d knocks" % [yard.get("name", ""), hits[0]])
	v.impact.disconnect(count)
	session.driver.set_autodrive(false)


func _dry(duty: Duty, c: Career, where: String) -> void:
	var v := duty.vehicle
	var money := c.money
	v.fuel = 0.0
	await _wait(0.4)
	var words := duty.button_words()
	duty.use()
	await _wait(0.2)
	var coming := duty.stranded > 0.0
	duty.use() # pressing again changes nothing
	await _wait(6.5)
	var due := 0 if duty.lent or money < Economy.HELP_PRICE else Economy.HELP_PRICE
	check(String(words[0]).begins_with("Call for help") and coming and v.fuel > 0.25 and money - c.money == due and duty.job != null, "dry %s: help came, for %d cr, and the job goes on" % [where, money - c.money])
