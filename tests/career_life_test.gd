extends Node
## What the career has besides the jobs: service, breaks, the prices at the pumps, questions on the way, and the
## switches in the settings that leave each of them out.
##   godot --headless --fixed-fps 30 --path . res://tests/career_life_test.tscn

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


func _heard(part: String) -> bool:
	for s in said:
		if s.contains(part):
			return true
	return false


func _run() -> void:
	Traffic.apply_preset("empty")
	var c := Career.me()
	c.licences.append("taxi")
	c.vehicles["taxi"] = Career._new_vehicle(false)
	c.home_seed = 20261224
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "taxi", "seed": 20261224, "start": 7, "career": true})
	(session.world as World).sync_loading = true
	session.acts.message.connect(func(text: String, _s: float) -> void: said.append(text))
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0}
	await _wait(1.5)
	var duty := session.acts.duty
	duty.taking = false
	_service(c, duty)
	await _breaks(duty)
	_prices()
	await _switches(c, duty)
	await _questions(duty)
	Controls.script_input = {}
	session.queue_free()
	await get_tree().process_frame
	Career.tidy_up()
	print("CAREER LIFE TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _service(c: Career, duty: Duty) -> void:
	print("service")
	check(c.wear("taxi") < 0.01, "a new taxi wants nothing")
	c.drove("taxi", Economy.SERVICE_KM * 1000.0)
	check(absf(c.wear("taxi") - 1.0) < 0.02, "after %d km a service is due" % int(Economy.SERVICE_KM))
	duty._keep_well(0.0)
	check(_heard("service"), "which is said")
	said.clear()
	duty._keep_well(0.0)
	check(not _heard("service"), "once")
	var price := Economy.service_price("taxi", c.wear("taxi"))
	check(price >= 20 and price < Economy.vehicle_price("taxi") * 0.02, "it costs %s" % Economy.money(price))
	var money := c.money
	c.service("taxi")
	check(c.money == money - price and c.wear("taxi") == 0.0, "and then it is as good as new")
	c.money = 0
	c.drove("taxi", 1.0e8)
	check(c.wear("taxi") < 1.4, "a long overdue one is no worse")
	c.service("taxi")
	check(c.wear("taxi") > 1.0 and c.money == 0, "without money nothing happens")
	c.money = 5000
	c.service("taxi")
	duty._keep_well(0.0)


func _breaks(duty: Duty) -> void:
	print("breaks")
	duty._wheel_time = Economy.BREAK_AFTER - 1.0
	said.clear()
	duty._keep_well(10.0)
	check(_heard("short break"), "after %d minutes at the wheel a break is suggested" % roundi(Economy.BREAK_AFTER / 60.0))
	var cafe: Dictionary = {}
	var here := duty.where()
	for f: Dictionary in duty.link.places.facilities_near(here.x, here.y, 9000.0, ["cafe", "parking", "services", "fuel"]):
		cafe = f
		break
	check(not cafe.is_empty(), "there is somewhere to have one")
	await session.take(func() -> Dictionary:
		return {"x": float(cafe["x"]) + sin(float(cafe["yaw"])) * (float(cafe["d"]) * 0.5 + 3.0), "z": float(cafe["z"]) + cos(float(cafe["yaw"])) * (float(cafe["d"]) * 0.5 + 3.0), "facing": Vector3.FORWARD, "lift": 0.4, "road": true})
	await _wait(Economy.BREAK_LONG + 6.0)
	check(duty.rested, "standing at %s for a while does it" % cafe.get("name", ""))
	duty.rested = false
	duty._wheel_time = Economy.BREAK_AFTER + 5.0
	duty._break = 0.0
	Settings.put("career/breaks", false)
	for i in 30:
		duty._keep_well(0.0)
	check(not duty.rested, "switched off, nothing of the kind")
	Settings.put("career/breaks", true)
	duty._wheel_time = 0.0


func _prices() -> void:
	print("prices at the pumps")
	var low := 9.0
	var high := 0.0
	for i in 200:
		var f := Economy.fuel_price("diesel", {"id": Vector3i(i, 3, 7)}) / float(Economy.FUEL_PRICE["diesel"])
		low = minf(low, f)
		high = maxf(high, f)
	check(low >= 0.899 and low < 0.93 and high <= 1.101 and high > 1.07, "between %.2f and %.2f of the usual" % [low, high])
	check(Economy.fuel_price("petrol", {"id": Vector3i(1, 2, 3)}) == Economy.fuel_price("petrol", {"id": Vector3i(1, 2, 3)}), "and the same every time")


func _switches(c: Career, duty: Duty) -> void:
	print("switches")
	c.vehicles["taxi"]["fuel"] = 0.4
	duty.vehicle.fuel = 0.4
	Settings.put("career/fuel", false)
	check(not duty.vehicle.fuel_used and duty.vehicle.fuel == 1.0, "without fuel the tank stays full")
	await _wait(1.2)
	check(duty.vehicle.fuel == 1.0, "and it does")
	Settings.put("career/fuel", true)
	check(duty.vehicle.fuel_used and absf(duty.vehicle.fuel - 0.4) < 0.01, "with it there is as much as before")
	Settings.put("career/wear", false)
	c.drove("taxi", 3.0e5)
	said.clear()
	duty._keep_well(0.0)
	check(not _heard("service") and not duty._overdue, "without service nobody asks for one")
	Settings.put("career/wear", true)
	c.vehicles["taxi"]["wear"] = 0.0


## The customer has another wish on the way. Kept: more money. Not kept, or refused: just as if nobody had asked.
func _questions(duty: Duty) -> void:
	print("questions on the way")
	var here := duty.where()
	var link := duty.link
	var found: Dictionary = await Slices.on_thread(get_tree(), func() -> Dictionary:
		var m := Market.ask(link, null, 10.0)
		var rng := RandomNumberGenerator.new()
		for i in 40:
			rng.seed = i
			var o := m.make("town", rng, here.x, here.y, i)
			if not o.is_empty() and float(o["km"]) > 3.0:
				o["wish"] = ""
				return o
		return {})
	check(not found.is_empty(), "there is a trip")
	if found.is_empty():
		return
	var asked := 0
	for i in 400:
		var j := TaxiJob.new()
		var o := found.duplicate()
		o["seed"] = i
		j.duty = duty
		j.offer = o
		j.trade = "taxi"
		j.kind = "town"
		j.km = 5.0
		j._plan_dare()
		asked += 1 if j._dare_at >= 0.0 else 0
	check(asked > 70 and asked < 160, "in %d of 400 trips" % asked)
	var plain := 0
	for how: String in ["no", "quick kept", "quick late", "gentle kept", "gentle rough"]:
		var o := found.duplicate()
		o["seed"] = 3
		if not duty.start(o):
			check(false, "taken")
			return
		var job := duty.job
		var ended := [{}]
		duty.job_ended.connect(func(s: Dictionary) -> void: ended[0] = s, CONNECT_ONE_SHOT)
		job._dare_at = -1.0
		job.wish = 0
		job.clock_on = true
		job.pay = 400
		job.allowed = 5000.0
		job.time = 100.0
		var said_yes := how != "no"
		for n in 60: # the seed decides which of the two it is
			job.offer["seed"] = n
			duty.asking = {}
			job._dare(3000.0)
			if String(duty.asking["dare"]["kind"]) == ("gentle" if how.begins_with("gentle") else "quick"):
				break
		if how == "no" or how == "quick kept":
			print("    ", duty.asking["title"], " ", duty.asking["line"], " +", duty.asking["pay"])
		if said_yes:
			duty.accept()
			check(not job.dare.is_empty(), "%s: agreed" % how)
			if how == "quick late":
				job.time = float(job.dare["until"]) + 5.0
			elif how == "gentle rough":
				job.score.harsh["brake"] = int(job.score.harsh.get("brake", 0)) + 1
		else:
			duty.decline()
		job.driven = job.km * 1000.0
		job.score.metres = job.driven
		job.complete()
		await _wait(0.3)
		var s: Dictionary = ended[0]
		if how == "no":
			plain = int(s["total"])
		elif how.ends_with("kept"):
			check(int(s["total"]) > plain, "%s: %d against %d" % [how, s["total"], plain])
		elif how == "quick late":
			check(int(s["total"]) == plain, "%s: %d, as without" % [how, s["total"]])
		else:
			print("    %s: %d against %d (one hard stop)" % [how, s["total"], plain])
	check(duty.asking.is_empty(), "nothing is left on the screen")
