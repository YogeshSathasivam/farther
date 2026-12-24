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
var loading: LoadingScreen


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ui = CanvasLayer.new()
	ui.layer = 10
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	ui.add_child(UiNav.new())
	if DisplayServer.get_name() != "headless":
		ui.add_child(UiPictures.new())
	if Args.has("sim-wheel"):
		Controls.use_simulated_wheel(true)
	_apply_display()
	var pointer := Pointer.new()
	pointer.name = "Pointer"
	pointer.driving = func() -> bool:
		return session != null and overlay == null and pause == null and loading == null and not get_tree().paused
	add_child(pointer)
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
	else:
		var want := Args.text("menu", "wheel" if Args.has("wheel-test") else "title")
		var warm: WarmUp = null
		if DisplayServer.get_name() != "headless":
			warm = WarmUp.new()
			ui.add_child(warm)
			await warm.finished
		show_menu(want == "title")
		if warm != null:
			ui.move_child(warm, -1)
			warm.vanish()
		_open_named(want)
	director = Director.new()
	add_child(director)
	director.begin(self)


## For checks: --menu=title, main, garage, customise:wheels, setup, settings:Traffic, wheel,
## loading or pause, and begin, which starts a drive the way the menus do, opens straight at that screen.
func _open_named(want: String) -> void:
	var part := want.get_slice(":", 1) if want.contains(":") else ""
	match want.get_slice(":", 0):
		"setup":
			open_setup()
		"garage":
			open_garage()
		"customise":
			open_garage()
			(overlay as Garage).open_group(part)
		"settings":
			open_settings()
			var at := SettingsMenu.PAGES.find(part)
			if at >= 0:
				(overlay as SettingsMenu).show_page(at)
		"wheel":
			open_wheel_test()
		"loading":
			_show_loading({"scene": "world"})
			var t := create_tween()
			t.tween_property(loading, "progress", 0.9, 5.0)
		"begin":
			begin_drive({"scene": "world", "vehicle": Settings.v("drive/vehicle")})
		"pause":
			start_drive({"scene": "world", "vehicle": Settings.v("drive/vehicle")})
			get_tree().create_timer(Args.number("at", 3.0)).timeout.connect(_pause)


## Back to the menus. at_title starts with the name of the game and waits for a button.
func show_menu(at_title: bool = false) -> void:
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
	if menu != null:
		menu.queue_free()
	menu = MainMenu.new()
	menu.showroom = showroom
	menu.at_title = at_title
	ui.add_child(menu)
	menu.drive.connect(begin_drive)
	menu.wheel_test.connect(open_wheel_test)
	menu.settings.connect(open_settings)
	menu.setup.connect(open_setup)
	menu.garage.connect(open_garage)
	menu.quit.connect(quit_game)
	if showroom != null:
		if at_title:
			showroom.play(["title", "title_b", "title_c"])
		else:
			showroom.frame("main")


func _show_loading(opts: Dictionary) -> void:
	loading = LoadingScreen.new()
	loading.is_track = opts.get("scene", "world") == "track"
	loading.start = int(opts.get("start", Settings.base("world/start")))
	loading.vehicle = String(opts.get("vehicle", Settings.base("drive/vehicle")))
	ui.add_child(loading)


## Starts a drive from the menus: a loading screen covers the building of the world, and
## the car is held until the country around it is there.
func begin_drive(opts: Dictionary) -> void:
	if loading != null:
		return
	if DisplayServer.get_name() == "headless":
		start_drive(opts)
		return
	_show_loading(opts)
	loading.modulate.a = 0.0
	loading.stage = "Laying out the roads"
	var fade := create_tween()
	fade.tween_property(loading, "modulate:a", 1.0, 0.3)
	await fade.finished
	loading.progress = 0.2
	await get_tree().create_timer(0.25).timeout
	start_drive(opts)
	Controls.enabled = false
	session.driver.active = false
	session.hud.hidden_for_photo = true
	loading.progress = 0.45
	loading.stage = "Growing the country"
	var jobs: Variant = session.world.get("jobs")
	var most := 1.0
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 25000:
		await get_tree().process_frame
		if session == null or loading == null:
			return
		var left := float(jobs.pending_count()) if jobs != null else 0.0
		most = maxf(most, left)
		loading.progress = maxf(loading.progress, lerpf(0.45, 1.0, 1.0 - left / most))
		# A moment at least, so shaders and the first shadows are ready too.
		if left <= 0.0 and Time.get_ticks_msec() - from > 1200:
			break
	loading.progress = 1.0
	loading.stage = "Ready"
	await get_tree().create_timer(0.35).timeout
	if session == null or loading == null:
		return
	loading.finish()
	loading = null
	session.hud.hidden_for_photo = false
	session.driver.active = true
	Controls.enabled = true


func start_drive(opts: Dictionary) -> void:
	if overlay != null:
		overlay.queue_free()
		overlay = null
	if menu != null:
		menu.queue_free()
		menu = null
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
	if overlay != null or session == null or loading != null:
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
	if session == null or pause != null or loading != null:
		return
	session.driver.ffb.release(Controls.wheel)
	Controls.enabled = false
	get_tree().paused = true
	pause = PauseMenu.new()
	if session.acts != null:
		pause.trip_lines = session.acts.trip_lines()
		pause.trip = {"Distance": Activities.distance_text(session.acts.trip_distance), "Time": Activities.clock(session.acts.trip_time), "Top speed": Activities.speed_text(session.acts.trip_top), "Places found": str(session.acts.trip_places)}
	if session.world.has_method("describe"):
		pause.place = String(session.world.call("describe", session.vehicle.global_position)).to_upper()
	ui.add_child(pause)
	pause.resume.connect(_resume)
	pause.wheel_test.connect(open_wheel_test)
	pause.settings.connect(open_settings)
	pause.map.connect(open_drive_screen.bind("map"))
	pause.photo.connect(open_drive_screen.bind("photo"))
	pause.to_menu.connect(show_menu)
	pause.quit.connect(quit_game)


func _close_pause() -> void:
	if pause != null:
		pause.vanish()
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
	_set_under_overlay(false)
	screen.connect("closed", func() -> void:
		overlay = null
		_set_under_overlay(true)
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
	screen.closed.connect(func() -> void:
		overlay = null
		_set_under_overlay(true))
	screen.garage.connect(func() -> void:
		screen.vanish()
		overlay = null
		open_garage(true))
	screen.start.connect(func(opts: Dictionary) -> void:
		await begin_drive(opts))


## The garage; it goes back to the drive set-up when that is where it was opened from.
func open_garage(from_setup: bool = false) -> void:
	if overlay != null:
		return
	var screen := Garage.new()
	screen.showroom = showroom
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.closed.connect(func() -> void:
		overlay = null
		if from_setup:
			open_setup()
		else:
			_set_under_overlay(true))


func open_settings() -> void:
	if overlay != null:
		return
	var screen := SettingsMenu.new()
	screen.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.closed.connect(func() -> void:
		overlay = null
		_set_under_overlay(true))
	screen.open_wheel_test.connect(func() -> void: open_wheel_test.call_deferred())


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
		if shown:
			pause.come_back()
	elif menu != null and session == null:
		if shown:
			menu.come_back()
		else:
			menu.visible = false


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
