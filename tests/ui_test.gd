extends Node
## Finds its way through every screen with menu actions alone, as a gamepad would, and
## checks that something is always chosen, that every option answers and that back goes back.
##   godot --headless --fixed-fps 60 --path . res://tests/ui_test.tscn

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


func press(action: String, frames: int = 12) -> void:
	UiNav.press(action)
	await wait(frames)


func focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func key(code: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)
	await wait(20)


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await wait()
	check(main.menu != null and main.menu.at_title, "starts at the title")
	await press("ui_accept", 90)
	check(not main.menu.at_title and focus() is UiTile, "any button opens the menu, with a tile chosen")
	check((focus() as UiTile).title == "FREE DRIVE", "free drive is chosen first")
	await _setup()
	await press("ui_left")
	check((focus() as UiTile).title == "CAREER", "left moves to the career")
	await _career()
	await press("ui_right")
	await press("ui_right")
	check((focus() as UiTile).title == "GARAGE", "right moves on to the garage")
	await _garage()
	await press("ui_right")
	await press("ui_right")
	check((focus() as UiTile).title == "SETTINGS", "settings tile")
	await _settings()
	await press("ui_left")
	await press("ui_down")
	check((focus() as UiTile).title == "WHEEL", "down to the wheel")
	await press("ui_accept")
	check(main.overlay is WheelTest and focus() is UiButton, "wheel test opens with a button chosen")
	await press("ui_cancel", 30)
	check(main.overlay == null and focus() is UiTile, "back from the wheel test")
	await _arrow()
	await _drive()
	print("ui test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _garage() -> void:
	await press("ui_accept", 30)
	check(main.overlay is Garage and focus() is UiTile, "garage opens with a vehicle chosen")
	var g: Garage = main.overlay
	var was := String(Settings.base("drive/vehicle"))
	await press("ui_right")
	check(g._id != was, "right looks at another vehicle")
	await press("menu_y", 30)
	check(g.customising, "customise opens")
	for i in VehicleOptions.GROUPS.size():
		for row: Node in g._rows.get_children():
			(row as Control).grab_focus()
			await wait(2)
			await press("ui_right", 4)
			await press("menu_x", 4)
		check(focus() != null and g.is_ancestor_of(focus()), "customise %s" % VehicleOptions.GROUPS[i]["name"])
		await press("menu_page_right")
	g.open_group("paint")
	await wait()
	await press("ui_right")
	check(int(VehicleOptions.get_value(g._id, "drive/paint")) == 0, "a colour can be chosen")
	await press("menu_x")
	check(int(VehicleOptions.get_value(g._id, "drive/paint")) == -1, "and put back as built")
	await press("ui_cancel", 30)
	check(main.overlay == g and not g.customising and focus() is UiTile, "back to the row of vehicles")
	await press("ui_cancel", 30)
	check(main.overlay == null and String(Settings.base("drive/vehicle")) == was and focus() is UiTile, "back leaves the vehicle as it was")


func _career() -> void:
	await press("ui_accept", 30)
	check(main.overlay is CareerMenu, "the career opens")
	var c: CareerMenu = main.overlay
	for i in c.pages.size():
		await press("menu_page_right")
	check(c.page == 0, "its pages turn all the way round")
	await press("ui_cancel", 30)
	check(main.overlay == null and focus() is UiTile, "back from the career")


func _setup() -> void:
	await press("ui_accept", 30)
	check(main.overlay is DriveSetup and focus() is UiStrip, "drive set-up opens on the places")
	await press("ui_right")
	check(int(Settings.base("world/start")) == int(SettingsMenu.STARTS[1][0]), "right picks the next place")
	for start: int in UiPictures.PLACES:
		var name := UiPictures.place_name(start)
		check(UiPictures.exists(name) and UiPictures.small(name) != null and UiPictures.small(name).get_width() <= 480, "%s has a photograph, and a small one" % name)
	if DisplayServer.get_name() != "headless":
		check(UiPictures.named(UiPictures.place_name(-1)).get_width() > 480 or UiPictures._coming.size() > 0, "the large ones are read on a thread")
		await get_tree().create_timer(0.5).timeout
		check(UiPictures.named(UiPictures.place_name(int(Settings.base("world/start")))).get_width() > 480, "and the large one behind the page has come")
	var seen := {}
	for i in 6:
		seen[focus()] = true
		await press("ui_down")
	check(seen.size() == 6, "down reaches all six lines")
	await press("menu_y", 30)
	check(main.overlay is Garage, "the garage opens from here")
	await press("ui_accept", 40)
	check(main.overlay is DriveSetup and focus() is UiStrip, "and comes back here")
	await press("ui_cancel", 30)
	check(main.overlay == null and focus() is UiTile, "back to the menu")


func _settings() -> void:
	await press("ui_accept", 30)
	check(main.overlay is SettingsMenu, "settings open")
	var s: SettingsMenu = main.overlay
	for i in SettingsMenu.PAGES.size():
		var rows := 0
		var answered := 0
		for at in s._list.get_child_count():
			var r := s._list.get_child(at) as UiRow
			if r == null or r.kind in ["action", "key"]:
				continue
			r.grab_focus()
			await wait(1)
			rows += 1
			var was := r.value_text()
			await press("ui_right", 3)
			r = s._list.get_child(at) as UiRow
			if r.value_text() == was:
				await press("ui_left", 3)
				r = s._list.get_child(at) as UiRow
			if r.value_text() != was or r.kind == "text":
				answered += 1
			await press("menu_x", 3)
		check(rows == answered and focus() != null, "%s: %d of %d lines answer" % [SettingsMenu.PAGES[i], answered, rows])
		await press("menu_page_right")
	await press("ui_cancel", 30)
	check(main.overlay == null and focus() is UiTile, "back to the menu")


func _mouse(by: Vector2, at: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = by
	ev.screen_relative = by
	ev.position = at
	ev.global_position = at
	Input.parse_input_event(ev)
	await wait(4)


## The mouse arrow: there while the mouse is used, gone while anything else is.
func _arrow() -> void:
	await _mouse(Vector2(20, 0), Vector2(5, 5))
	check(Pointer.me.use == Pointer.Use.SHOWN, "moving the mouse shows the arrow")
	await press("ui_left")
	await key(KEY_LEFT)
	check(Pointer.me.use == Pointer.Use.HIDDEN, "keys put it away")
	await _mouse(Vector2(1, 0), Vector2(6, 5))
	check(Pointer.me.use == Pointer.Use.HIDDEN, "a nudge does not bring it back")
	var tile: UiTile = main.menu._tiles[2]
	var other: UiTile = main.menu._tiles[0]
	other.grab_focus()
	tile.mouse_entered.emit()
	check(focus() == other, "a mouse lying still chooses nothing")
	await _mouse(Vector2(30, 0), Vector2(8, 5))
	check(Pointer.me.use == Pointer.Use.SHOWN, "moving it does")
	tile.mouse_entered.emit()
	check(focus() == tile and tile.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "and pointing at a tile chooses it, with the lit arrow")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_LEFT_SHOULDER
	pad.pressed = true
	Input.parse_input_event(pad)
	await wait(4)
	check(Pointer.me.use == Pointer.Use.HIDDEN, "a gamepad puts it away")
	for look: String in ["plain", "lit", "down"]:
		var sharp := MenuArrow.picture(look, 2.0)
		check(sharp != null and sharp.get_width() == 68, "the %s arrow is drawn at twice the fineness" % look)
	other.grab_focus()


func _drive() -> void:
	Settings.put_base("world/start", 0)
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	await wait(60)
	check(main.session != null and main.menu == null and Controls.enabled, "a drive starts")
	for screen: Array in [["map", KEY_M], ["activities", KEY_TAB]]:
		await key(screen[1])
		check(main.overlay != null and get_tree().paused, "%s opens and time stops" % screen[0])
		await press("ui_cancel", 30)
		check(main.overlay == null and not get_tree().paused, "back to the drive")
	await key(KEY_ESCAPE)
	check(main.pause != null and focus() is UiButton, "escape pauses, with a button chosen")
	await press("ui_down")
	await press("ui_down")
	await press("ui_down")
	await press("ui_accept", 30)
	check(main.overlay is SettingsMenu and not main.pause.visible, "settings open from the pause menu")
	await press("ui_cancel", 30)
	check(main.overlay == null and main.pause != null and main.pause.visible and focus() is UiButton, "and go back to it")
	await key(KEY_ESCAPE)
	check(main.pause == null and not get_tree().paused and Controls.enabled, "escape resumes")
	main.open_drive_screen("photo")
	await wait()
	await press("menu_y")
	check(main.overlay is PhotoMode and focus() is UiRow, "photo mode and its panel")
	await press("ui_cancel")
	await press("ui_cancel", 30)
	check(main.overlay == null and not main.session.hud.hidden_for_photo, "back from photo mode")
	main.show_menu()
	await wait(60)
	check(main.menu != null and main.session == null and focus() is UiTile, "back to the main menu")
