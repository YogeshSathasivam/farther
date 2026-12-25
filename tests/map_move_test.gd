extends Node
## How the full map moves under two fingers, a mouse, keys and by itself: feeds it what a Mac's trackpad sends, at
## 30, 60 and 120 pictures a second, and checks how far it goes, which way, that it never jumps and ends softly.

const MATE := Vector2(1120.0, 400.0) # where the pointer is

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  ok    " if ok else "  WRONG ", what)
	if not ok:
		failures += 1


func _ready() -> void:
	for rate: float in [30.0, 60.0, 120.0]:
		print("%d pictures a second" % rate)
		_two_fingers(rate)
		_pinch(rate)
		_wheel(rate)
		_mouse(rate)
		_keys(rate)
		_flight(rate)
	_same_at_any_rate()
	_events()
	await _list()
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(0 if failures == 0 else 1)


# --- What a trackpad sends ---

## [seconds, points] of two fingers that go along slowly, one or two points at a time.
static func slow() -> Array:
	var out: Array = []
	for i in 180:
		out.append([i / 120.0, Vector2(1.0 if i % 3 != 0 else 2.0, -1.0 if i % 2 == 0 else 0.0)])
	return out


## A quick flick: the fingers speed up and leave, and the system goes on sending ever smaller steps.
static func flick(way: Vector2) -> Array:
	var out: Array = []
	var t := 0.0
	for v: float in [2.0, 7.0, 16.0, 31.0, 48.0, 62.0, 70.0, 66.0]:
		out.append([t, (way * v).round()])
		t += 1.0 / 120.0
	t += 0.02 # a short gap before the glide begins
	var v := 62.0
	while v > 0.6:
		out.append([t, (way * v).round()])
		v *= 0.975
		t += 1.0 / 120.0
	return out


static func total(train: Array) -> Vector2:
	var sum := Vector2.ZERO
	for e: Array in train:
		sum += e[1]
	return sum


func _map(mpp: float = 5.0) -> MapMotion:
	var m := MapMotion.new()
	m.centre = Vector2(4000.0, -7000.0)
	m.mpp = mpp
	m.cross = Vector2(1000.0, 420.0)
	return m


## Plays a train and goes on for a second. Gives how far the map went in each picture, in points.
func _play(m: MapMotion, train: Array, rate: float, more: float = 1.0) -> Array[Vector2]:
	var steps: Array[Vector2] = []
	var next := 0
	var end: float = train[-1][0] + more
	for k in int(end * rate) + 1:
		while next < train.size() and float(train[next][0]) <= k / rate:
			m.pan(train[next][1])
			next += 1
		var was := m.centre
		m.step(1.0 / rate)
		steps.append((m.centre - was) / m.mpp)
	return steps


static func _longest(steps: Array[Vector2]) -> float:
	var most := 0.0
	for s in steps:
		most = maxf(most, s.length())
	return most


func _two_fingers(rate: float) -> void:
	var trains := {"slowly": slow(), "a flick down": flick(Vector2(0.0, 1.0)), "a flick to the left": flick(Vector2(-1.0, 0.0)), "a flick askew": flick(Vector2(0.8, -0.6))}
	for name: String in trains:
		var train: Array = trains[name]
		var m := _map()
		var from := m.centre
		var steps := _play(m, train, rate)
		var went := (m.centre - from) / m.mpp
		check(went.distance_to(total(train)) < 0.05, "%s: the map goes as far as the fingers, both ways (%.0f, %.0f points)" % [name, went.x, went.y])
		# Never more in one picture than came in by then.
		var due := Vector2.ZERO
		var next := 0
		var gone := Vector2.ZERO
		var worst := 0.0
		for k in steps.size():
			while next < train.size() and float(train[next][0]) <= k / rate:
				due += train[next][1]
				next += 1
			gone += steps[k]
			worst = maxf(worst, gone.distance_to(due))
		check(worst < 0.05, "%s: and is where they are in every picture" % name)
		check(steps[-1] == Vector2.ZERO and steps[-int(rate * 0.9)] == Vector2.ZERO, "%s: and adds no glide of its own" % name)
	var f := flick(Vector2.DOWN)
	var m := _map()
	var steps := _play(m, f, rate)
	var last := 0.0
	for s in steps:
		if s.length() > 0.0:
			last = s.length()
	check(last <= 3.0 * 120.0 / rate, "the glide ends softly (%.0f points in the last picture)" % last)
	# After the game has stood still, everything comes at once.
	m = _map()
	var from := m.centre
	for i in 100:
		m.pan(Vector2(0.0, 45.0))
	var most := 0.0
	var back := false
	for i in int(rate):
		var was := m.centre
		m.step(1.0 / rate)
		most = maxf(most, (m.centre - was).length() / m.mpp)
		back = back or m.centre.y < was.y
	check(most <= MapMotion.TOP_SPEED / rate + 0.1 and not back, "a hundred events at once do not make it jump (%.0f points at most in a picture)" % most)
	check(absf((m.centre - from).y / m.mpp - 4500.0) < 0.5, "but it still goes all the way")
	# Touching the trackpad ends whatever the map was doing by itself.
	m = _map()
	m.go(Vector2(90000.0, 0.0), 5.0)
	for i in 5:
		m.step(1.0 / rate)
	from = m.centre
	m.pan(Vector2(3.0, 0.0))
	m.step(1.0 / rate)
	m.step(1.0 / rate)
	check(absf((m.centre - from).x / m.mpp - 3.0) < 0.05, "two fingers stop a flight to a place")


