extends Node
## One leg of the way a player goes with a career, as a program of its own: from the main menu to a job, through the
## job, out of the game and in again. tools/journey.sh runs the legs one after the other, each in a new process, with
## the career's file in a folder of the test.
##   --saves=<folder> --trade=delivery|taxi|truck|lorry|bus --leg=first|again|half|on [--traffic=realistic] [--auto] [--late: quits on the last way instead of the first] [--clock=23 --weather=rain]
## first: takes the first job from the menu, does all of it, is paid, quits.   again: everything is right to the last
## credit, and the next job can be taken.   half: the same as first, but quits in the middle of the job.   on: goes on
## with that job from the menu, does the rest, is paid, quits.

const HandDriver := preload("res://tests/hand_driver.gd")

var failures := 0
var main: Node
var folder := ""
var trade := ""
var job_trade := "" # a lorry does the jobs of the truck trade that have a trailer
var career: Career
var own_knocks := 0 # of the driver of this test
var ended := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func wait(frames: int = 30) -> void:
	for i in frames:
		await get_tree().process_frame


func until(what: Callable, seconds: float) -> bool:
	var since := Time.get_ticks_msec()
	while not what.call():
		if Time.get_ticks_msec() - since > seconds * 1000.0:
			return false
		await get_tree().process_frame
	return true


func press(action: String, frames: int = 8) -> void:
	UiNav.press(action)
	await wait(frames)


func menu() -> CareerMenu:
	return main.overlay as CareerMenu


## Down the page with the arrow key until this is chosen.
func go_to(right: Callable) -> bool:
	menu()._choose_first()
	await wait(4)
	for i in 80:
		var r := get_viewport().gui_get_focus_owner() as UiRow
		if r != null and right.call(r):
			return true
		await press("ui_down", 3)
	return false


func to_page(name: String) -> void:
	for i in menu().pages.size():
		if String(menu().pages[menu().page]) == name:
			break
		await press("menu_page_right", 6)
	check(String(menu().pages[menu().page]) == name, "the %s page opens" % name)


func _run() -> void:
	folder = Args.text("saves")
	trade = Args.text("trade", "delivery")
	job_trade = "truck" if trade == "lorry" else trade
	var leg := Args.text("leg", "first")
	if folder == "" or not Settings.sandbox:
		print("FAILED: it needs --saves=<folder> and --quit, so that no player's files are touched")
		get_tree().quit(1)
		return
	print("%s, %s" % [trade, leg])
	Traffic.apply_preset(Args.text("traffic", "empty"))
	if Args.has("weather"):
		Settings.put("world/weather", Args.text("weather"))
	career = Career.me()
	check(career.path.begins_with(folder), "the career is kept in the test's own folder")
	if leg in ["first", "half"]:
		_prepare()
	else:
		_compare()
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await wait()
	await press("ui_accept", 30)
	await _open_from_menu()
	match leg:
		"first", "half":
			await _licence()
			var offer := await _take_job()
			if not offer.is_empty():
				await _drive(offer, leg == "half")
		"again":
			var next := await _take_job()
			if not next.is_empty():
				check(main.session.acts.duty.job.offer["id"] == next["id"], "the next job has begun")
		"on":
			await _go_on()
	print("JOURNEY %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	await _quit()


## Somebody who has driven for a while: enough to be let do this work. The licence is bought in the menu.
func _prepare() -> void:
	check(career.fresh and career.money == Economy.START_MONEY, "a new career")
	var l: String = {"taxi": "taxi", "truck": "truck", "lorry": "lorry", "bus": "bus"}.get(trade, "car")
	if l == "lorry":
		career.licences.append("truck")
	if l != "car":
		career.xp = Economy.xp_for(int(Economy.LICENCES[l]["level"]))
		career.money = maxi(career.money, int(Economy.LICENCES[l]["price"]) + 300)
	if Args.has("clock"):
		career.clock = Args.number("clock")
	career.save(true)


## What was in the career when the game was left has to be there, to the last credit.
func _compare() -> void:
	var want: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("left.json")))
	var have: Variant = JSON.parse_string(JSON.stringify(career._give(), "\t"))
	var other: PackedStringArray = []
	if want is Dictionary:
		for k: String in want:
			if JSON.stringify(want[k]) != JSON.stringify(have.get(k)):
				other.append("%s: %s, not %s" % [k, JSON.stringify(have.get(k)).left(90), JSON.stringify(want[k]).left(90)])
	check(want is Dictionary and other.is_empty(), "all %d parts of the career are as they were left%s" % [(want as Dictionary).size() if want is Dictionary else 0, "" if other.is_empty() else ": " + "; ".join(other)])
	check(career.trouble == "", "the file was read without trouble")
	print("    %s, %d experience, rating %.2f after %d jobs, day %d" % [Economy.money(career.money), career.xp, career.rating(job_trade), career.jobs_done(job_trade), career.day])


