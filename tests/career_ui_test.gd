extends Node
## The career's screens with menu buttons alone, as on a gamepad: a licence, a vehicle, a part for it, selling
## with a second press, taking a job, and the same screens over a drive, with jobs and parking in free drive.
##   godot --headless --fixed-fps 60 --path . res://tests/career_ui_test.tscn

const Pace := preload("res://tests/pace.gd")
var failures := 0
var main: Node


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func wait(frames: int = 30) -> void:
	for i in frames:
		await get_tree().process_frame


func press(action: String, frames: int = 8) -> void:
	UiNav.press(action)
	await wait(frames)


func menu() -> CareerMenu:
	return main.overlay as CareerMenu


## Goes down the list until the line that begins with these words is chosen.
func go_to(words: String) -> bool:
	menu()._choose_first()
	await wait(4)
	for i in 60:
		var r := get_viewport().gui_get_focus_owner() as UiRow
		if r != null and r.title.begins_with(words):
			return true
		await press("ui_down", 3)
	return false


func to_page(name: String) -> void:
	for i in menu().pages.size():
		if String(menu().pages[menu().page]) == name:
			break
		await press("menu_page_right", 6)
	check(String(menu().pages[menu().page]) == name, "the %s page opens" % name)


## The running job as the display, the sat-nav and the map read it.
func _job_on_the_map(duty: Duty) -> void:
	var acts: Activities = main.session.acts
	var card := NavFace.job_card(acts)
	check(acts.job == duty.job and card.get("title", "") != "" and card.get("line", "") != "" and UiIcons.ART.has(String(card.get("icon", ""))), "the sat-nav reads the job: %s | %s | %s" % [card.get("title"), card.get("line"), card.get("pay_text")])
	var t: Dictionary = card.get("target", {})
	var stops: Array = duty.job.steps.slice(maxi(duty.job.at, 0)).filter(func(one: Dictionary) -> bool: return one.has("spot"))
	check(t.has("x") and not stops.is_empty() and is_equal_approx(float(t["x"]), float(stops[0]["spot"]["x"])) and is_equal_approx(float(t["z"]), float(stops[0]["spot"]["z"])), "and where it leads: %s" % t.get("name", "nowhere"))
	var hud: Control = main.session.hud
	check(String(hud._job.get("line", "")) == String(card["line"]), "the display shows the same")
	check(acts.job_offers().is_empty(), "nothing else is offered meanwhile")
	main.open_drive_screen("map")
	await wait(40)
	check(main.overlay is MapScreen, "the map opens with a job in hand")
	await press("ui_cancel", 30)


