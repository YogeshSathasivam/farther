extends Node
## Jumps through the country over and over, changing vehicles on the way, and names what every long frame was
## busy with, in the dark and in sight.
##   tools/godot_run.sh 200 --windowed --resolution 1600x900 res://tests/probes/jump_probe.tscn -- [--jumps=10] [--over=50]

var main: Node
var probe := FrameProbe.new()
var _since := 0 # when the jump that is going on began
var _told := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(probe)
	probe.limit = Args.number("over", 50.0)
	probe.where = _where
	_run.call_deferred()


## A jump that takes long says what it waits for.
func _process(_dt: float) -> void:
	if _since == 0 or not is_instance_valid(main) or main.session == null or Time.get_ticks_msec() - _since < 4000 + _told * 1000 or _told >= 4:
		return
	_told += 1
	var w: World = main.session.world
	var many := {}
	for name in w.jobs.names():
		many[name] = int(many.get(name, 0)) + 1
	print("   waiting for %.1f s: %s, %d running, %d in all: %s, %s, the world %s, the drive %s" % [(Time.get_ticks_msec() - _since) / 1000.0, w.ready_report(), w.jobs._running, w.jobs.pending_count(), many, "in a hurry" if w.jobs.hurry else "at ease", "goes" if w.can_process() else "stands still", "goes" if main.session.can_process() else "stands still"])


func _where() -> String:
	var s: DriveSession = main.session if is_instance_valid(main) else null
	if s == null or main.loading != null:
		return "loading"
	return "IN SIGHT" if not s.fader.dark() else ("in the dark" if s.fader._rect.color.a > 0.95 else "half dark %.2f" % s.fader._rect.color.a)


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	main.heedless = true
	add_child(main)
	while main.menu == null:
		await get_tree().process_frame
	Settings.put_base("world/start", 0)
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	while main.session == null or main.loading != null:
		await get_tree().process_frame
	var s: DriveSession = main.session
	for i in int(Args.number("jumps", 10.0)):
		await get_tree().create_timer(1.5).timeout
		probe.reset()
		var id: String = VehicleSpecs.ORDER[(i * 5) % VehicleSpecs.ORDER.size()]
		var to := Vector3(s.world.origin_x + 4000.0 * cos(i * 1.7), 0.0, s.world.origin_z + 4000.0 * sin(i * 1.7))
		var from := Time.get_ticks_msec()
		_since = from
		_told = 0
		await s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, to), Vector3.FORWARD, 3000.0), id)
		_since = 0
		var took := Time.get_ticks_msec() - from
		await get_tree().create_timer(2.0).timeout
		print("jump %d to a %s, %.1f s in the dark, %d long frames" % [i + 1, id, took / 1000.0, probe.count])
		for line in probe.slow:
			print("      ", line)
	main.queue_free()
	await get_tree().process_frame
	get_tree().quit()
