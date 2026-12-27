extends Node
## Opens every screen in turn, as a player with buttons would, and saves a picture of each, to be looked at.
##   tools/godot_run.sh 170 --windowed --resolution 1280x800 res://tests/probes/screens_look.tscn -- --defaults [--out=folder] [--part=menus|career|settings|drive]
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
	for i in 300:
		if main.session != null and main.menu == null and Controls.enabled:
			break
		await _wait(0.1)
	await _wait(4.0)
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
