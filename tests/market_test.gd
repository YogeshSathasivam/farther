extends Node
## Work that is on offer, without driving: enough of it in several worlds, always the same for the same place and
## hours, new ones later, and lines of buses that make sense. And how parking is judged.
##   godot --headless --path . res://tests/market_test.tscn [-- --list]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	_judge()
	for number: int in [20261224, 7, 4711]:
		_world(number)
	Career.tidy_up()
	print("MARKET TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _judge() -> void:
	print("parking")
	var goal := Transform3D(Basis.looking_at(Vector3(1, 0, 0.4).normalized(), Vector3.UP), Vector3(40, 0, -12))
	var c := ParkingJudge.compare(goal, goal)
	check(ParkingJudge.accuracy(c) > 99.9 and absf(float(c["angle"])) < 0.01, "standing right on it is exact")
	check(ParkingJudge.medal(ParkingJudge.points(100.0, 20.0, 22.0, 0, false)) == 3, "and quick makes gold")
	check(ParkingJudge.points(100.0, 20.0, 22.0, 2, false) < 70.0, "two touches cost it")
	var fwd := -goal.basis.z
	var right := goal.basis.x
	var moved := goal.translated(right * 0.6 - fwd * 0.4)
	c = ParkingJudge.compare(moved, goal)
	check(absf(float(c["side"]) - 0.6) < 0.01 and absf(float(c["ahead"]) + 0.4) < 0.01, "sideways and lengthways are told apart")
	var turned := Transform3D(goal.basis.rotated(Vector3.UP, deg_to_rad(-20.0)), goal.origin)
	c = ParkingJudge.compare(turned, goal)
	check(absf(float(c["angle"]) - 20.0) < 0.1, "twenty degrees to the right are twenty degrees")
	check(ParkingJudge.accuracy(c) < 70.0, "and not exact")
	check(not ParkingJudge.inside(c, Vector2(1.8, 4.2), Vector2(2.6, 5.0)), "nor inside the lines")
	var back := Transform3D(goal.basis.rotated(Vector3.UP, PI), goal.origin)
	check(absf(float(ParkingJudge.compare(back, goal)["angle"])) > 179.0 and absf(float(ParkingJudge.compare(back, goal, true)["angle"])) < 0.1, "nose or tail first counts only where either will do")


func _world(number: int) -> void:
	var gen := WorldGen.new()
	gen.set_seed(number)
	var link := WorldLink.new(gen)
	var c := Career.new()
	c.xp = Economy.xp_for(5)
	for l: String in Economy.LICENCES:
		if not c.has_licence(l):
			c.licences.append(l)
	var home := link.first_spot()
	check(not home.is_empty(), "world %d: a place to begin at %s" % [number, "%d, %d" % [int(home["x"]), int(home["z"])] if not home.is_empty() else "?"])
	if home.is_empty():
		return
	var x := float(home["x"])
	var z := float(home["z"])
	var out := {}
	var slow := 0
	for trade: String in Economy.TRADES:
		var t := Time.get_ticks_msec()
		out[trade] = Market.ask(link, c, 9.0).find(trade, x, z, 5)
		slow = maxi(slow, Time.get_ticks_msec() - t)
		# A little way off, but on the same patch of the map.
		var near_x := x + (40.0 if fposmod(x / 1500.0 + 0.5, 1.0) < 0.5 else -40.0)
		var again := Market.ask(WorldLink.new(gen), c, 9.4).find(trade, near_x, z, 5)
		var ids := (out[trade] as Array).map(func(o: Dictionary) -> int: return int(o["id"]))
		var same := again.map(func(o: Dictionary) -> int: return int(o["id"]))
		ids.sort()
		same.sort()
		check(ids.size() >= 3, "%d offers for %s" % [ids.size(), trade])
		check(ids == same, "loading again brings the same ones")
		var later := Market.ask(link, c, 15.0).find(trade, x, z, 5).map(func(o: Dictionary) -> int: return int(o["id"]))
		later.sort()
		check(later != ids, "later in the day there are others")
		for o: Dictionary in out[trade]:
			if Args.has("list"):
				print("    %s | %s | %s | %.1f km | %s | %.1f km away" % [o["title"], o["line"], o["sub"], o["km"], Economy.money(o["pay"]), float(o["away"]) / 1000.0])
			if float(o["pay"]) < 60.0 or float(o["pay"]) / float(o["km"]) > 900.0 or String(o["line"]).contains("  ") or String(o["line"]).contains("null") or String(o["line"]).strip_edges() == "":
				check(false, "this one is odd: %s, %s, %.1f km, %d" % [o["title"], o["line"], o["km"], o["pay"]])
	for o: Dictionary in out["bus"]:
		var stops: Array = o.get("stops", [])
		check(stops.size() >= 3, "the line %s has %d stops" % [o["title"], stops.size()])
		var names := {}
		for s: Dictionary in stops:
			names[s["name"]] = true
		check(names.size() == stops.size(), "each with a name of its own")
		break
	print("    the slowest search took %d ms on its thread" % slow)
