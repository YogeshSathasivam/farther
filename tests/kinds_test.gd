extends Node
## Every kind of job in the table, from the offer to the pay: with a careful driver, with one who gives up half way,
## and with a poor one. The ways between the places are not driven here (jobs_test does that); everything at the
## places is: stopping at the kerb, getting in, luggage, loading, bays, trailers, doors.
##   godot --headless --fixed-fps 30 --path . res://tests/kinds_test.tscn -- [--trade=taxi] [--only=sights,errand] [--find]
## With --find it only looks whether each kind can be found, in three worlds.

const RIDE := {"taxi": "taxi", "delivery": "hatchback", "van": "pickup", "truck": "truck", "lorry": "lorry", "bus": "bus"}

var failures := 0
var _found := {}
var session: DriveSession
var said: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	Traffic.apply_preset("empty")
	var c := Career.me()
	for l: String in Economy.LICENCES:
		if not c.has_licence(l):
			c.licences.append(l)
	c.xp = Economy.xp_for(6)
	_table()
	if Args.has("find"):
		for number: int in [20261224, 7, 4711]:
			_find(number)
		for id: String in Kinds.ALL:
			if not _found.has(id):
				check(false, "%s cannot be found anywhere" % id)
		check(_found.size() == Kinds.ALL.size(), "%d of %d kinds are to be found" % [_found.size(), Kinds.ALL.size()])
	else:
		var trades := Args.text("trade", "taxi,delivery,van,truck,lorry,bus").replace("+", ",").split(",")
		for t in trades:
			await _trade(t)
	Career.tidy_up()
	print("KINDS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Which rows of the table a vehicle does.
func _rows(ride: String) -> Array[String]:
	var out: Array[String] = []
	var only := Args.text("only").replace("+", ",").split(",", false)
	for id: String in Kinds.ALL:
		var k: Dictionary = Kinds.ALL[id]
		var by := String(k["trade"])
		if by == "truck" and k.get("lorry", false):
			by = "lorry"
		elif id in ["van", "move"]:
			by = "van"
		if by == ride and (only.is_empty() or only.has(id)):
			out.append(id)
	return out


func _table() -> void:
	print("the table")
	var good := true
	for id: String in Kinds.ALL:
		var k: Dictionary = Kinds.ALL[id]
		var whole: bool = Economy.TRADES.has(k.get("trade", "")) and String(k.get("title", "")) != "" and String(k.get("about", "")).ends_with(".") and float(k.get("share", 0.0)) > 0.0 and float(k.get("pay", 1.0)) > 0.8 and float(k.get("pay", 1.0)) < 1.6
		if not whole or String(k.get("hint", "")).ends_with("."):
			good = false
			print("    not whole: ", id)
	check(good, "%d kinds, each with its words and pay" % Kinds.ALL.size())
	var thin := ""
	for trade: String in Economy.TRADES:
		for lorry: bool in ([false, true] if trade == "truck" else [false]):
			for hour in 24:
				for wet: bool in [false, true]:
					var n := 0
					for id: String in Kinds.ALL:
						if Kinds.ALL[id]["trade"] == trade and bool(Kinds.ALL[id].get("lorry", false)) == lorry and Kinds.offered(id, hour + 0.5, wet, 1, 0):
							n += 1
					if n == 0:
						thin = "%s at %d" % [trade, hour]
	check(thin == "", "every trade has work at every hour, in any weather, for somebody new" if thin == "" else "nothing for " + thin)
	var words := ""
	for r: Dictionary in Folk.REGULARS:
		if (r["story"] as Array).size() < 5 or not (r["to"] in Kinds.ALL):
			words = r["who"]
	for v: String in Folk.VOICES:
		for when: String in ["ask", "again", "fond", "good", "fair", "poor"]:
			if (Folk.VOICES[v].get(when, []) as Array).size() < 2:
				words = v + " " + when
	check(words == "", "the people have something to say" if words == "" else "missing: " + words)


## An hour at which a kind is offered.
static func _hour(id: String) -> float:
	var spans: Array = Kinds.ALL[id].get("hours", [])
	return fposmod(float(spans[0][0]) + 1.0, 24.0) if not spans.is_empty() else 10.0


## The first offer of a kind from a place outwards.
static func _offer_of(id: String, link: WorldLink, x: float, z: float) -> Dictionary:
	var m := Market.ask(link, null, _hour(id))
	var rng := RandomNumberGenerator.new()
	var around: Array = [{"x": x, "z": z}]
	if id == "match": # only cities have a stadium
		around.clear()
		var c := Vector2i(int(floor(x / 3000.0)), int(floor(z / 3000.0)))
		for r in 14:
			for j in range(-r, r + 1):
				for i in range(-r, r + 1):
					if maxi(absi(i), absi(j)) == r and around.size() < 6:
						var town := link.gen.get_place(c.x + i, c.y + j)
						if int(town.get("type", 0)) == 3:
							around.append(town)
	else:
		around.append_array(link.places.places_near(x, z, 16000.0).slice(0, 14))
	for p: Dictionary in around:
		for i in (5 if id != "match" else 3):
			rng.seed = hash([id, i])
			var o := m.make(id, rng, float(p["x"]), float(p["z"]), i)
			if not o.is_empty():
				return o
	return {}


func _find(number: int) -> void:
	print("world %d" % number)
	var gen := WorldGen.new()
	gen.set_seed(number)
	var link := WorldLink.new(gen)
	var home := link.home()
	for id: String in Kinds.ALL:
		var t := Time.get_ticks_msec()
		var o := _offer_of(id, link, float(home["x"]), float(home["z"]))
		var ms := Time.get_ticks_msec() - t
		if o.is_empty():
			print("    -     %-12s none near here   (%d ms)" % [id, ms])
		else:
			_found[id] = true
			print("  ok    %-12s %s | %s | %s | %.1f km | %s | %s   (%d ms)" % [id, o["title"], o["line"], o["sub"], o["km"], Economy.money(o["pay"]), o.get("says", ""), ms])
	for n in Folk.REGULARS.size():
		var r: Dictionary = Folk.REGULARS[n]
		var found := {}
		for salt in 240:
			var m := Market.ask(link, null, (float(r["hours"][0][0]) + float(r["hours"][0][1])) * 0.5)
			m.salt = salt
			var at := m.lives(n, salt % 4)
			if at.is_empty():
				break
			var o := m._regular(float(at["x"]), float(at["z"]))
			if not o.is_empty() and o["regular"] == r["who"]:
				found = o
				break
		print("    %s: %s" % [r["who"], "%s, %.1f km, %s" % [found["line"], found["km"], found["title"]] if not found.is_empty() else "does not ask in this world"])


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _until(done: Callable, seconds: float) -> bool:
	for i in int(seconds * Engine.physics_ticks_per_second):
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()


func _trade(ride: String) -> void:
	var rows := _rows(ride)
	if rows.is_empty():
		return
	if session != null:
		session.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": RIDE[ride], "seed": int(Args.number("seed", 20261224)), "start": 7, "career": true})
	(session.world as World).sync_loading = true
	session.acts.message.connect(func(text: String, _s: float) -> void: said.append(text))
	await _wait(1.5)
	var duty := session.acts.duty
	duty.taking = false
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0}
	for id in rows:
		print("%s, %s" % [ride, id])
		var here := duty.where()
		var link := duty.link
		var found: Dictionary = await Slices.on_thread(get_tree(), func() -> Dictionary: return _offer_of(id, link, here.x, here.y))
		if found.is_empty():
			check(false, "there is such a job")
			continue
		print("    %s | %s | %s | %.1f km | %s" % [found["title"], found["line"], found["sub"], found["km"], Economy.money(found["pay"])])
		await _careful(duty, found)
		await _gives_up(duty, found)
		await _poor(duty, found)
	Controls.script_input = {}


