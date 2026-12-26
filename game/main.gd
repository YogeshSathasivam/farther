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
var heedless := false # for tests: goes on when another window comes to the front
var _pause_due := false
var slides: Slides # the photographs behind the title and the main menu
var fader := Fader.new()
var updater := Updater.new()
var _behind := CanvasLayer.new()
var _moving := false # between two screens: nothing else may be opened


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ui = CanvasLayer.new()
	ui.layer = 10
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	_behind.layer = 1
	add_child(_behind)
	add_child(fader)
	ui.add_child(UiNav.new())
	if DisplayServer.get_name() != "headless":
		ui.add_child(UiPictures.new())
	if Args.has("sim-wheel"):
		Controls.use_simulated_wheel(true)
		Controls.sim_wheel.hands_target_deg = Args.number("sim-wheel", 0.0) # --sim-wheel=130 holds it at 130 degrees
		Controls.sim_wheel.shifter_gear = int(Args.number("sim-gear", 0.0))
		Controls.sim_wheel.clutch = Args.number("sim-clutch", 0.0)
	_apply_display()
	var pointer := Pointer.new()
	pointer.name = "Pointer"
	pointer.driving = func() -> bool:
		return session != null and overlay == null and pause == null and loading == null and not get_tree().paused
	add_child(pointer)
	ui.add_child(MenuArrow.new())
	graphics = GraphicsControl.new()
	graphics.name = "Graphics"
	add_child(graphics)
	graphics.eased.connect(func(level: String) -> void:
		if session != null and session.hud != null:
			session.hud.say("Picture quality is now %s, so that the drive runs smoothly" % level.capitalize(), 6.0))
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("graphics/"):
			_apply_display(key))
	updater.name = "Updater"
	updater.driving = func() -> bool: return session != null or loading != null
	updater.good_moment = func() -> bool: return menu != null and menu.intro <= 0.0 and session == null and loading == null and overlay == null and not _moving
	updater.offer.connect(show_update)
	add_child(updater)
	Controls.action.connect(_on_action)
	if DisplayServer.get_name() != "headless":
		music = MusicPlayer.new()
		music.name = "Music"
		add_child(music)
		music.now_playing.connect(func(text: String) -> void:
			if session != null and session.hud != null:
				session.hud.say(text, 5.0))
	if not Args.has("scene") and DisplayServer.get_name() != "headless":
		Stock.begin(String(Settings.base("drive/vehicle")))
	if Args.has("scene"):
		start_drive({"scene": Args.text("scene"), "vehicle": Args.text("vehicle", Settings.v("drive/vehicle"))})
	else:
		var want := Args.text("menu", "wheel" if Args.has("wheel-test") else "title")
		var warm: WarmUp = null
		if DisplayServer.get_name() != "headless":
			_show_slides()
			warm = WarmUp.new()
			ui.add_child(warm)
			await warm.finished
		director = Director.new()
		add_child(director)
		if want in ["title", "main"]:
			show_menu(want == "title", warm)
		elif Args.has("behind"): # by way of the main menu
			director.begin(self)
			await show_menu(false, warm)
			await get_tree().create_timer(2.0).timeout
			_open_named(want)
			return
		else:
			# Straight to a screen, for checks: without the opening.
			_make_menu(false)
			if warm != null:
				ui.move_child(warm, -1)
				warm.vanish()
			_open_named(want)
		director.begin(self)
		return
	director = Director.new()
	add_child(director)
	director.begin(self)


## For checks: --menu=title, main, garage, customise:wheels, setup, settings:Traffic, wheel,
## loading or pause (with --behind by way of the main menu), and begin, which starts a drive the way the menus do, opens straight at that screen.
func _open_named(want: String) -> void:
	var part := want.get_slice(":", 1) if want.contains(":") else ""
	match want.get_slice(":", 0):
		"setup":
			open_setup()
		"garage":
			open_garage()
		"customise":
			await open_garage()
			(overlay as Garage).open_group(part)
		"settings":
			open_settings()
			var at := SettingsMenu.PAGES.find(part)
			if at >= 0:
				(overlay as SettingsMenu).show_page(at)
		"wheel":
			open_wheel_test()
		"career":
			open_career()
		"loading":
			_show_loading({"scene": "world"})
			var t := create_tween()
			t.tween_property(loading, "progress", 0.9, 5.0)
		"begin":
			begin_drive({"scene": "world", "vehicle": Settings.v("drive/vehicle")})
		"pause":
			while not Stock.ready(): # a frame at a time: standing still here would stop the thread as well
				await get_tree().process_frame
			start_drive({"scene": "world", "vehicle": Settings.v("drive/vehicle")})
			get_tree().create_timer(Args.number("at", 3.0)).timeout.connect(_pause)


