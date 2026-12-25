extends Node
## Jumps through the country over and over, changing vehicles on the way, and names what every long frame was
## busy with, in the dark and in sight.
##   tools/godot_run.sh 200 --windowed --resolution 1600x900 res://tests/probes/jump_probe.tscn -- [--jumps=10] [--over=50]

var main: Node
var probe := FrameProbe.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(probe)
	probe.limit = Args.number("over", 50.0)
	probe.where = _where
	_run.call_deferred()


func _where() -> String:
	var s: DriveSession = main.session
	if main.loading != null or s == null:
		return "loading"
	return "IN SIGHT" if not s.fader.dark() else ("in the dark" if s.fader._rect.color.a > 0.95 else "half dark %.2f" % s.fader._rect.color.a)


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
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
		await s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, to), Vector3.FORWARD, 3000.0), id)
		var took := Time.get_ticks_msec() - from
		await get_tree().create_timer(2.0).timeout
		print("jump %d to a %s, %.1f s in the dark, %d long frames" % [i + 1, id, took / 1000.0, probe.count])
		for line in probe.slow:
			print("      ", line)
	main.queue_free()
	await get_tree().process_frame
	get_tree().quit()
