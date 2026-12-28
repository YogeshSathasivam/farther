extends Node
## Pictures of the career, to look at: its pages, a request, a bay from the driver's seat and from above, a stop, filling
## up, and the summary. Needs a window.
##   godot --windowed --resolution 1600x900 --path . res://tests/career_look.tscn -- --out=/folder [--time=21] [--weather=rain] [--only=pages,ask,fill,park,dock,stop] [--vehicle=bus]

var out := ""
var main: Node
var _last := 0
var _longest := 0
var _drawn := 0


func _process(_dt: float) -> void:
	var now := Time.get_ticks_msec()
	_longest = maxi(_longest, now - _last)
	_last = now


func _ready() -> void:
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func shot(name: String) -> void:
	for c: Node in main.ui.get_children():
		if c is CanvasItem:
			(c as CanvasItem).queue_redraw() # the menus draw only when something changes
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(out.path_join(name + ".jpg"), 0.9)
	print("picture %s, %d frames, longest %d ms, waiting %s, posing %s" % [name, Engine.get_frames_drawn() - _drawn, _longest, UiPictures._queue, UiPictures._worker._posing])
	_longest = 0
	_drawn = Engine.get_frames_drawn()


func _dress(c: Career) -> void:
	c.start_again()
	c.xp = Economy.xp_for(5) + 400
	c.licences.append_array(["taxi", "truck", "bus", "lorry"])
	for d in 9:
		c.day = d + 1
		c.clock = 9.0 + d * 0.4
		c.earn(500 + (d * 7919) % 1900, "Taxi: Trip to the station")
		c.spend(90 + d * 13, "fuel", "Fuel")
		c.today()["jobs"] = 2 + d % 4
		c.today()["km"] = 20.0 + d * 3.0
	c.money = 12840
	c.ratings["taxi"] = [4.62, 21]
	c.ratings["delivery"] = [4.1, 9]
	c.stats["jobs"] = 30.0
	c.stats["jobs_taxi"] = 21.0
	c.stats["jobs_delivery"] = 9.0
	c.medals["bay:car"] = [3, 91.0]
	c.medals["parallel:car"] = [1, 60.0]
	c.buy("coupe")
	c.money = 12840