## Back to the menus. at_title starts with the name of the game and waits for a button.
## A dark screen with the name covers everything until the last drive is put away and the first picture is there.
func show_menu(at_title: bool = false, cover: WarmUp = null) -> void:
	_close_pause()
	graphics.active = false
	Controls.enabled = false
	Controls.stop_force()
	if DisplayServer.get_name() == "headless":
		get_tree().paused = false
		if session != null:
			if session.acts != null:
				session.acts.finish()
			session.queue_free()
			session = null
		Settings.set_vehicle("")
		_make_menu(at_title)
		return
	_moving = true
	if cover == null:
		cover = WarmUp.new()
		cover.only_cover = true
		cover.saying = "Putting the car away"
		ui.add_child(cover)
		cover.modulate.a = 0.0
		var t := create_tween()
		t.tween_property(cover, "modulate:a", 1.0, 0.3)
		await t.finished
	cover.progress = 0.0
	get_tree().paused = false
	if session != null:
		if session.acts != null:
			session.acts.finish()
		var old := session
		session = null
		await Slices.clear(old)
	Settings.set_vehicle("")
	Stages.mark("menu begins")
	_make_menu(at_title, 1.0)
	Stages.mark("menu made")
	while not cover.name_whole() and loading == null:
		await get_tree().process_frame
	cover.name_taken = true
	_show_slides()
	var from := Time.get_ticks_msec()
	while slides != null and (not slides.ready_to_show or not UiPictures.resting()) and loading == null and Time.get_ticks_msec() - from < 4000:
		await get_tree().process_frame
	cover.progress = 1.0
	cover.vanish(0.9)
	if menu != null:
		menu.reveal()
	_moving = false


func _make_menu(at_title: bool, intro: float = 0.0) -> void:
	if menu != null:
		menu.queue_free()
	menu = MainMenu.new()
	menu.at_title = at_title
	menu.intro = intro
	ui.add_child(menu)
	menu.drive.connect(begin_drive)
	menu.career.connect(open_career)
	menu.wheel_test.connect(open_wheel_test)
	menu.settings.connect(open_settings)
	menu.setup.connect(open_setup)
	menu.garage.connect(open_garage)
	menu.quit.connect(quit_game)


## The photographs behind the menus. Nothing 3D is drawn while they are there, and nothing at all while nothing moves.
func _show_slides() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if slides == null:
		slides = Slides.new()
		_behind.add_child(slides)
	get_viewport().disable_3d = true
	_rest(true)


## At rest the game draws a new picture only when something on it has changed.
func _rest(on: bool) -> void:
	OS.low_processor_usage_mode = on and (not Args.has("bench") or Args.has("paced"))


## The studio, for the garage; the photographs wait meanwhile.
func _open_studio() -> void:
	if DisplayServer.get_name() == "headless" or showroom != null:
		return
	await fader.close()
	var from := Time.get_ticks_msec()
	if slides != null:
		slides.hold(true)
	get_viewport().disable_3d = false
	showroom = Showroom.new()
	add_child(showroom)
	showroom.frame("garage", true)
	for i in 3:
		await get_tree().process_frame
	if Args.has("warm-log"):
		print("the studio was dark for %d ms" % (Time.get_ticks_msec() - from))


func _close_studio() -> void:
	if showroom == null:
		return
	await fader.close()
	showroom.queue_free()
	showroom = null
	_show_slides()
	slides.hold(false)
	for i in 4:
		await get_tree().process_frame
	fader.open(0.4)


func _show_loading(opts: Dictionary) -> void:
	loading = LoadingScreen.new()
	loading.is_track = opts.get("scene", "world") == "track"
	loading.start = int(opts.get("start", Settings.base("world/start")))
	loading.vehicle = String(opts.get("vehicle", Settings.base("drive/vehicle")))
	ui.add_child(loading)