## Where the lane beside a spot is, on the side it lies on: for DriveSession.take(). On a thread.
static func _beside(link: WorldLink, spot: Dictionary) -> Dictionary:
	var k: Vector3i = spot["road"]
	var pts: PackedFloat64Array = link.gen.get_road(k.x, k.y, k.z)["points"]
	var left := float(spot["along"])
	var way := float(spot["side"]) * RoadCursor.side
	for i in range(1, pts.size() / 2):
		var a := Vector2(pts[i * 2 - 2], pts[i * 2 - 1])
		var b := Vector2(pts[i * 2], pts[i * 2 + 1])
		var long := a.distance_to(b)
		if long >= left or i == pts.size() / 2 - 1:
			var at := a.lerp(b, clampf(left / maxf(long, 0.01), 0.0, 1.0))
			var dir := (b - a).normalized() * way
			return {"x": at.x, "z": at.y, "facing": Vector3(dir.x, 0.0, dir.y), "lift": 0.3, "road": true}
		left -= long
	return {}


## Is taken from place to place, and does everything there as it should be done.
func _careful(duty: Duty, o: Dictionary) -> void:
	var c := duty.career
	var money := c.money
	var xp := c.xp
	said.clear()
	check(duty.start(o), "it is taken")
	var job := duty.job
	if job == null:
		return
	var ended := [{}]
	duty.job_ended.connect(func(s: Dictionary) -> void: ended[0] = s, CONNECT_ONE_SHOT)
	var link := duty.link
	var been := -1
	var t := 0.0
	var step_time := 0.0
	var last := -1
	var helped := -1
	var lines: Array[String] = []
	while duty.job != null and step_time < (130.0 if job is BusJob else 45.0): # a bus waits for its time
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if not duty.moving: # that waits for the ground, up to a minute by the clock
			step_time += 1.0 / Engine.physics_ticks_per_second
		if duty.job == null:
			break
		if job.at != last:
			last = job.at
			step_time = 0.0
			lines.append(job.line)
		var s := job.step()
		match String(s.get("do", "")):
			"via", "stop":
				if been != job.at and not session.moving:
					been = job.at
					var spot: Dictionary = s["spot"]
					if job.clock_on:
						job.driven = maxf(job.driven, job.km * 1000.0)
						job.score.metres = maxf(job.score.metres, job.km * 1000.0)
					await session.take(func() -> Dictionary: return _beside(link, spot))
					await _wait(0.4)
					if duty.job != null and job.at == been and s["do"] == "stop":
						var k := link.kerb(spot, float(spot["side"]) * RoadCursor.side > 0.0, float(duty.vehicle.spec["width"]))
						if k["ready"]:
							var xf := Job._standing(k)
							xf.origin.y = session.world.ground_at(xf.origin) + 0.05
							duty.vehicle.place(xf)
			"dock", "hitch":
				if duty.help.get("id", "") == "park" and helped != job.at and not duty.moving:
					helped = job.at
					duty.use_long()
				elif duty.help.get("id", "") == "hitch":
					duty.use()
			"unhitch":
				if duty.help.get("id", "") == "unhitch":
					duty.use()
			"call":
				if job is BusJob and job.has_method("use_label") and String(job.call("use_label")) != "":
					duty.use()
	var s: Dictionary = ended[0]
	if s.is_empty():
		check(false, "it comes to an end after %.0f s here: it stays at “%s”, being moved %s (drive %s), helped %s, still %.1f, right for %.1f, trailer %s, %s, %s" % [step_time, job.line, duty.moving, session.moving, job.helped, job._still, job._wait, duty.trailer() != null, said.slice(-3), job.step()])
		duty.cancel()
		await _wait(0.5)
		return
	if Args.has("verbose"):
		print("    ", " / ".join(lines))
	check(float(s["stars"]) >= 4.6, "a careful driver gets %.1f stars after %d s: %s" % [s["stars"], int(t), s["words"]])
	check(int(s["total"]) > 0 and c.money == money + int(s["total"]) and c.xp > xp, "and %s: %s" % [Economy.money(s["total"]), s["lines"]])
	if s.has("thanks") and String(s["thanks"]) != "":
		print("    ", s["thanks"])
	_nothing_left(duty)


