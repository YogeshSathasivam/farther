extends Node
## How evenly the full map moves: feeds it a trackpad's events over a city and over country it has not drawn yet,
## and says how long pictures took and how much of that was the game's own work.
##   tools/godot_run.sh 170 --windowed --resolution 1600x900 res://tests/probes/map_motion.tscn -- --menu=none --quit=160 --start=7
## --divide=16 for a map that takes each point sixteen times (as before this was mended). --shots saves pictures. --only=card looks at the list of turns.

const RATE := 120.0 # events a second, as a Mac's trackpad sends them

var main: Node
var s: DriveSession
var _from := 0
var _work := PackedFloat32Array()
var _frames := PackedFloat32Array()
var _last := 0
var _long: PackedStringArray = []


class Mark extends Node:
	var tell: Callable

	func _process(_dt: float) -> void:
		tell.call()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	FrameProbe.on = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for last: bool in [false, true]:
		var m := Mark.new()
		m.process_priority = 100000 if last else -100000
		m.tell = _end if last else _begin
		add_child(m)
	_run.call_deferred()


func _begin() -> void:
	_from = Time.get_ticks_usec()
	_frames.append((_from - _last) / 1000.0)
	_last = _from
	FrameProbe._parts.clear()


func _end() -> void:
	_work.append((Time.get_ticks_usec() - _from) / 1000.0)
	if _work[-1] > 8.0 and _long.size() < 12:
		var text := "    %.1f ms:" % _work[-1]
		for what: String in FrameProbe._parts:
			if float(FrameProbe._parts[what]) > 0.3:
				text += " %s %.1f," % [what, FrameProbe._parts[what]]
		_long.append(text)


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	while main.menu == null:
		await _wait(0.2)
	Settings.put_base("world/start", int(Args.number("start", 7)))
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	while main.session == null or main.loading != null or main.session.vehicle == null:
		await get_tree().process_frame
	await _wait(2.0)
	s = main.session
	main.open_drive_screen("map")
	await _wait(2.0)
	var m: MapScreen = main.overlay
	var here := Vector2(s.vehicle.global_position.x + s.world.origin_x, s.vehicle.global_position.z + s.world.origin_z)
	var towns: Array = s.world.places.places_near(here.x, here.y, 15000.0)
	towns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["population"] > b["population"])
	var city := Vector2(towns[0]["x"], towns[0]["z"])
	print("window %s, picture of the map %s" % [get_window().size, m.painter.view.size])
	if Args.text("only") == "card":
		await _card(m, towns, here)
		get_tree().quit()
		return
	for look: Array in [["city, close", city, 0.8, 1800.0], ["city", city, 2.2, 2500.0], ["town and country", city, 6.0, 2500.0], ["region", city, 20.0, 2500.0]]:
		m._go(look[1], look[2])
		await _wait(5.0)
		await _train("still, %s" % look[0], m, 1.5, func(_t: float, _dt: float) -> Array: return [Vector2.ZERO, 1.0])
		var speed: float = look[3]
		await _train("circles, %s" % look[0], m, 4.0, func(t: float, dt: float) -> Array: return [Vector2.from_angle(t * 3.0) * speed * dt, 1.0])
	m._go(city + Vector2(9000.0, 9000.0), 3.0)
	await _wait(4.0)
	await _train("straight over new country", m, 5.0, func(_t: float, dt: float) -> Array: return [Vector2(3200.0, 1400.0) * dt, 1.0])
	m._go(city, 1.5)
	await _wait(5.0)
	await _train("zoom out and in, first time", m, 4.0, func(t: float, dt: float) -> Array: return [Vector2.ZERO, exp(-cos(t * PI * 0.5) * 2.2 * dt)])
	await _train("the same again", m, 4.0, func(t: float, dt: float) -> Array: return [Vector2.ZERO, exp(-cos(t * PI * 0.5) * 2.2 * dt)])
	await _train("both at once", m, 4.0, func(t: float, dt: float) -> Array: return [Vector2.from_angle(t * 3.0) * 1500.0 * dt, exp(-cos(t * PI * 0.5) * 2.2 * dt)])
	get_tree().quit()


## The turns of a long way, scrolled by two fingers to between two of them.
func _card(m: MapScreen, towns: Array, here: Vector2) -> void:
	towns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return here.distance_to(Vector2(a["x"], a["z"])) > here.distance_to(Vector2(b["x"], b["z"])))
	s.nav.go_to(towns[0]["cell"], towns[0]["name"], 0)
	await _wait(8.0)
	var at := get_viewport().get_final_transform() * m._card_rect().position + Vector2(100.0, 100.0)
	for i in 8:
		var pan := InputEventPanGesture.new()
		pan.position = at
		pan.delta = Vector2(0.0, 20.0 * get_viewport().get_final_transform().get_scale().x / DisplayServer.screen_get_max_scale())
		Input.parse_input_event(pan)
		await get_tree().process_frame
	await _wait(1.0)
	print("turns %d, scrolled past %.2f" % [m.route.turns.size(), m._steps_from])
	get_viewport().get_texture().get_image().save_png("res://tests/output/motion_card.png")


func _train(name: String, m: MapScreen, seconds: float, move: Callable) -> void:
	var began := Time.get_ticks_usec()
	var sent := 0
	var divide := Args.number("divide", DisplayServer.screen_get_max_scale() / get_viewport().get_final_transform().get_scale().x)
	_frames.clear()
	_work.clear()
	_long.clear()
	while true:
		var t := (Time.get_ticks_usec() - began) / 1000000.0
		if t > seconds:
			break
		while sent < int(t * RATE):
			var move_by: Array = move.call(sent / RATE, 1.0 / RATE)
			sent += 1
			if move_by[0] != Vector2.ZERO:
				var pan := InputEventPanGesture.new()
				pan.position = Vector2(get_window().size) * Vector2(0.62, 0.5)
				pan.delta = (move_by[0] as Vector2) / divide
				Input.parse_input_event(pan)
			if move_by[1] != 1.0:
				var pinch := InputEventMagnifyGesture.new()
				pinch.position = Vector2(get_window().size) * Vector2(0.62, 0.5)
				pinch.factor = move_by[1]
				Input.parse_input_event(pinch)
		await get_tree().process_frame
	var f := _frames.slice(2)
	var w := _work.slice(2)
	f.sort()
	w.sort()
	var late := 0
	for v in f:
		late += int(v > 16.7)
	print("%-32s %4d pictures: %5.1f ms middle, %5.1f in 99 of 100, %5.1f most, %d over 16.7; own work %.1f, %.1f, %.1f" % [name, f.size(), f[f.size() / 2], f[int(f.size() * 0.99)], f[-1], late, w[w.size() / 2], w[int(w.size() * 0.99)], w[-1]])
	for line in _long:
		print(line)
	if Args.has("shots"):
		get_viewport().get_texture().get_image().save_png("res://tests/output/motion_%s.png" % name.replace(" ", "_").replace(",", ""))