func _pinch(rate: float) -> void:
	var m := _map()
	var place := m.to_world(MATE)
	var off := 0.0
	var steepest := 0.0
	var product := 1.0
	var next := 0
	for k in int(rate * 1.4):
		while next < 60 and next / 120.0 <= k / rate:
			var f := 1.0 + 0.022 * sin(PI * next / 60.0)
			product *= f
			m.pinch(f, MATE)
			next += 1
		var was := m.mpp
		m.step(1.0 / rate)
		off = maxf(off, m.to_screen(place).distance_to(MATE))
		steepest = maxf(steepest, absf(log(m.mpp / was)))
	check(absf(m.mpp * product / 5.0 - 1.0) < 0.002, "opening two fingers brings the map as much closer (%.2f times)" % product)
	check(off < 0.05, "and what is under the pointer stays there (%.3f points off)" % off)
	check(steepest < 0.022 * 120.0 / rate * 1.05, "and no picture zooms more than the fingers did (%.3f)" % steepest)
	# Two fingers that move and open together: at the end as if each event had been done by itself.
	m = _map()
	var exact := _map()
	next = 0
	var longest := 0.0
	for k in int(rate * 1.6):
		while next < 90 and next / 120.0 <= k / rate:
			var by := Vector2(6.0, -3.0) * sin(PI * next / 90.0)
			var f := 1.0 + 0.012 * sin(PI * next / 90.0)
			m.pan(by)
			m.pinch(f, MATE)
			exact.centre += by * exact.mpp
			var held := exact.to_world(MATE)
			exact.mpp /= f
			exact.centre = held - (MATE - exact.size * 0.5) * exact.mpp
			next += 1
		var seen := m.to_screen(m.to_world(Vector2.ZERO))
		var was := m.to_world(Vector2(800.0, 450.0))
		m.step(1.0 / rate)
		longest = maxf(longest, m.to_screen(was).distance_to(Vector2(800.0, 450.0)) + seen.length())
	check((m.centre - exact.centre).length() / m.mpp < 16.0 and absf(m.mpp / exact.mpp - 1.0) < 0.002, "moving and opening together ends where it should (%.1f points off)" % ((m.centre - exact.centre).length() / m.mpp))
	check(longest < 12.0 * 120.0 / rate, "without a jump (%.1f points in a picture)" % longest)


func _wheel(rate: float) -> void:
	var m := _map()
	var place := m.to_world(MATE)
	var off := 0.0
	var parts: Array[float] = []
	m.turn_wheel(-1.0, MATE)
	for k in int(rate):
		var was := m.mpp
		m.step(1.0 / rate)
		parts.append(absf(log(m.mpp / was)) / MapMotion.NOTCH)
		off = maxf(off, m.to_screen(place).distance_to(MATE))
	check(absf(5.0 / m.mpp - exp(MapMotion.NOTCH)) < 0.001, "a click of the wheel brings the map %.2f times closer" % (5.0 / m.mpp))
	check(parts[0] < 0.15 * 60.0 / rate + 0.02 and parts.max() < 0.1 * 60.0 / rate + 0.1, "softly (%.2f of it in the first picture, %.2f at most)" % [parts[0], parts.max()])
	check(off < 0.05, "towards the pointer")
	for i in 60:
		m.turn_wheel(3.0, MATE)
	var steepest := 0.0
	var before := m.mpp
	for k in int(rate):
		var was := m.mpp
		m.step(1.0 / rate)
		steepest = maxf(steepest, absf(log(m.mpp / was)))
	check(steepest <= MapMotion.TOP_ZOOM / rate + 0.001 and m.mpp / before < exp(MapMotion.MOST_WAITING) + 0.01, "spinning it does not make it run away (%.1f times)" % (m.mpp / before))
	for end: Array in [[9.0, m.widest], [-9.0, m.closest]]:
		for i in 12:
			m.turn_wheel(end[0], MATE)
			for k in int(rate * 0.4):
				m.step(1.0 / rate)
		check(is_equal_approx(m.mpp, end[1]), "the zoom ends at %.1f metres in a point" % float(end[1]))
		var at := m.centre
		m.turn_wheel(end[0], MATE)
		m.pinch(1.5 if float(end[0]) < 0.0 else 0.7, MATE)
		for k in int(rate * 0.5):
			m.step(1.0 / rate)
		check(m.centre == at, "and there it stays still")