func _nothing_left(duty: Duty) -> void:
	var riders := duty.get_children().filter(func(n: Node) -> bool: return n is Rider and not n.is_queued_for_deletion() and (n as Rider).state in [Rider.WAITING, Rider.COMING, Rider.RIDING]).size()
	check(duty.job == null and session.acts.job == null and duty.docking.is_empty() and duty.trailer() == null and riders == 0 and duty.career.held.is_empty(), "nothing is left over" if riders == 0 else "%d people are left over" % riders)


## Goes through a job without its places, up to a step with the load on board.
func _on_with(duty: Duty, o: Dictionary, steps: int) -> bool:
	if not duty.start(o):
		check(false, "it can be taken again: %s" % duty.cannot(o))
		return false
	await _wait(0.2)
	for i in steps:
		if duty.job == null:
			return false
		duty.job.next()
		await get_tree().physics_frame
	return duty.job != null


func _gives_up(duty: Duty, o: Dictionary) -> void:
	var c := duty.career
	var money := c.money
	var rating := c.rating(o["trade"])
	if not await _on_with(duty, o, 2):
		return
	duty.cancel()
	await _wait(0.3)
	check(c.money == money and c.rating(o["trade"]) < rating and c.rating(o["trade"]) > rating - 0.12, "giving up costs no money and little rating (%.2f to %.2f)" % [rating, c.rating(o["trade"])])
	_nothing_left(duty)


func _poor(duty: Duty, o: Dictionary) -> void:
	var c := duty.career
	var money := c.money
	var ended := [{}]
	if not await _on_with(duty, o, 2):
		return
	duty.job_ended.connect(func(s: Dictionary) -> void: ended[0] = s, CONNECT_ONE_SHOT)
	var job := duty.job
	job.score.knocks = 11.0
	job.score.speeding = 5
	job.score.reds = 3
	job.score.rough = 6.0
	job.score.metres = 3000.0
	job.score.loaded = true
	job.clock_on = true
	job.time = 5000.0
	for i in 40:
		if duty.job == null:
			break
		job.driven = job.km * 1000.0
		job.next()
		await get_tree().physics_frame
	var s: Dictionary = ended[0]
	check(not s.is_empty() and float(s["stars"]) < 3.0 and int(s["total"]) > 0 and int(s["total"]) < int(o["pay"]) and c.money > money, "a poor one gets %.1f stars and %s" % [s.get("stars", 0.0), s.get("total", 0)])
	await _wait(0.3)
	_nothing_left(duty)