func _open_from_menu() -> void:
	check(await until(func() -> bool: return main.menu != null and main.menu.visible, 20.0), "the main menu is there")
	main.menu.career.emit()
	await wait(20)
	check(menu() != null, "the career opens")
	check(await until(func() -> bool: return not menu()._looking, 100.0), "work is found")


func _licence() -> void:
	var l: String = {"taxi": "taxi", "truck": "truck", "lorry": "lorry", "bus": "bus"}.get(trade, "car")
	if career.has_licence(l):
		return
	var before := career.money
	check(await go_to(func(r: UiRow) -> bool: return r.title.begins_with(String(Economy.LICENCES[l]["name"]))), "the licence is on the first page")
	await press("ui_accept")
	check(career.has_licence(l) and career.money == before - int(Economy.LICENCES[l]["price"]), "and is bought for %s" % Economy.money(before - career.money))
	# Work for a new licence is found when the page is opened again.
	main.overlay.close()
	check(await until(func() -> bool: return main.overlay == null, 10.0), "back to the main menu")
	await wait(20)
	await _open_from_menu()


## Chooses the job that is quickest done from the list of its trade, and begins it.
func _take_job() -> Dictionary:
	await to_page("Jobs")
	var pick := {}
	for o: Dictionary in menu()._board.get(job_trade, []):
		if trade in ["truck", "lorry"] and (String(o.get("trailer", "")) != "") != (trade == "lorry"):
			continue
		if menu()._why_not(o) == "" and (pick.is_empty() or float(o["km"]) + float(o["away"]) / 1000.0 < float(pick["km"]) + float(pick["away"]) / 1000.0):
			pick = o
	check(not pick.is_empty(), "there is work for the %s: %s" % [trade, pick.get("line", "none of %d" % (menu()._board.get(job_trade, []) as Array).size())])
	if pick.is_empty():
		return {}
	check(await go_to(func(r: UiRow) -> bool: return menu()._offers.get(r, {}).get("id") == pick["id"]), "it can be chosen")
	await press("ui_accept", 20)
	return pick if await _under_way() else {}


func _under_way() -> bool:
	var there := await until(func() -> bool: return main.session != null and main.loading == null and main.session.acts != null and main.session.acts.duty.job != null and not main.session.moving, 150.0)
	check(there, "the drive begins with the job")
	if there:
		(main.session.world as World).sync_loading = true
		var duty: Duty = main.session.acts.duty
		duty.job_ended.connect(func(s: Dictionary) -> void: ended = s)
		print("    %s: %s, with the %s" % [duty.job.title, duty.job.card()["line"], main.session.vehicle.spec["name"]])
	return there


var _left_at := {}


func _go_on() -> void:
	var held := HeldJob.about(career.held)
	check(not held.is_empty(), "a job is in hand: %s" % held.get("line", ""))
	var kept := career.held.duplicate(true)
	_left_at = career.at.duplicate()
	await to_page("Home")
	check(await go_to(func(r: UiRow) -> bool: return r.title.begins_with("Go on")), "the first page offers to go on with it")
	await press("ui_accept", 20)
	if not await _under_way():
		return
	var duty: Duty = main.session.acts.duty
	check(duty.job.title == held["title"] and int(kept["job"]["at"]) == duty.job.at, "it is the same job, at the same step (%d)" % duty.job.at)
	check(duty.job.time >= float(kept["job"]["time"]) - 0.1 and duty.job.driven >= float(kept["job"].get("driven", 0.0)) - 1.0, "with the time and the way so far: %d s, %.1f km" % [int(duty.job.time), duty.job.driven / 1000.0])
	check(_loaded(duty), "and with what was on board")
	var here := duty.where()
	var off := here.distance_to(Vector2(float(_left_at.get("x", INF)), float(_left_at.get("z", INF))))
	check(off < 150.0, "where it was left, not at the beginning of the way (%d m away)" % int(minf(off, 1.0e6)))
	await _drive(duty.job.offer, false)