func _mouse(rate: float) -> void:
	var m := _map()
	var at := Vector2(700.0, 300.0)
	var place := m.to_world(at)
	var off := 0.0
	m.grab(at)
	for k in int(rate * 0.4):
		at += Vector2(900.0, 500.0) / rate
		m.drag(at)
		if k == 3:
			m.pinch(1.3, Vector2(100.0, 100.0))
		m.step(1.0 / rate)
		off = maxf(off, m.to_screen(place).distance_to(at))
	check(off < 0.05, "what the mouse has taken hold of stays under it, also while zooming (%.3f points off)" % off)
	var from := m.centre
	m.let_go()
	var steps: Array[float] = []
	for k in int(rate * 3.0):
		var was := m.centre
		m.step(1.0 / rate)
		steps.append((m.centre - was).length() / m.mpp)
	check(absf(steps[0] * rate / Vector2(900.0, 500.0).length() - 1.0) < 0.09, "let go, it goes on as fast as the mouse did")
	var softer := true
	for i in range(1, steps.size()):
		softer = softer and steps[i] <= steps[i - 1] + 0.01
	var went := (from - m.centre).length() / m.mpp
	check(softer and steps[-1] == 0.0 and absf(went - Vector2(900.0, 500.0).length() / MapMotion.THROW_FADE) < 5.0, "and glides out (%.0f points)" % went)
	m.grab(at)
	m.drag(at + Vector2(300.0, 0.0))
	for k in int(rate * 0.3):
		m.step(1.0 / rate)
	from = m.centre
	m.let_go()
	m.step(1.0 / rate)
	check(m.centre == from, "held still before letting go, it stays")


func _keys(rate: float) -> void:
	var m := _map()
	var speeds: Array[float] = []
	var from := m.centre
	for k in int(rate * 1.6):
		m.hold(Vector2.RIGHT if k < rate else Vector2.ZERO, 0.0)
		var was := m.centre
		m.step(1.0 / rate)
		speeds.append((m.centre - was).length() / m.mpp * rate)
	var full := speeds[int(rate) - 1]
	check(absf(full - MapMotion.KEY_SPEED) < 5.0 and speeds[0] < full * 0.25 * 60.0 / rate and speeds[int(rate)] > full * 0.4, "keys start and stop the map softly (%.0f of %.0f points a second in the first picture)" % [speeds[0], full])
	check(speeds[-1] == 0.0 and absf((m.centre - from).x / m.mpp - MapMotion.KEY_SPEED) < 8.0, "and take it as far as they were held (%.0f points)" % ((m.centre - from).x / m.mpp))
	var place := m.to_world(m.cross)
	var parts: Array[float] = []
	for k in int(rate * 1.2):
		m.hold(Vector2.ZERO, 1.0 if k < rate * 0.5 else 0.0)
		var was := m.mpp
		m.step(1.0 / rate)
		parts.append(log(was / m.mpp) * rate)
	check(parts[0] < 0.25 * 60.0 / rate * MapMotion.KEY_ZOOM and parts[-1] == 0.0 and absf(log(5.0 / m.mpp) - MapMotion.KEY_ZOOM * 0.5) < 0.05, "triggers zoom softly too")
	check(m.to_screen(place).distance_to(m.cross) < 0.05, "about the cross")


