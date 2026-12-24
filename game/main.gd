extends Node
## Start of the game. Opens the menu, or goes straight into a drive when
## asked to on the command line (used for tests, screenshots and benchmarks).

var session: DriveSession
var director: Director


func _ready() -> void:
	get_tree().root.physics_object_picking = false
	if Args.has("sim-wheel"):
		Controls.use_simulated_wheel(true)
	if not Args.has("windowed") and Settings.v("graphics/fullscreen") and not Args.has("shots") and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	start_drive({
		"scene": Args.text("scene", "world"),
		"vehicle": Args.text("vehicle", Settings.v("drive/vehicle")),
	})
	director = Director.new()
	add_child(director)
	director.begin(self)


func start_drive(opts: Dictionary) -> void:
	if session != null:
		session.queue_free()
	session = DriveSession.new()
	session.name = "Session"
	add_child(session)
	session.start(opts)
