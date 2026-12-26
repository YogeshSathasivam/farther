extends Node
## Drives fast through the open world in real time and says what the main thread did in the worst frames: how long each
## took by the clock, how much of it was its own work, and how long it waited for the threads that make the land.
## It measures and never fails. No window is needed, so it is only about the processor.
##   godot --headless --path . res://tests/cost_drive.tscn -- --start=0 --minutes=3 --style=1.5 [--traffic=empty]

const PACE := 60 # pictures a second

var _last := 0
var _own := 0
var _waited := 0
var _frames: Array = [] # [ms, ms at work, ms waited, second]
var _time := 0.0


func _ready() -> void:
	process_priority = -1000
	set_process(false)
	_run.call_deferred()


func _process(dt: float) -> void:
	_time += dt
	var now := Time.get_ticks_usec()
	var own := OwnTime.usec()
	var waited := OwnTime.waited()
	if _last > 0:
		_frames.append([(now - _last) / 1000.0, (own - _own) / 1000.0, (waited - _waited) / 1000.0, _time])
	_last = now
	_own = own
	_waited = waited


func _run() -> void:
	Engine.max_fps = PACE
	Traffic.apply_preset(Args.text("traffic", "empty"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 0))})
	var from := Time.get_ticks_msec()
	while not session.world.is_ready() and Time.get_ticks_msec() - from < 60000:
		await get_tree().process_frame
	session.driver.autodrive_on = true
	session.driver.autodrive.style = Args.number("style", 1.5)
	await get_tree().create_timer(5.0).timeout
	set_process(true)
	var top := 0.0
	var way := 0.0
	var until := Time.get_ticks_msec() + int(Args.number("minutes", 3.0) * 60000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().create_timer(0.5).timeout
		var v := session.vehicle.linear_velocity.length()
		top = maxf(top, v)
		way += v * 0.5
	set_process(false)
	_tell(way, top)
	session.queue_free()
	await get_tree().process_frame
	get_tree().quit()


func _tell(way: float, top: float) -> void:
	var name_ := Args.text("label", "drive")
	print("%s: %.1f km in %d frames, at most %d km/h" % [name_, way / 1000.0, _frames.size(), top * 3.6])
	for what: Array in [[0, "by the clock"], [1, "at work"], [2, "waiting for the land"]]:
		var one: Array = _frames.map(func(f: Array) -> float: return f[what[0]])
		one.sort()
		var sum := 0.0
		for ms: float in one:
			sum += ms
		var over := func(limit: float) -> int: return one.size() - one.bsearch(limit)
		print("   %-21s all %7.0f ms, one in a hundred %.1f, one in a thousand %.1f, longest %.1f; over 4 ms: %d, over 10: %d, over 25: %d, over 50: %d" % [what[1], sum, one[one.size() * 99 / 100], one[one.size() * 999 / 1000], one[-1], over.call(4.0), over.call(10.0), over.call(25.0), over.call(50.0)])
	_frames.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for f: Array in _frames.slice(0, 6):
		print("      %5.1f ms, %.1f at work, %.1f waiting for the land, at %.0f s" % f)