## Work on offer as the map lists it.
func _offers_on_the_map(duty: Duty) -> void:
	var began := Time.get_ticks_msec()
	while main.session.acts.job_offers().is_empty() and Time.get_ticks_msec() - began < 20000 * Pace.of_machine():
		await wait(5)
	print("    offers after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	var list: Array = main.session.acts.job_offers()
	var whole := not list.is_empty()
	for o: Dictionary in list:
		whole = whole and String(o.get("title", "")) != "" and String(o.get("line", "")) != "" and UiIcons.ART.has(String(o.get("icon", ""))) and o.get("x") is float and o.get("z") is float
	check(whole, "%d jobs are offered to the map, each with title, line, icon and place" % list.size())
	main.open_drive_screen("map")
	await wait(40)
	var m: MapScreen = main.overlay
	for i in MapPanel.KINDS.size():
		if MapPanel.KINDS[i][0] == "jobs":
			m.panel.kind = i
	m._fill()
	check(m.panel.items.size() == list.size(), "and the map's work list has them all")
	await press("ui_cancel", 30)
	if main.overlay != null:
		await press("ui_cancel", 30)
	check(main.overlay == null and duty.job == null, "looking takes nothing")


## The large half beside the dealer's list: the chosen vehicle, against the one in use.
func _comparison(c: Career, want: String) -> void:
	var stage := menu()._stage
	check(stage.visible and stage.id == want and stage.mode == "compare", "it is shown large, beside the list")
	check(stage.size.x > menu().content.size.x * 0.5, "on more than half of the width")
	var facts := CareerStage.compare(want, c.active, c)
	check(facts.size() == CareerStage.FACTS, "%d figures are compared" % facts.size())
	var mine: Dictionary = c.spec_of(c.active)["measured"]
	var other: Dictionary = c.spec_of(want)["measured"]
	for f: Dictionary in facts:
		if f["name"] == "Top speed":
			check(int(f["better"]) == int(signf(float(other["top"]) - float(mine["top"]))), "faster is better: %s and %s" % [f["a"], f["b"]])
		elif f["name"] == "Price when new":
			check(int(f["better"]) == int(signf(float(Economy.vehicle_price(c.active) - Economy.vehicle_price(want)))), "cheaper is better: %s and %s" % [f["a"], f["b"]])
	check(CareerStage.compare(want, want, c).all(func(f: Dictionary) -> bool: return f["better"] == 0), "a vehicle is no better than itself")


func _run() -> void:
	Traffic.apply_preset("empty")
	var c := Career.me()
	c.start_again()
	c.money = 40000
	c.xp = Economy.xp_for(5)
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await wait()
	await press("ui_accept", 30)
	main.open_career()
	await wait(20)
	check(menu() != null, "the career opens")
	var since := Time.get_ticks_msec()
	while menu()._looking and Time.get_ticks_msec() - since < 90000:
		await get_tree().process_frame
	print("    found after %.1f s" % ((Time.get_ticks_msec() - since) / 1000.0))
	check(not menu()._looking and not c.at.is_empty(), "work is found from the menu, and a place to begin")
	var many := 0
	for t: String in menu()._board:
		many += (menu()._board[t] as Array).size()
	check(many >= 8, "%d offers near the start" % many)

	if not await go_to("Taxi"):
		check(false, "the taxi licence is on the list")
	await press("ui_accept")
	check(c.has_licence("taxi"), "a licence is bought with one press")
	check(menu()._looking and menu()._board.is_empty(), "and the work is asked for again")
	check(is_instance_valid(menu()._reward), "and there is a moment for it")
	var money := c.money
	await press("ui_accept", 40)
	check(not is_instance_valid(menu()._reward) and menu() != null and c.money == money, "which any button ends, and does nothing else")
	c.money += int(Economy.LICENCES["lorry"]["price"])
	await to_page("Home")
	await go_to(String(Economy.LICENCES["lorry"]["name"]))
	await press("ui_accept")
	check(c.has_licence("lorry"), "the lorry licence is bought while the search is still going on")
	since = Time.get_ticks_msec()
	while menu()._looking and Time.get_ticks_msec() - since < 90000:
		await get_tree().process_frame
	check((menu()._board.get("truck", []) as Array).any(func(o: Dictionary) -> bool: return String(o.get("trailer", "")) != ""), "and there are trailers to pull at once")
	await to_page("Dealer")
	var want := "coupe"
	var before := c.money
	check(await go_to(VehicleSpecs.get_spec(want)["name"]), "the dealer has the %s" % want)
	_comparison(c, want)
	await press("ui_accept")
	check(not c.owns(want), "the first press only asks")
	await press("ui_accept")
	check(c.owns(want) and c.money == before - Economy.vehicle_price(want), "the second buys it for %s" % Economy.money(Economy.vehicle_price(want)))
	await to_page("Vehicles")
	await wait(30)
	check(not is_instance_valid(menu()._reward), "changing the page ends the moment as well")
	await go_to(VehicleSpecs.get_spec(want)["name"])
	await press("ui_accept", 12)
	check(menu()._open == want, "its own page opens")
	await go_to("Tyres")
	await press("ui_accept", 12)
	check(c.fitted(want, "tyres") == 1, "better tyres are fitted")
	check(float(c.spec_of(want)["tyre_mu"]) > float(VehicleSpecs.get_spec(want).get("tyre_mu", 1.0)), "and they grip better")
	await press("ui_cancel", 12)
	check(menu() != null and menu()._open == "", "back goes to the list of vehicles")
	await go_to(VehicleSpecs.get_spec("hatchback")["name"])
	await press("ui_accept", 12)
	await go_to("Sell it")
	await press("ui_accept")
	check(c.owns("hatchback"), "selling asks first")
	await press("ui_accept", 12)
	check(not c.owns("hatchback") and c.vehicles.size() == 1, "then the hatchback is sold")
	await go_to(VehicleSpecs.get_spec(want)["name"])
	await press("ui_accept", 12)
	await go_to("Sell it")
	await press("ui_accept")
	await press("ui_accept", 12)
	check(c.owns(want), "the last vehicle cannot be sold")
	await press("ui_cancel", 12)
	await to_page("Record")
	check(await go_to("Start again"), "starting again is offered")
	await press("ui_accept")
	check(c.owns(want), "and asks first")

	await to_page("Jobs")
	var offer: Dictionary = (menu()._board["delivery"] as Array)[0]
	check(await go_to(("Today's special: " if offer.get("special", false) else "") + String(offer["line"])), "the first delivery is on the board")
	await press("ui_accept", 90)
	check(main.overlay == null and main.session != null, "taking a delivery starts the drive")
	var duty: Duty = main.session.acts.duty
	for i in 600:
		if duty.job != null:
			break
		await get_tree().physics_frame
	check(duty.career == c and duty.job is DeliveryJob and duty.job.offer["id"] == offer["id"], "with that job")
	check(main.session.vehicle.spec_id == want and not duty.lent, "in the vehicle that is one's own")
	check(duty.where().distance_to(Vector2(c.at["x"], c.at["z"])) < 500.0, "at the place where it was offered")

	await _job_on_the_map(duty)
	main._on_action("activities")
	await wait(20)
	check(menu() != null and get_tree().paused, "the job button opens the career over the drive")
	await to_page("Home")
	await go_to("Call off")
	await press("ui_accept")
	check(duty.job != null, "calling off asks first")
	await press("ui_accept", 30)
	check(duty.job == null and main.overlay == null and not get_tree().paused, "and then goes back to the road")
	var kept := Career._read(c.path)
	check(int(kept.get("money", -1)) == c.money, "the money is on file")
	main.show_menu()
	await wait(40)

	print("free drive")
	var worth := c.money
	main.begin_drive({"scene": "world", "vehicle": "hatchback"})
	await wait(60)
	duty = main.session.acts.duty
	check(duty.career == null, "free drive knows nothing of the career")
	for i in 2000:
		if not duty.board.is_empty():
			break
		await get_tree().process_frame
	await _offers_on_the_map(duty)
	main.open_drive_screen("jobs")
	await wait(20)
	check(menu() != null and menu().free and menu().pages.size() == 2, "jobs and parking can be done for fun")
	await to_page("Parking")
	await go_to("Parallel")
	await press("ui_accept", 60)
	check(duty.job is ParkingJob and main.overlay == null, "a parking challenge starts")
	for i in 40:
		await get_tree().physics_frame
	check(not duty.docking.is_empty() and duty.button_words()[0] != "", "with its guide, and the view from above on the button")
	duty.cancel()
	check(c.money == worth, "and the career's money stays as it was")
	main.show_menu()
	await wait(30)
	await _first_day(c)
	check(not Economy.as_player, "that was gone through to the end")
	Career.tidy_up()
	print("CAREER SCREENS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## What a player sees on the first day, with some trades still closed: nothing of those, and always something to do.
func _first_day(c: Career) -> void:
	print("a player's first day")
	Economy.as_player = true
	c.start_again()
	main.open_career()
	await wait(20)
	var since := Time.get_ticks_msec()
	while menu()._looking and Time.get_ticks_msec() - since < 90000:
		await get_tree().process_frame
	var hidden: Array[String] = []
	for id: String in Economy.CLOSED:
		hidden.append(String(Economy.LICENCES[id]["name"] if Economy.LICENCES.has(id) else Economy.TRADES[id]["name"]))
	for id: String in VehicleSpecs.ORDER:
		if Economy.closed(Economy.licence_of(id)):
			hidden.append(String(VehicleSpecs.get_spec(id)["name"]))
	for page: String in menu().pages.duplicate():
		await to_page(page)
		await wait(30)
		var rows := menu().find_children("*", "UiRow", true, false).filter(func(r: UiRow) -> bool: return r.is_visible_in_tree())
		check(not rows.is_empty() and get_viewport().gui_get_focus_owner() is UiRow, "%s: %d rows, one of them chosen" % [page, rows.size()])
		var wrong := rows.map(func(r: UiRow) -> String: return r.title).filter(func(t: String) -> bool: return t in hidden)
		check(wrong.is_empty(), "%s: nothing that is closed %s" % [page, wrong])
	await to_page("Home")
	if not menu()._has_work():
		c.money = 120
		menu()._refresh()
		await wait(10)
		var row := get_viewport().gui_get_focus_owner() as UiRow
		check(c.licence_on_credit() == "taxi" and row != null and row.value_text() == "Pay later", "without money for it either, it can be had and paid later")
		await press("ui_accept", 40)
		check(menu()._has_work() and c.licences.size() == 2, "without work for any licence, the first row of Home gets one: %s" % [c.licences])
		check(c.money == 120 and c.owed == int(Economy.LICENCES["taxi"]["price"]), "with %s owed and no money taken" % Economy.money(c.owed))
		await press("ui_accept", 40)
		await to_page("Record")
		await to_page("Home")
	await press("ui_accept", 60)
	check(main.session != null, "the first row of Home sets out")
	check(main.session != null and main.session.acts.duty.career != null, "in the career")
	Economy.as_player = false
	main.show_menu()
	await wait(30)