## Starts a drive from the menus: a loading screen covers the building of the world, piece by piece,
## and stays until everything is there and running evenly.
func begin_drive(opts: Dictionary) -> void:
	if loading != null:
		return
	if DisplayServer.get_name() == "headless" and not Args.has("slowly"):
		start_drive(opts)
		return
	var began := Time.get_ticks_msec()
	_show_loading(opts)
	var here := loading
	here.modulate.a = 0.0
	here.stage = "Setting off"
	graphics.active = false
	Controls.enabled = false
	var fade := create_tween()
	fade.tween_property(here, "modulate:a", 1.0, 0.35).set_trans(Tween.TRANS_SINE)
	await fade.finished
	Stages.tell("drive: asked for %.2f s ago, screen up" % ((Time.get_ticks_msec() - began) / 1000.0))
	await _leave_menus()
	Stages.mark("drive: menus put away")
	Stock.begin(String(opts.get("vehicle", Settings.v("drive/vehicle"))))
	while not Stock.ready():
		here.progress = Stock.share * 0.18
		here.stage = "Unpacking"
		await get_tree().process_frame
	Stages.mark("drive: stock ready")
	graphics.before_drive()
	session = _new_session()
	Stages.mark("drive: session made")
	here.stage = "Finding a road"
	await session.start_slowly(opts, func(share: float) -> void:
		here.progress = lerpf(0.18, 0.34, share))
	session.driver.active = false
	session.hud.hidden_for_photo = true
	graphics.drive_started()
	Stages.mark("drive: car on the road")
	var gate := ReadyGate.new()
	gate.graphics = graphics
	await gate.wait(session, func(share: float, what: String) -> void:
		here.progress = lerpf(0.34, 1.0, share)
		here.stage = what)
	here.progress = 1.0
	here.stage = "Ready"
	await here.arrived()
	here.finish()
	if Args.has("warm-log"):
		print("the drive was shown %.1f s after it was asked for" % ((Time.get_ticks_msec() - began) / 1000.0))
	loading = null
	Fades.watched = true
	Stock.let_go()
	UiPictures.let_go()
	session.hud.hidden_for_photo = false
	session.driver.active = true
	Controls.enabled = true
	graphics.active = true


## Puts away what was on the screen before a drive, without holding up a frame.
func _leave_menus() -> void:
	if overlay != null:
		overlay.queue_free()
		overlay = null
	if menu != null:
		menu.queue_free()
		menu = null
	get_tree().paused = false
	await get_tree().process_frame
	if slides != null:
		slides.queue_free()
		slides = null
	_rest(false)
	get_viewport().disable_3d = false
	if showroom != null:
		var room := showroom
		showroom = null
		await Slices.clear(room)
	if session != null:
		var old := session
		session = null
		await Slices.clear(old)


func _new_session() -> DriveSession:
	Fades.watched = false
	var s := DriveSession.new()
	s.name = "Session"
	s.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(s)
	return s


## Starts a drive at once, with nothing to cover it: for checks from the command line.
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
	if slides != null:
		slides.queue_free()
		slides = null
	_rest(false)
	get_viewport().disable_3d = false
	Stock.wait()
	session = _new_session()
	session.start(opts)
	Controls.enabled = true
	get_tree().paused = false
	graphics.active = true
	graphics.drive_started()


func _on_action(name: String) -> void:
	if overlay != null or session == null or loading != null:
		return
	if name != "menu" and session.fader.dark(): # on the way to another place; Esc is remembered, see _pause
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
	if session == null or pause != null or loading != null or _pause_due:
		return
	# On the way to another place the country is still being made, and a pause would stop that half way: the
	# dark would last, and then open on bare land. So it waits until the drive has arrived.
	_pause_due = true
	while session != null and (session.moving or session.fader.dark()):
		await get_tree().process_frame
	_pause_due = false
	if session == null or pause != null or loading != null or overlay != null:
		return
	session.driver.ffb.release(Controls.wheel)
	Controls.enabled = false
	get_tree().paused = true
	_still_road()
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


## Under the pages over a drive the road is one still picture, and nothing 3D is drawn.
func _still_road() -> void:
	Still.take(get_viewport())
	get_viewport().disable_3d = true
	_rest(true)


func _live_road() -> void:
	get_viewport().disable_3d = false
	_rest(false)