func _run() -> void:
	out = Args.text("out", "user://")
	var only := Args.text("only", "pages,ask,dock,fill")
	Traffic.apply_preset(Args.text("traffic", "relaxed"))
	var c := Career.me()
	if Args.has("player"): # the first day, with the trades that are still closed
		Economy.as_player = true
		c.start_again()
		c.money = int(Args.number("player", 1800.0)) if Args.text("player").is_valid_int() else c.money
		if Args.has("owing"):
			c.buy_licence(c.licence_on_credit())
	else:
		_dress(c)
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	while main.menu == null or main._moving:
		await get_tree().process_frame
	await _wait(1.0)
	if only.contains("page"):
		UiNav.press("ui_accept")
		await _wait(1.0)
		await shot("menu")
		main.open_career()
		var m: CareerMenu = main.overlay
		var since := Time.get_ticks_msec()
		while m._looking and Time.get_ticks_msec() - since < 60000:
			await get_tree().process_frame
		print("picture facts: work after %d ms, looking %s, task %d, runs %s, found %s" % [Time.get_ticks_msec() - since, m._looking, m._task, m.can_process(), m._found.keys()])
		for i in m.pages.size():
			m.show_page(i)
			await _wait(2.0)
			if String(m.pages[i]) in ["Jobs", "Dealer", "Vehicles"]:
				UiNav.press("ui_down")
				UiNav.press("ui_down")
				await _wait(1.8)
			await shot("page_%s" % String(m.pages[i]).to_lower())
			if String(m.pages[i]) == "Vehicles":
				m._open = c.active
				m._refresh()
				await _wait(0.6)
				await shot("page_vehicle")
				m._open = ""
		m.show_page(m.pages.find("Dealer"))
		await _wait(0.3)
		for id: String in ["bus", "supercar", "classic"]:
			for r: UiRow in m._vehicles:
				if m._vehicles[r] == id:
					r.grab_focus()
			await _wait(2.0)
			await shot("dealer_%s" % id)
		var moment := Reward.give(m, "YOURS", VehicleSpecs.get_spec("coupe")["name"], "It stands ready under Vehicles, and all of its pay is yours.", "coupe")
		await _wait(2.2)
		await shot("moment_bought")
		moment.leave()
		await _wait(0.5)
		moment = Reward.give(m, "LEVEL REACHED", "LEVEL 6", "31 jobs done.")
		await _wait(1.2)
		await shot("moment_level")
		moment.leave()
		m.close()
		await _wait(0.5)
	if not (only.contains("park") or only.contains("ask") or only.contains("dock") or only.contains("fill") or only.contains("stop") or only.contains("yards")):
		_end()
		return
	Settings.put("world/weather", Args.text("weather", "fair"))
	main.start_drive({"scene": "world", "career": true, "vehicle": Args.text("vehicle", "truck"), "seed": int(Args.number("seed", 20261224)), "time": Args.number("time", 11.0), "weather": Args.text("weather", "fair"), "start": int(Args.number("start", 7))})
	var s: DriveSession = main.session
	var duty := s.acts.duty
	duty.taking = false
	await _wait(6.0)
	while duty.board.is_empty():
		await get_tree().process_frame
	if only.contains("yards"):
		for at: String in Args.text("at", "").split("+", false):
			await _yard(s, at)
	if only.contains("ask"):
		var list: Array = duty.board.values().filter(func(l: Array) -> bool: return not l.is_empty())
		duty.asking = list[0][0]
		duty.asking_left = 14.0
		s.driver.set_autodrive(true)
		await _wait(3.0)
		await shot("ask")
		duty.asking = {}
		s.driver.set_autodrive(false)
	if only.contains("fill"):
		s.vehicle.in_brake = 1.0
		s.vehicle.fuel = 0.4
		duty.filling = true
		duty.fill_cost = 212.0
		await shot("fill")
		duty.filling = false
		duty.result = {"trade": "taxi", "title": "Station run", "stars": 4.5, "words": [["A smooth ride", true], ["Kept to the rules", true], ["What Greta asked for: no rush", true], ["Touched something once", false]], "lines": [["Fare", 870], ["Tip", 96], ["Repairs", -40]], "total": 926, "xp": 118, "paid": true}
		duty.result_left = 16.0
		await _wait(2.8)
		await shot("summary")
		duty.result = {}
	if only.contains("park"):
		if duty.start({"trade": "parking", "kind": "parallel", "title": "Parallel parking", "line": "On this road", "id": "look", "seed": 5, "icon": "parking", "km": 0.0, "pay": 0, "x": duty.where().x, "z": duty.where().y, "away": 0.0}):
			await _wait(3.5)
			await shot("park")
			duty.use()
			await _wait(0.6)
			await shot("park_above")
			duty.use()
			var there: Transform3D = duty.docking["goal"]
			duty.put(there)
			await _wait(3.0)
			await shot("park_done")
			duty.cancel()
			await _wait(1.0)
	if only.contains("dock"):
		var o := {}
		for t: Dictionary in duty.board["truck"]:
			if String(t.get("trailer", "")) == "" and t.has("bay_from"):
				o = t
				break
		if o.is_empty():
			print("no bay near here")
		else:
			duty.start(o)
			var place: Dictionary = o["bay_from"]
			var yaw := float(place["yaw"])
			var f := Vector2(sin(yaw), cos(yaw))
			var spot := Vector2(float(place["x"]), float(place["z"])) + f * 17.0 + Vector2(-f.y, f.x) * 3.0
			await s.take(func() -> Dictionary: return {"x": spot.x, "z": spot.y, "facing": Vector3(f.x, 0.0, f.y).rotated(Vector3.UP, 0.25), "lift": 0.6})
			await _wait(0.6)
			if duty.job.step().get("do", "") == "stop":
				duty.job.next()
			await _wait(4.0)
			var g := duty.guide
			print("picture facts: guide shown %s visible %s show %s at %s, ground %.2f, floor %.2f, truck %s, docking %s" % [g._shown, g.is_visible_in_tree(), g._mat.get_shader_parameter("show"), g.global_position, s.world.ground_at(g.global_position), g._floor(g.global_position), s.vehicle.global_position, duty.docking.get("far")])
			await shot("dock")
			duty.use()
			await _wait(0.5)
			await shot("dock_above")
	if only.contains("stop"):
		await _stop_look(s, duty)
	_end()


