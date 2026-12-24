extends Node
## Start of the game. Opens the menu, or goes straight into a drive when
## asked to on the command line (used for tests, screenshots and benchmarks).

var session: DriveSession
var director: Director
var ui: CanvasLayer
var menu: MainMenu
var pause: PauseMenu
var overlay: Control
var music: MusicPlayer
var showroom: Showroom
var graphics: GraphicsControl


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ui = CanvasLayer.new()
	ui.layer = 10
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	if Args.has("sim-wheel"):
		Controls.use_simulated_wheel(true)
	_apply_display()
	graphics = GraphicsControl.new()
	graphics.name = "Graphics"
	add_child(graphics)
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("graphics/"):
			_apply_display(key))
	Controls.action.connect(_on_action)
	if DisplayServer.get_name() != "headless":
		music = MusicPlayer.new()
		music.name = "Music"
		add_child(music)
		music.now_playing.connect(func(text: String) -> void:
			if session != null and session.hud != null:
				session.hud.say(text, 5.0))
	if Args.has("scene"):
		start_drive({"scene": Args.text("scene"), "vehicle": Args.text("vehicle", Settings.v("drive/vehicle"))})
	elif Args.has("wheel-test"):
		show_menu()
		open_wheel_test()
	else:
		show_menu()
	# For checks: --menu=setup, or --menu=settings:Traffic to open a page.
	var want := Args.text("menu", "")
	if want == "setup":
		open_setup()
	elif want.begins_with("settings"):
		open_settings()
		if overlay is SettingsMenu:
			var at := SettingsMenu.PAGES.find(want.get_slice(":", 1))
			if at >= 0:
				(overlay as SettingsMenu).show_page.call_deferred(at)
	director = Director.new()
	add_child(director)
	director.begin(self)


func show_menu() -> void:
	get_tree().paused = false
	_close_pause()
	if session != null:
		if session.acts != null:
			session.acts.finish()
		session.queue_free()
		session = null
	graphics.active = false
	Controls.enabled = false
	Controls.stop_force()
	Settings.set_vehicle("")
	if showroom == null and DisplayServer.get_name() != "headless":
		showroom = Showroom.new()
		add_child(showroom)
	if menu == null:
		menu = MainMenu.new()
		ui.add_child(menu)
		menu.drive.connect(start_drive)
		menu.wheel_test.connect(open_wheel_test)
		menu.settings.connect(open_settings)
		menu.setup.connect(open_setup)
		menu.quit.connect(quit_game)
	menu.visible = true


func start_drive(opts: Dictionary) -> void:
	if menu != null:
		menu.visible = false
	if session != null:
		session.queue_free()
	if showroom != null:
		showroom.queue_free()
		showroom = null
	session = DriveSession.new()
	session.name = "Session"
	session.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(session)
	session.start(opts)
	Controls.enabled = true
	get_tree().paused = false
	graphics.active = true
	graphics.message = session.hud.say
	graphics.drive_started()


func _on_action(name: String) -> void:
	if overlay != null or session == null:
		return
	if name in ["map", "activities", "photo"]:
		if not get_tree().paused:
			open_drive_screen(name)
		return
	if name != "menu":
		return
	if get_tree().paused:
		_resume()
	else:
		_pause()


func _pause() -> void:
	if session == null or pause != null:
		return
	session.driver.ffb.release(Controls.wheel)
	Controls.enabled = false
	get_tree().paused = true
	pause = PauseMenu.new()
	if session.acts != null:
		pause.trip_lines = session.acts.trip_lines()
	ui.add_child(pause)
	pause.resume.connect(_resume)
	pause.wheel_test.connect(open_wheel_test)
	pause.settings.connect(open_settings)
	pause.to_menu.connect(show_menu)
	pause.quit.connect(quit_game)


func _close_pause() -> void:
	if pause != null:
		pause.queue_free()
		pause = null


func _resume() -> void:
	_close_pause()
	Controls.enabled = true
	get_tree().paused = false


func open_wheel_test() -> void:
	if overlay != null:
		return
	var screen := WheelTest.new()
	screen.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.closed.connect(func() -> void:
		overlay = null
		_set_under_overlay(true))


## Opens the map, the list of things to do or photo mode over a drive, which stands still meanwhile.
func open_drive_screen(kind: String) -> void:
	if overlay != null or session == null or session.nav == null:
		if session != null and session.hud != null and session.nav == null:
			session.hud.say("Only out in the world")
		return
	var screen: Control
	match kind:
		"map":
			var m := MapScreen.new()
			m.world = session.world
			m.nav = session.nav
			m.acts = session.acts
			m.vehicle = session.vehicle
			screen = m
		"activities":
			var a := ActivitiesMenu.new()
			a.nav = session.nav
			a.acts = session.acts
			a.open_map.connect(func() -> void: open_drive_screen.call_deferred("map"))
			a.open_photo.connect(func() -> void: open_drive_screen.call_deferred("photo"))
			screen = a
		"photo":
			var ph := PhotoMode.new()
			ph.session = session
			screen = ph
		_:
			return
	session.driver.ffb.release(Controls.wheel)
	Controls.enabled = false
	get_tree().paused = true
	overlay = screen
	ui.add_child(screen)
	screen.connect("closed", func() -> void:
		overlay = null
		if pause == null:
			Controls.enabled = true
			get_tree().paused = false)


func open_setup() -> void:
	if overlay != null:
		return
	var screen := DriveSetup.new()
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.vehicle_changed.connect(func(id: String, colour: Color) -> void:
		if showroom != null:
			showroom.show_vehicle(id, colour))
	screen.closed.connect(func() -> void:
		overlay = null
		_set_under_overlay(true))
	screen.start.connect(func(opts: Dictionary) -> void:
		overlay = null
		start_drive(opts))


func open_settings() -> void:
	if overlay != null or not ResourceLoader.exists("res://game/ui/settings_menu.gd"):
		return
	var screen: Control = load("res://game/ui/settings_menu.gd").new()
	screen.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.closed.connect(func() -> void:
		overlay = null
		_set_under_overlay(true))
	screen.connect("open_wheel_test", func() -> void: open_wheel_test.call_deferred())


func _apply_display(key: String = "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var unattended := Args.has("shots") or Args.has("quit") or Args.has("windowed")
	if (key == "" or key == "graphics/fullscreen") and not unattended:
		var full: bool = Settings.v("graphics/fullscreen")
		var now := DisplayServer.window_get_mode()
		if full != (now == DisplayServer.WINDOW_MODE_FULLSCREEN or now == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN):
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_WINDOWED)
	if key == "" or key == "graphics/vsync":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if Settings.v("graphics/vsync") and not unattended else DisplayServer.VSYNC_DISABLED)
	if key == "" or key == "graphics/max_fps":
		Engine.max_fps = 0 if unattended else int(Settings.v("graphics/max_fps"))


func _set_under_overlay(shown: bool) -> void:
	if pause != null:
		pause.visible = shown
	elif menu != null and session == null:
		menu.visible = shown


func quit_game() -> void:
	if session != null and session.acts != null:
		session.acts.finish()
	Controls.stop_force()
	Settings.save()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and session != null and not get_tree().paused and not Args.has("quit"):
		# Never leave the wheel pulling when the player has looked away.
		_pause()