func _flight(rate: float) -> void:
	var m := _map()
	var to := Vector2(9000.0, -4000.0)
	m.go(to, 2.0)
	var first := 0.0
	var most := 0.0
	var way := (to - m.to_world(m.cross)).length()
	for k in int(rate * 1.3):
		var was := m.to_world(m.cross)
		m.step(1.0 / rate)
		var now := m.to_world(m.cross).distance_to(was) / way
		first = now if k == 0 else first
		most = maxf(most, now)
	check(m.to_world(m.cross).distance_to(to) < 0.01 and m.mpp == 2.0, "a place picked is there in little more than a second")
	check(first < 0.02 * 60.0 / rate + 0.03 and most < 0.09 * 60.0 / rate, "softly (%.3f of the way in the first picture, %.3f at most)" % [first, most])
	for i in 3:
		m.nudge(Vector2(110.0, 0.0))
		for k in 3:
			m.step(1.0 / rate)
	for k in int(rate):
		m.step(1.0 / rate)
	check(m.to_world(m.cross).distance_to(to + Vector2(660.0, 0.0)) < 0.1, "three quick presses of a direction pad count as three")


func _same_at_any_rate() -> void:
	print("The same at any speed")
	var ends: Array[Vector2] = []
	for rate: float in [30.0, 60.0, 120.0]:
		var m := _map()
		for k in int(rate * 2.0):
			var t := k / rate
			m.hold(Vector2(1.0, 0.4) if t >= 0.2 and t < 0.9 else Vector2.ZERO, 0.0)
			if k == int(rate):
				m.turn_wheel(-2.0, MATE)
			m.step(1.0 / rate)
		ends.append(m.centre)
	var off := maxf(ends[0].distance_to(ends[2]), ends[1].distance_to(ends[2])) / 5.0
	check(off < 6.0, "keys and wheel end at the same place at 30, 60 and 120 pictures a second (%.1f points apart)" % off)


func _events() -> void:
	print("What the events mean")
	var pan := InputEventPanGesture.new()
	pan.delta = Vector2(12.0, -30.0)
	check(MapMotion.points_of(pan, 1.0) == Vector2(12.0, -30.0) and MapMotion.points_of(pan, 2.0) == Vector2(6.0, -15.0), "movement of the fingers follows the stretch of the interface")
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_UP
	e.factor = 0.1
	MapMotion._wheel_at = -1000
	var alone := MapMotion.clicks_of(e)
	e.factor = 0.03
	var small := MapMotion.clicks_of(e)
	e.factor = 44.0
	check(alone == 0.5 and is_equal_approx(small, 0.03) and MapMotion.clicks_of(e) == 3.0, "a slow click of a wheel counts, small parts stay small and a wild one is held back")


func _list() -> void:
	print("The list beside the map")
	var p := MapPanel.new()
	p.position = Vector2(24.0, 24.0)
	p.size = Vector2(380.0, 700.0)
	add_child(p)
	var pushed: Array[Vector2] = []
	p.pushed.connect(func(points: Vector2) -> void:
		pushed.append(points)
		p.push(points.y))
	var came := [0]
	p.gui_input.connect(func(e: InputEvent) -> void: came[0] += int(e is InputEventPanGesture))
	var items: Array[Dictionary] = []
	for i in 60:
		items.append({"name": "Place %d" % i, "line": "Town", "icon": "pin", "colour": Color.RED, "x": float(i), "z": 0.0, "dist": 100.0 * i, "data": {}})
	p.show_items(items)
	await get_tree().process_frame
	var sharp := get_viewport().get_final_transform().get_scale().x
	var sum := 0.0
	for e: Array in flick(Vector2.DOWN).slice(0, 40):
		var pan := InputEventPanGesture.new()
		pan.position = Vector2(200.0, 400.0) * sharp
		pan.delta = e[1] * sharp
		sum += (e[1] as Vector2).y
		Input.parse_input_event(pan) # the way a trackpad's come in
		if pushed.size() % 3 != 0:
			await get_tree().process_frame # sometimes several between two pictures
	await get_tree().process_frame
	await get_tree().process_frame
	check(came[0] == 80, "Godot still hands on every gesture twice (%d of 40); should this ever fail, take out MapMotion.is_echo" % came[0])
	check(pushed.size() == 40, "two fingers over the list are for the list")
	check(absf(p._scroll - minf(sum, p._end())) < 0.5, "and move it just as far (%.0f points)" % p._scroll)
	p.push(-99999.0)
	check(p._scroll == 0.0, "up to its first line")
	p.push(99999.0)
	check(p._scroll == p._end(), "and its last")
	p.queue_free()