func _resume() -> void:
	_close_pause()
	_live_road()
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
		"activities" when session.acts.duty.career != null:
			var c := CareerMenu.new()
			c.duty = session.acts.duty
			screen = c
		"jobs":
			var c := CareerMenu.new()
			c.duty = session.acts.duty
			screen = c
		"activities":
			var a := ActivitiesMenu.new()
			a.open_jobs.connect(func() -> void: open_drive_screen.call_deferred("jobs"))
			a.nav = session.nav
			a.acts = session.acts
			a.open_map.connect(func() -> void: open_drive_screen.call_deferred("map"))
			a.open_photo.connect(func() -> void: open_drive_screen.call_deferred("photo"))
			a.open_album.connect(func() -> void: open_drive_screen.call_deferred("album"))
			screen = a
		"album":
			var al := AlbumScreen.new()
			al.album = session.acts.album
			screen = al
		"photo":
			var ph := PhotoMode.new()
			ph.session = session
			screen = ph
		_:
			return
	session.driver.ffb.release(Controls.wheel)
	Controls.enabled = false
	get_tree().paused = true
	if kind == "photo": # shows the road itself
		_live_road()
	elif pause == null:
		_still_road()
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.connect("closed", func() -> void:
		overlay = null
		if pause != null and kind == "photo":
			get_viewport().disable_3d = true # the picture taken before is still good
			_rest(true)
		_set_under_overlay(true)
		if pause == null:
			_live_road()
			Controls.enabled = true
			get_tree().paused = false)


func open_setup() -> void:
	if overlay != null or _moving:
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
	if overlay != null or _moving:
		return
	_moving = true
	_set_under_overlay(false)
	await _open_studio()
	var screen := Garage.new()
	screen.showroom = showroom
	overlay = screen
	ui.add_child(screen)
	fader.open()
	_moving = false
	screen.closed.connect(func() -> void:
		overlay = null
		_moving = true
		await _close_studio()
		_moving = false
		if from_setup:
			open_setup()
		else:
			_set_under_overlay(true))


## The career: work, vehicles of your own, the dealer and the record.
func open_career() -> void:
	if overlay != null or _moving:
		return
	var screen := CareerMenu.new()
	overlay = screen
	ui.add_child(screen)
	_set_under_overlay(false)
	screen.start.connect(begin_drive)
	screen.closed.connect(func() -> void:
		overlay = null
		_set_under_overlay(true))


func open_settings() -> void:
	if overlay != null or _moving:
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


## A new version of the game: over the title or the main menu, never over a drive.
func show_update() -> void:
	if slides != null:
		slides.hold(true)
	var screen := UpdateWindow.new()
	screen.updater = updater
	overlay = screen
	ui.add_child(screen)
	menu.set_process_input(false) # "any button" is meant for the window now
	screen.quit.connect(quit_game)
	screen.closed.connect(func() -> void:
		overlay = null
		menu.set_process_input(true)
		if slides != null:
			slides.hold(false)
		if not menu.at_title:
			menu.come_back())


func _apply_display(key: String = "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var unattended := Args.has("shots") or Args.has("quit") or Args.has("windowed")
	if (key == "" or key == "graphics/fullscreen") and not unattended:
		var full: bool = Settings.v("graphics/fullscreen")
		var now := DisplayServer.window_get_mode()
		if full != (now == DisplayServer.WINDOW_MODE_FULLSCREEN or now == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN):
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_WINDOWED)
	unattended = unattended and not Args.has("paced")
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
		if slides != null:
			slides.hold(not shown)
		if shown:
			menu.come_back()
		else:
			menu.visible = false


func quit_game() -> void:
	if session != null and session.acts != null:
		session.acts.finish()
	Controls.stop_force()
	Settings.save()
	if updater.closing(): # a new version goes in first; it closes the game by itself
		if session != null and not get_tree().paused:
			_still_road()
		get_tree().paused = true
		Controls.enabled = false
		var screen := UpdateWindow.new()
		screen.updater = updater
		screen.z_index = 100
		ui.add_child(screen)
		return
	get_tree().quit()


func _exit_tree() -> void:
	Stock.stop()
	SpeedBlur.let_go()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not get_tree().auto_accept_quit:
		quit_game()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and session != null and not get_tree().paused and not Args.has("quit") and not heedless:
		# Never leave the wheel pulling when the player has looked away.
		_pause()
