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


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ui = CanvasLayer.new()
	ui.layer = 10
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	if Args.has("sim-wheel"):
		Controls.use_simulated_wheel(true)
	var unattended := Args.has("shots") or Args.has("quit") or Args.has("windowed")
	if not unattended and Settings.v("graphics/fullscreen") and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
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
	director = Director.new()
	add_child(director)
	director.begin(self)


func show_menu() -> void:
	get_tree().paused = false
	_close_pause()
	if session != null:
		session.queue_free()
		session = null
	Controls.enabled = false
	Controls.stop_force()
	if menu == null:
		menu = MainMenu.new()
		ui.add_child(menu)
		menu.drive.connect(start_drive)
		menu.wheel_test.connect(open_wheel_test)
		menu.settings.connect(open_settings)
		menu.quit.connect(quit_game)
	menu.visible = true


func start_drive(opts: Dictionary) -> void:
	if menu != null:
		menu.visible = false
	if session != null:
		session.queue_free()
	session = DriveSession.new()
	session.name = "Session"
	session.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(session)
	session.start(opts)
	Controls.enabled = true
	get_tree().paused = false


func _on_action(name: String) -> void:
	if name != "menu":
		return
	if overlay != null:
		return
	if session == null:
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


func _set_under_overlay(shown: bool) -> void:
	if pause != null:
		pause.visible = shown
	elif menu != null and session == null:
		menu.visible = shown


func quit_game() -> void:
	Controls.stop_force()
	Settings.save()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and session != null and not get_tree().paused and not Args.has("quit"):
		# Never leave the wheel pulling when the player has looked away.
		_pause()