## People waiting at a kerb, getting in and, for a bus, the doors: from behind and from the pavement.
func _stop_look(s: DriveSession, duty: Duty) -> void:
	var trade := "bus" if s.vehicle.spec_id == "bus" else "taxi"
	var list := (duty.board.get(trade, []) as Array).filter(func(o: Dictionary) -> bool: return duty.cannot(o) == "")
	if list.is_empty() or not duty.start(list[0]):
		print("no work for the ", trade)
		return
	var spot: Dictionary = duty.job.step()["spot"]
	await s.take(func() -> Dictionary: return {"x": float(spot["x"]), "z": float(spot["z"]), "facing": Vector3.FORWARD, "lift": 0.8})
	var k := {}
	for i in 200:
		await _wait(0.1)
		k = duty.link.kerb(spot, int(spot["side"]) * RoadCursor.side > 0.0, float(s.vehicle.spec["width"]))
		if k["ready"] and not duty.moving:
			break
	if not k.get("ready", false):
		print("the road of the stop is not there")
		return
	await duty.put(Job._standing(k))
	s.vehicle.in_brake = 1.0
	await _wait(1.6)
	print("picture facts: step %s, riders %d, %s" % [duty.job.step().get("do", ""), duty.job.riders.size(), duty.job.line])
	await shot("stop_wait")
	var eye := Camera3D.new()
	eye.fov = 60.0
	add_child(eye)
	var v := s.vehicle.global_transform
	var side := RoadCursor.side
	eye.global_position = v * Vector3(side * 6.5, 1.9, -float(s.vehicle.spec["length"]) * 0.5 - 3.0)
	eye.look_at(v * Vector3(side * 1.0, 1.1, -1.0))
	eye.make_current()
	if duty.job.use_label() == "Open the doors":
		duty.use()
	for i in 5:
		await shot("stop_%d" % i)
		await _wait(1.7)
	eye.queue_free()


func _end() -> void:
	Career.tidy_up()
	get_tree().quit()


## A yard from above its street and from behind. at: "x/z" of the place.
func _yard(s: DriveSession, at: String) -> void:
	var p := at.split("/")
	var link := s.acts.duty.link
	var best := {}
	var kinds: Array = [] if p.size() > 1 else [at] # a place, or the nearest of a kind
	var from := Vector2(p[0].to_float(), p[1].to_float()) if kinds.is_empty() else s.acts.duty.where()
	for f: Dictionary in link.places.facilities_near(from.x, from.y, 200.0 if kinds.is_empty() else 25000.0, kinds):
		if not String(f["kind"]) in ["bus_stop", "taxi_rank", "cafe"] and (best.is_empty() or float(f["dist"]) < float(best["dist"])):
			best = f
	if best.is_empty():
		print("no yard at ", at)
		return
	var yaw := float(best["yaw"])
	var front := Vector3(sin(yaw), 0.0, cos(yaw))
	var along := Vector3(-front.z, 0.0, front.x)
	var x := float(best["x"])
	var z := float(best["z"])
	s.take(func() -> Dictionary: return {"x": x + front.x * 5.0, "z": z + front.z * 5.0, "facing": -front, "lift": 1.0, "road": true})
	await _wait(9.0)
	var cam := Camera3D.new()
	add_child(cam)
	cam.far = 3000.0
	cam.fov = 62.0
	var far := maxf(float(best["w"]), float(best["d"]))
	for one: Array in [["front", front * (far * 0.5 + 26.0) + along * far * 0.35, 15.0], ["back", -front * (far * 0.5 + 24.0) - along * far * 0.4, 13.0], ["side", along * (far * 0.5 + 22.0) + front * far * 0.2, 9.0]]:
		var middle := Vector3(x - s.world.origin_x, float(best["y"]), z - s.world.origin_z)
		cam.position = middle + (one[1] as Vector3) + Vector3.UP * float(one[2])
		cam.look_at(middle)
		cam.make_current()
		await _wait(0.6)
		await shot("yard_%s_%d_%s" % [best["kind"], int(x), one[0]])
	cam.queue_free()
	await _wait(0.2)
