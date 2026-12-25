extends Node
## The career's screens with menu buttons alone, as on a gamepad: a licence, a vehicle, a part for it, selling
## with a second press, taking a job, and the same screens over a drive, with jobs and parking in free drive.
##   godot --headless --fixed-fps 60 --path . res://tests/career_ui_test.tscn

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
	for i in 3000:
		if not menu()._looking:
			break
		await get_tree().process_frame
	check(not menu()._looking and not c.at.is_empty(), "work is found from the menu, and a place to begin")
	var many := 0
	for t: String in menu()._board:
		many += (menu()._board[t] as Array).size()
	check(many >= 8, "%d offers near the start" % many)

	if not await go_to("Taxi"):
		check(false, "the taxi licence is on the list")
	await press("ui_accept")
	check(c.has_licence("taxi"), "a licence is bought with one press")
	await to_page("Dealer")
	var want := "coupe"
	var before := c.money
	check(await go_to(VehicleSpecs.get_spec(want)["name"]), "the dealer has the %s" % want)
	await press("ui_accept")
	check(not c.owns(want), "the first press only asks")
	await press("ui_accept")
	check(c.owns(want) and c.money == before - Economy.vehicle_price(want), "the second buys it for %s" % Economy.money(Economy.vehicle_price(want)))
	await to_page("Vehicles")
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
	await to_page("Home")
	check(await go_to("Start again"), "starting again is offered")
	await press("ui_accept")
	check(c.owns(want), "and asks first")

	await to_page("Jobs")
	var offer: Dictionary = (menu()._board["delivery"] as Array)[0]
	await go_to(String(offer["line"]))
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
	Career.tidy_up()
	print("CAREER SCREENS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)
