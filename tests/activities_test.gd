extends Node
## Route guidance and activities, unattended: finds places, plans a route to one,
## lets autodrive follow it to the end, then runs a time trial and a delivery.
##   godot --headless --fixed-fps 30 --path . res://tests/activities_test.tscn -- [--start=5] [--minutes=12] [--verbose]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	var frames := int(seconds * Engine.physics_ticks_per_second)
	for i in frames:
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	var minutes := Args.number("minutes", 12.0)
	Traffic.apply_preset(Args.text("traffic", "empty"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 5))})
	var world: World = session.world
	world.sync_loading = true
	var nav := session.nav
	var acts := session.acts
	var said: Array = []
	acts.message.connect(func(text: String, _s: float) -> void:
		said.append(text)
		print("    says: ", text))
	await _wait(2.0)
	check(nav.on_road, "knows which road the car is on")

	# Places.
	var places: Array = []
	nav.places_found.connect(func(list: Array) -> void: places.assign(list))
	nav.find_places(7)
	for i in 300:
		await get_tree().process_frame
		if not places.is_empty():
			break
	check(places.size() >= 3, "found places nearby (%d)" % places.size())
	if places.is_empty():
		_end()
		return
	for p: Dictionary in places.slice(0, 5):
		print("    %s, %s, %.1f km" % [p["name"], PlaceNames.KINDS[p["type"]], p["dist"] / 1000.0])

	# A route to the nearest place at least 2 km off.
	var target: Dictionary = places[0]
	for p: Dictionary in places:
		if float(p["dist"]) > 2000.0:
			target = p
			break
	nav.go_to(target["cell"], target["name"], target["type"])
	for i in 600:
		await get_tree().process_frame
		if not nav.planning:
			break
	check(nav.has_route, "planned a route to %s (%s)" % [target["name"], nav.failed if nav.failed != "" else "%d roads, %.1f km" % [nav.route.size(), nav.route_length() / 1000.0]])
	if not nav.has_route:
		_end()
		return
	check(nav.route_length() < float(target["dist"]) * 3.0 + 3000.0, "the route is not absurdly long (%.1f km for %.1f km in a straight line)" % [nav.route_length() / 1000.0, target["dist"] / 1000.0])
	await _wait(1.0)
	check(nav.turn != "", "gives a direction: \"%s\" in %d m, %.1f km to go" % [nav.turn, int(nav.turn_dist), nav.remaining / 1000.0])

	# Follow it on autodrive.
	if Args.has("verbose"):
		var f := -session.vehicle.global_transform.basis.z
		print("    facing along the road: %.2f, cursor forward %s at %d of %d m, speed %.1f" % [nav.cursor.tangent().dot(f), nav.cursor.forward, int(nav.cursor.along()), int(nav.cursor.length()), session.vehicle.speed])
	session.driver.set_autodrive(true)
	var arrived := [false]
	nav.arrived.connect(func(_place: String) -> void: arrived[0] = true)
	var limit := minutes * 60.0
	var t := 0.0
	var last_print := 0.0
	var seen := 0
	print("    route: ", nav.route.map(func(l: Dictionary) -> String: return "%s %s" % [l["key"], "on" if l["forward"] else "back"]))
	while t < limit and not arrived[0]:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if nav.replans != seen:
			seen = nav.replans
			print("    new route at t=%d: %s" % [int(t), nav.replan_reason])
		if Args.has("verbose") and t - last_print > 20.0:
			last_print = t
			print("    t=%d  %.1f km to go, \"%s\" in %d m, %d km/h" % [int(t), nav.remaining / 1000.0, nav.turn, int(nav.turn_dist), int(session.vehicle.speed_kmh())])
	var replans := nav.replans
	check(arrived[0], "autodrive followed the route and arrived (%.0f s, %.1f km driven, %d new routes on the way)" % [t, acts.trip_distance / 1000.0, replans])
	check(replans == 0, "stayed on the planned route")
	check(not session.driver.autodrive_on, "autodrive switched off on arrival")
	check(acts.discovered(target["cell"]), "the place counts as discovered")

	# A time trial on the road we are on.
	await _wait(3.0)
	if nav.on_road and nav.cursor.length() >= 600.0:
		var ok := acts.start_trial()
		check(ok and acts.current == "trial", "time trial starts")
		await _wait(4.5)
		session.driver.set_autodrive(true)
		t = 0.0
		while t < 400.0 and acts.current == "trial":
			await get_tree().physics_frame
			t += 1.0 / Engine.physics_ticks_per_second
		var finished := false
		for text: String in said:
			if text.begins_with("Finished in"):
				finished = true
		check(finished, "time trial finished and was timed")
		session.driver.set_autodrive(false)
	else:
		print("    (road too short for a time trial here; skipped)")

	# To an airfield, a quarry or a circuit: the route ends at its gate, part of the way along a road.
	var sites: Array = []
	nav.landmarks_found.connect(func(list: Array) -> void: sites.assign(list))
	nav.find_landmarks(5)
	for i in 1500:
		await get_tree().process_frame
		if not sites.is_empty():
			break
	check(not sites.is_empty(), "found landmarks nearby (%d)" % sites.size())
	for s: Dictionary in sites.slice(0, 3):
		nav.go_to_landmark(s)
		for i in 900:
			await get_tree().process_frame
			if not nav.planning:
				break
		await _wait(0.5)
		var last: Dictionary = nav.route[-1] if nav.has_route else {}
		check(nav.has_route and last["key"] == s["key"], "route to %s ends on its own road" % s["name"])
		check(nav.remaining > float(s["dist"]) * 0.8 and nav.remaining < float(s["dist"]) * 4.0 + 4000.0, "    %.1f km to go for %.1f km in a straight line" % [nav.remaining / 1000.0, float(s["dist"]) / 1000.0])
		nav.clear_route()

	# To a filling station, as the map asks for one.
	var here := session.vehicle.global_position
	var pumps := world.places.facilities_near(here.x + world.origin_x, here.z + world.origin_z, 9000.0, ["fuel"])
	check(not pumps.is_empty(), "there is fuel within reach (%d)" % pumps.size())
	if not pumps.is_empty():
		var f: Dictionary = pumps[0]
		for one in pumps: # not the one it may have stopped beside: that way would be over at once
			if Vector2(float(one["x"]) - here.x - world.origin_x, float(one["z"]) - here.z - world.origin_z).length() > 600.0:
				f = one
				break
		nav.go_to_point({"x": f["x"], "z": f["z"], "name": f["name"], "kind": f["kind"], "road": f["road"], "along": f["along"], "side": f["side"]})
		for i in 900:
			await get_tree().process_frame
			if not nav.planning:
				break
		await _wait(0.5)
		check(nav.has_route and nav.route[-1]["key"] == f["road"], "the way to %s ends on its own road (%s)" % [f["name"], nav.failed if nav.failed != "" else "%.1f km" % (nav.remaining / 1000.0)])
		nav.clear_route()

	# A delivery starts and sets a route.
	await _wait(2.0)
	for i in 1500:
		await get_tree().process_frame
		if not (acts.duty.board.get("delivery", []) as Array).is_empty():
			break
	var started := acts.start_delivery()
	for i in 1500:
		await get_tree().physics_frame
		if acts.job == null or (nav.has_route and not nav.planning):
			break
	check(started and nav.has_route, "a delivery starts with a route (%s)" % (String(acts.job.line) if acts.job != null else "none offered"))
	check(acts.status_lines().size() >= 1, "the display shows the delivery")
	acts.cancel()
	check(acts.current == "" and not nav.has_route, "the delivery can be called off")

	var lines := acts.trip_lines()
	check(lines.size() >= 5 and acts.trip_distance > 500.0, "trip record kept: " + lines[0])
	_end()


func _end() -> void:
	print("ACTIVITIES TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)