## With passengers, goods or a trailer.
func _loaded(duty: Duty) -> bool:
	if trade == "lorry":
		return duty.vehicle.trailer != null
	if trade == "bus":
		return int((duty.job as BusJob).on_board) > 0
	return duty.job.at > 0


## Drives it with the keys, up to the end or, for half, to somewhere on the way with everything on board.
func _drive(offer: Dictionary, half: bool) -> void:
	var session: DriveSession = main.session
	var duty := session.acts.duty
	var hand: HandDriver = HandDriver.new(session)
	var money := career.money
	var xp := career.xp
	var jobs := career.jobs_done(job_trade)
	var km := career.stat("km")
	var t := 0.0
	var limit := Args.number("minutes", 40.0 if trade == "lorry" else 25.0) * 60.0
	var stood := 0.0
	var line := ""
	var dt := 1.0 / Engine.physics_ticks_per_second
	var since := 0.0 # metres of this step with everything on board
	var step := -1
	var told := 0.0
	var ways := session.nav.replans
	ended = {}
	own_knocks = 0
	var creeps := false
	var creeps_from := Vector2.INF
	var creeps_at := 0.0
	var gate_near := -1 # the step for which the person has taken over before a gate
	var hits := func(b: Node) -> void:
		var v := session.vehicle
		var other := b as RigidBody3D
		if other != null:
			var r := v.to_local(other.global_position)
			print("    touches %s, %.1f m ahead and %.1f m to the right, at %.0f km/h; it goes %.0f km/h, turned %.0f; mine: %s; %s" % [b.get_class(), -r.z, r.x, v._last_velocity.length() * 3.6, other.linear_velocity.length() * 3.6, rad_to_deg((-v.global_transform.basis.z).signed_angle_to(-other.global_transform.basis.z, Vector3.UP)), not v.not_mine, hand.where()])
	session.vehicle.body_entered.connect(hits)
	if Args.has("verbose"):
		var spot: Dictionary = duty.job.target()
		print("    the place: ", spot, "; its yard ", duty.link.yard_at(float(spot["x"]), float(spot["z"]), 12.0).get("name"), ", gate ", WorldLink.gate(duty.link.yard_at(float(spot["x"]), float(spot["z"]), 12.0)) if not duty.link.yard_at(float(spot["x"]), float(spot["z"]), 12.0).is_empty() else [])
		session.nav.route_changed.connect(func() -> void: print("    route changed: ", session.nav.failed, " ", session.nav.route.slice(-3).map(func(l: Dictionary) -> String: return "%s %s %d m" % [l["key"], "on" if l["forward"] else "back", int(l["length"])]), " %.2f km" % (session.nav.remaining / 1000.0)))
	session.vehicle.impact.connect(func(strength: float) -> void:
		var v := session.vehicle
		var state := PhysicsServer3D.body_get_direct_state(v.get_rid())
		var at: PackedStringArray = []
		for i in mini(state.get_contact_count(), 4):
			var b := state.get_contact_collider_object(i) as Node
			at.append("%s in %s at %s" % [b.name if b != null else "?", b.get_parent().name if b != null else "?", v.to_local(state.get_contact_local_position(i)).snappedf(0.1)])
			if b is TrafficCar and at.size() < 3:
				at.append("(a car, %s, at %.0f km/h, on road %s at %.1f m from its end)" % [TrafficCar.State.keys()[(b as TrafficCar).state], (b as TrafficCar).speed * 3.6, session.nav.cursor.key, session.nav.cursor.to_junction()])
		if not v.not_mine:
			own_knocks += 1
		print("    knock %.1f at %d, %d, %d km/h: %s" % [strength, int(duty.where().x), int(duty.where().y), int(v._last_velocity.length() * 3.6), ", ".join(at)]))
	while t < limit and duty.job != null:
		await get_tree().physics_frame
		if trade == "lorry" and session.nav.has_route and session.nav.remaining < 160.0 and duty.job != null and bool(duty.job.step().get("yard", false)):
			gate_near = duty.job.at # and it stays so when the way has come to its end
		if Args.has("auto") and duty.job != null and gate_near != duty.job.at and not duty.job.step().get("do", "") in ["dock", "hitch", "unhitch"]:
			# As many players will: autodrive does the way, and people the yards, with a lorry from before the gate.
			if not session.driver.autodrive_on and int(t / dt) % 30 == 0:
				hand.let_go()
				session.driver.set_autodrive(true)
		else:
			if session.driver.autodrive_on:
				session.driver.set_autodrive(false)
			hand.step(dt)
		t += dt
		var job := duty.job
		if job == null:
			break
		if String(job.card().get("line", "")) != line:
			line = job.card()["line"]
			print("    t=%d  %s" % [int(t), line])
		if session.nav.replans != ways:
			ways = session.nav.replans
			print("    a new way at %d s, %d, %d: %s, %.2f km" % [int(t), int(duty.where().x), int(duty.where().y), session.nav.replan_reason, session.nav.remaining / 1000.0])
		if t > told:
			told = t + 60.0
			print("    at %d s: %d, %d, %d km/h, %.2f km to go, %d s of computing" % [int(t), int(duty.where().x), int(duty.where().y), int(session.vehicle.speed_kmh()), session.nav.remaining / 1000.0, Time.get_ticks_msec() / 1000])
		if job.at != step:
			step = job.at
			since = 0.0
		since += absf(session.vehicle.speed) * dt
		if half and _loaded(duty) and job.step().get("do", "") in ["via", "stop"] and since > 250.0 and session.nav.remaining > 60.0 and (not Args.has("late") or not job.steps.slice(job.at + 1).any(func(one: Dictionary) -> bool: return one["do"] == "stop")):
			hand.let_go()
			print("    leaves in the middle of it after %d s, %.1f km before the next place, at %d km/h" % [int(t), session.nav.remaining / 1000.0, int(session.vehicle.speed_kmh())])
			check(career.money == money, "nothing is paid yet")
			return
		if duty.help.get("id", "") in ["hitch", "unhitch"]:
			duty.use()
		elif duty.help.get("id", "") == "park" and hand.gave_up and absf(session.vehicle.speed) < 0.5:
			check(false, "the driver got into the bay without the helper")
			duty.use_long()
			hand.gave_up = false
		stood = stood + dt if absf(session.vehicle.speed) < 0.6 else 0.0
		if t > creeps_at + 120.0: # neither standing nor getting anywhere is no better
			creeps = duty.where().distance_to(creeps_from) < 6.0 and duty.job.step().get("do", "") in ["via", "stop"] and Args.text("traffic", "empty") == "empty"
			creeps_from = duty.where()
			creeps_at = t
		if creeps or stood > (240.0 if Args.text("traffic", "empty") != "empty" else 100.0): # a queue may take its time
			var v := session.vehicle
			var a: Autodrive = session.driver.autodrive
			print("    it stands at %.0f, %.0f: %s" % [duty.where().x, duty.where().y, hand.where()])
			for o: TrafficCar in (session.world as World).traffic.cars:
				var r := v.to_local(o.global_position)
				if r.length() < (250.0 if absf(r.x) < 30.0 else 60.0):
					print("    near it: a car %.1f m ahead and %.1f m to the right, state %s, %.1f km/h, %.1f m long, turned %.0f, on %s, %.0f m to the junction, waits for: %s" % [-r.z, r.x, TrafficCar.State.keys()[o.state], o.speed * 3.6, o.length, rad_to_deg((-v.global_transform.basis.z).signed_angle_to(o.heading, Vector3.UP)), o.cursor.key if o.cursor != null else null, o.cursor.to_junction() if o.cursor != null and o.cursor.valid() else 0.0, o.refused])
					if o.is_moving_traffic() and o.cursor != null and o.cursor.valid():
						print("        allowed %.1f, lead %s at %.1f, stop %.1f, stood %.0f s, waiting %s, passing %s, works %s, hold %s, turn %s, lane %.1f to %.1f, other side clear %s, person %.1f" % [o.allowed, o.lead, o.lead_gap, o.stop_gap, o.stopped_for, o.waiting, o.passing, o.works_wait, o.hold_lane, o.turn != null, o.lane, o.lane_target, session.world.traffic._lane_clear(o, -o.lane_home, 210.0), (session.world as World).people.on_road_ahead(o.global_position, o.heading, 60.0, o.half_w + 0.6, o.length * 0.5 - 0.2)])
			print("    autodrive: about '%s', wants %.1f m/s, halt %s, steer only %s" % [a.told, a.target_speed, a.halt, a.steer_only])
			print("        way out %s at %d; yard way %s at %d, clear %.1f" % [a.way_out, a._way_at, a._yard != null, a._yard_at, a._yard_clear])
			print("        blocked %.1f, backing %.1f, turn %s, road %s, valid %s, turning back at %d of %d" % [a._blocked, a._backing, a.turn != null, a.cursor.key, a.cursor.valid(), a._move, a._moves.size()])
			print("        on %s, trailer %s, step %s, the way known %s" % [session.driver.autodrive_on, v.trailer != null, duty.job.step().get("do", "") if duty.job != null else "", session.nav.has_route])
			print("        yard here: ", duty.link.yard_at(duty.where().x, duty.where().y).get("name", "none"))
			print("    keys %s, level %d, enabled %s, driver on %s; throttle %.2f brake %.2f handbrake %.2f, gear %d, %.0f rpm, stalled %s, fuel %.2f, held %s, %s; ahead %s; touches %s" % [Controls.script_input, Controls.level, Controls.enabled, session.driver.active, v.in_throttle, v.in_brake, v.in_handbrake, v.gear, v.rpm, v.out[Vehicle.O_STALLED], v.fuel, v.frozen_input, "paused" if get_tree().paused else "running", a.obstacle_ahead.call(v) if a.obstacle_ahead.is_valid() else [], v.get_colliding_bodies()])
			break
	hand.let_go()
	if half:
		check(false, "it got as far as being loaded and on the way")
		return
	check(not ended.is_empty(), "the job is done after %d s" % int(t))
	if ended.is_empty():
		return
	print("    %.1f stars, %s, %s" % [ended["stars"], ended["words"], ended["lines"]])
	check(int(ended["total"]) > 0 and career.money == money + int(ended["total"]), "%s are paid, and the money is there" % Economy.money(ended["total"]))
	check(career.xp == xp + int(ended["xp"]) and career.jobs_done(job_trade) == jobs + 1, "with %d experience, and a rating of %.2f" % [ended["xp"], career.rating(job_trade)])
	check(career.stat("km") > km + 0.2, "the way is in the record: %.1f km" % (career.stat("km") - km))
	if own_knocks > 0 and Args.text("traffic", "empty") != "empty":
		# The driver of this test is no master in traffic. Then the marks must tell of its knocks, and of nothing else.
		var bad: Array = (ended["words"] as Array).filter(func(w: Array) -> bool: return not w[1])
		check((bad.is_empty() and float(ended["stars"]) >= 4.7) or (bad.size() == 1 and String(bad[0][0]).contains("knock")), "it ran into others %d times itself, and nothing else costs marks: %.1f stars, %s" % [own_knocks, ended["stars"], bad])
	else:
		check(float(ended["stars"]) >= 4.7, "somebody who drives well gets full marks")
	check(career.held.is_empty() and not session.nav.has_route and session.vehicle.trailer == null, "nothing is left over")
	await wait(120)


## The way a player leaves: pause, then down to Quit.
func _quit() -> void:
	if main.session != null:
		await until(func() -> bool: return main.loading == null and not main.session.moving, 60.0)
		main._on_action("menu")
		check(await until(func() -> bool: return main.pause != null, 20.0), "the drive pauses")
		await wait(20)
		for i in 12:
			var b := get_viewport().gui_get_focus_owner() as Button
			if b != null and b.text.to_lower() == "quit":
				break
			await press("ui_down", 3)
		await press("ui_accept", 30)
		check(false, "the game closes")
	else:
		main.quit_game()


## What the career was in the last moment, for the next leg to compare with.
func _exit_tree() -> void:
	if folder == "" or career == null:
		return
	var f := FileAccess.open(folder.path_join("left.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(career._give(), "\t"))
	f.close()
	print("    left the game with %s" % Economy.money(career.money))
