extends Node
## Opens every screen in turn, as a player with buttons would, and saves a picture of each, to be looked at.
##   tools/godot_run.sh 170 --windowed --resolution 1280x800 res://tests/probes/screens_look.tscn -- --defaults [--out=folder] [--part=menus|career|settings|drive|pause|job]
##   gives tests/output/screen_<nn>_<name>.jpg

var main: Node
var n := 0


func _ready() -> void:
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _press(action: String, seconds: float = 0.5) -> void:
	for down: bool in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
		await get_tree().process_frame
	await _wait(seconds)


func _save(name: String) -> void:
	await Director.picture_ready(get_tree(), 4, true) # menus draw nothing while nothing moves
	var folder := Args.text("out", ProjectSettings.globalize_path("res://tests/output"))
	get_viewport().get_texture().get_image().save_jpg("%s/screen_%02d_%s.jpg" % [folder, n, name.to_lower().replace(" ", "_")], 0.92)
	n += 1


func _run() -> void:
	var c := Career.me()
	c.start_again()
	c.money = 40000
	c.xp = Economy.xp_for(5)
	Settings.put_base("world/start", 0)
	Settings.put_base("ui/text_scale", Args.number("text", 1.0))
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await _wait(3.0)
	while not main.find_children("*", "WarmUp", true, false).is_empty() or main.menu == null:
		await _wait(0.2)
	await _wait(2.0)
	await _save("title")
	await _press("ui_accept", 2.5)
	await _save("menu")
	var part := Args.text("part", "")
	if part in ["", "menus"]:
		await _menus()
	if part in ["", "career"]:
		await _career()
	if part in ["", "settings"]:
		await _settings()
	if part in ["", "drive"]:
		await _drive()
	if part in ["", "pause"]:
		await _pause()
	if part in ["", "job"]:
		await _job()
	print("SCREENS %d" % n)
	get_tree().quit()


func _menus() -> void:
	main.open_setup()
	await _wait(1.5)
	await _save("setup")
	await _press("ui_cancel", 1.0)
	main.open_garage()
	await _wait(4.0)
	await _save("garage")
	await _press("menu_y", 1.5)
	for i in VehicleOptions.GROUPS.size():
		await _save("customise " + String(VehicleOptions.GROUPS[i]["name"]))
		await _press("menu_page_right", 0.8)
	await _press("ui_cancel", 1.0)
	await _press("ui_cancel", 1.0)


func _career() -> void:
	n = 10
	main.open_career()
	await _wait(1.0)
	var menu: CareerMenu = main.overlay
	for i in 400:
		if not menu._looking:
			break
		await _wait(0.1)
	for i in menu.pages.size():
		await _save("career " + str(menu.pages[i]))
		await _press("menu_page_right", 0.8)
	await _press("ui_cancel", 1.0)


func _settings() -> void:
	n = 20
	main.open_settings()
	await _wait(1.0)
	for page: String in SettingsMenu.PAGES:
		await _save("settings " + page)
		await _press("menu_page_right", 0.7)
	await _press("ui_cancel", 1.0)
	main.open_wheel_test()
	await _wait(1.0)
	await _save("wheel")
	await _press("ui_cancel", 1.0)


func _drive() -> void:
	n = 30
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	await _wait(0.8)
	await _save("loading")
	await _on_the_road()
	await _save("drive")
	for kind: String in ["map", "activities", "photo", "album"]:
		main.open_drive_screen(kind)
		await _wait(2.5)
		await _save(kind)
		if kind == "photo":
			await _press("menu_y", 0.8)
			await _save("photo panel")
			await _press("ui_cancel", 0.5)
		await _press("ui_cancel", 1.0)


func _on_the_road() -> void:
	for i in 400:
		if main.session != null and main.menu == null and main.loading == null and Controls.enabled:
			break
		await _wait(0.1)
	await _wait(4.0)


func _pause() -> void:
	n = 40
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	await _on_the_road()
	main._pause()
	await _wait(1.0)
	await _save("pause")
	main._close_pause()
	await _wait(0.5)
	main.open_drive_screen("jobs")
	await _wait(6.0)
	await _save("jobs in free drive")
	await _press("menu_page_right", 1.0)
	await _save("parking in free drive")
	if await _choose("Parallel"):
		await _press("ui_accept", 4.0)
		await _save("parking challenge")


## The line of the open page that begins with these words.
func _choose(words: String) -> bool:
	for r: Node in main.overlay.find_children("*", "UiRow", true, false):
		if (r as UiRow).title.begins_with(words):
			(r as UiRow).grab_focus()
			await _wait(0.3)
			return true
	print("NOT FOUND: ", words)
	return false


func _job() -> void:
	n = 50
	var c := Career.me()
	main.open_career()
	await _wait(1.0)
	var menu: CareerMenu = main.overlay
	for i in 600:
		if not menu._looking:
			break
		await _wait(0.1)
	if await _choose("Taxi"):
		await _press("ui_accept", 1.5)
		await _save("licence")
		await _press("ui_accept", 1.0)
	for i in 600:
		if not menu._looking:
			break
		await _wait(0.1)
	await _press("menu_page_right", 0.8)
	var offer: Dictionary = (menu._board["delivery"] as Array)[0]
	if not await _choose(("Today's special: " if offer.get("special", false) else "") + String(offer["line"])):
		return
	await _press("ui_accept", 1.0)
	await _on_the_road()
	var duty: Duty = main.session.acts.duty
	for i in 100:
		if duty.job != null:
			break
		await _wait(0.1)
	await _save("job on the road")
	main.open_drive_screen("map")
	await _wait(2.5)
	await _save("map with a job")
	await _press("ui_cancel", 1.0)
	if main.overlay != null:
		await _press("ui_cancel", 1.0)
	main._on_action("activities")
	await _wait(1.5)
	for page: String in (main.overlay as CareerMenu).pages:
		await _save("job " + page)
		await _press("menu_page_right", 0.8)
	await _press("ui_cancel", 1.0)
	duty.job.complete()
	await _wait(1.5)
	await _save("paid")
	await _wait(3.0)
	await _save("paid later")
	print("MONEY %d" % c.money)
