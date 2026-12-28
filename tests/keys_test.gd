extends Node
## Drives a set course with key presses only, as a person does: keys are down or up, seen a moment late and changed
## a few times a second. Town corners, a roundabout, a lane change at 100, a slalom, a mountain bend, a U-turn and a
## parking bay. In rain and snow the driver goes as much slower as the grip is less. Then it presses single keys and measures how soon the car answers and how soon it is straight again.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/keys_test.tscn -- --vehicle=coupe [--stick] [--wet=1] [--snow=1] [--only=roundabout,lane] [--late=0.15] [--trace]

const TICKS := 120.0
var late := 0.12 # seconds between seeing and pressing
const THINK := 0.1 # seconds between one decision and the next
const KEYS := ["right", "left", "roundabout", "lane", "slalom", "bend", "bay"]
const NAMES := {"right": "a town corner to the right", "left": "a town corner to the left", "roundabout": "a roundabout", "lane": "a quick lane change",
	"slalom": "a slalom", "bend": "a mountain bend", "bay": "a parking bay"}

var failures := 0
var title := "KEYS"
var patience := 90.0 # seconds until a drive counts as not finished
var car: Vehicle
var driver: PlayerDriver
var stick := false # the same course with a stick, held as exactly as a thumb can
var t := 0.0
var grip := 1.0 # what rain or snow leaves of the grip


## A line to follow: points every half metre, the way the road runs there and how fast to be going.
class Line:
	var p: PackedVector2Array = [Vector2.ZERO]
	var way: PackedFloat64Array = [0.0]
	var fast: PackedFloat64Array = [0.0]
	var _to := 0.0

	func ahead(metres: float, speed: float) -> Line:
		return bend(0.0, metres, speed)

	## Turns by some degrees, right is positive, on a radius.
	func turn(degrees: float, radius: float, speed: float) -> Line:
		return bend(deg_to_rad(degrees), absf(deg_to_rad(degrees)) * radius, speed)

	func bend(by: float, metres: float, speed: float) -> Line:
		var n := maxi(int(roundf(metres * 2.0)), 1)
		for i in n:
			_to += by / n
			p.append(p[-1] + Vector2(sin(_to), -cos(_to)) * (metres / n))
			way.append(_to)
			fast.append(speed)
		return self

	## From side to side while going on: aside(share) gives metres to the right.
	func weave(metres: float, speed: float, aside: Callable) -> Line:
		var from := p[-1]
		var n := int(metres * 2.0)
		for i in range(1, n + 1):
			var side: float = aside.call(float(i) / n)
			var next := from + Vector2(side, -metres * i / n)
			_to = atan2(next.x - p[-1].x, -(next.y - p[-1].y))
			p.append(next)
			way.append(_to)
			fast.append(speed)
		_to = 0.0
		return self

	## No faster anywhere than can be braked for.
	func ease(slow: float, stop := false) -> Line:
		fast[0] = fast[1]
		if stop:
			fast[-1] = 0.0
		for i in range(p.size() - 2, -1, -1):
			fast[i] = minf(fast[i], sqrt(fast[i + 1] * fast[i + 1] + 2.0 * slow * p[i].distance_to(p[i + 1])))
		return self


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		print("  FAIL  ", what)
		failures += 1


func _tick(input: Dictionary) -> void:
	if stick:
		input["stick"] = true
	Controls.script_input = input
	await get_tree().physics_frame
	t += 1.0 / TICKS


## Degrees turned to the right since the start, and how fast, degrees a second.
func _heading() -> float:
	var b := car.global_transform.basis
	return -atan2(b.z.x, b.z.z)


func _yaw() -> float:
	return -car.angular_velocity.dot(car.global_transform.basis.y)


func _reset() -> void:
	car.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.05, 0.0)))
	driver.put(car.global_transform)
	for i in 30:
		await _tick({"steer": 0.0})


func _up_to(kmh: float) -> void:
	var began := t
	while car.speed_kmh() < kmh and t - began < 90.0:
		await _tick({"throttle": 1.0})
	await _hold_speed(kmh, 0.6, 0.0)


func _hold_speed(kmh: float, seconds: float, steer: float) -> void:
	for i in int(seconds * TICKS):
		await _tick({"throttle": _gas(kmh), "steer": steer})


func _gas(kmh: float) -> float:
	return clampf((kmh - car.speed_kmh()) * 0.4 + 0.1, 0.0, 1.0)


# --- One key at a time ---

## What a held key and a tap do at a speed.
func _answer(kmh: float) -> Dictionary:
	await _reset()
	await _up_to(kmh)
	var r := {"kmh": kmh, "up": 1.0}
	# Held for four seconds.
	var yaw := PackedFloat64Array()
	var bends := PackedFloat64Array()
	for i in int(4.0 * TICKS):
		await _tick({"throttle": _gas(kmh), "steer": 1.0})
		yaw.append(_yaw())
		r["up"] = minf(r["up"], car.global_transform.basis.y.y)
		bends.append(_yaw() / maxf(absf(car.speed), 0.5))
	var steady := 0.0
	for i in 60:
		steady += bends[bends.size() - 1 - i] / 60.0
	r["radius"] = 1.0 / maxf(steady, 0.0001)
	r["g"] = steady * car.speed * car.speed / 9.81
	# How soon it answers is measured against the second second: later on it has lost speed and turns tighter.
	steady = 0.0
	var settled := 0.0
	for i in range(int(1.2 * TICKS), int(2.2 * TICKS)):
		steady += bends[i] / TICKS
		settled += yaw[i] / TICKS
	r["half"] = _first(bends, steady * 0.5)
	r["most"] = _first(bends, steady * 0.9)
	r["over"] = (Array(yaw.slice(0, int(1.2 * TICKS))).max() as float) / maxf(settled, 0.001) - 1.0
	# Let go: until it goes straight, and how much further it has turned by then.
	var from := _heading()
	var was := _yaw()
	var straight := -1.0
	var back := 0.0
	for i in int(3.0 * TICKS):
		await _tick({"throttle": _gas(kmh), "steer": 0.0})
		if straight < 0.0 and absf(_yaw()) < was * 0.1:
			straight = i / TICKS
			r["on"] = rad_to_deg(angle_difference(from, _heading()))
		back = maxf(back, -_yaw())
	r["straight"] = straight
	r["back"] = rad_to_deg(back)
	if not r.has("on"):
		r["on"] = rad_to_deg(angle_difference(from, _heading()))
	# From one side straight to the other.
	await _hold_speed(kmh, 2.5, 1.0)
	var full := _yaw() / maxf(car.speed, 0.5)
	r["across"] = 9.0
	for i in int(4.0 * TICKS):
		await _tick({"throttle": _gas(kmh), "steer": -1.0})
		if -_yaw() / maxf(car.speed, 0.5) > full * 0.8:
			r["across"] = i / TICKS
			break
	await _hold_speed(kmh, 3.0, 0.0)
	# A short tap: how far it changes the way the car goes.
	for long: float in [0.1, 0.25]:
		from = _heading()
		await _hold_speed(kmh, long, 1.0)
		await _hold_speed(kmh, 2.0, 0.0)
		r["tap%d" % int(long * 100.0)] = rad_to_deg(angle_difference(from, _heading()))
	return r


func _first(a: PackedFloat64Array, level: float) -> float:
	for i in a.size():
		if a[i] >= level:
			return i / TICKS
	return 9.0


# --- The course ---

func _heavy() -> bool:
	return float(car.spec["mass"]) > 5000.0


## Lines a careful driver of this vehicle would take, with the speeds.
func _line(kind: String) -> Line:
	var big := _heavy()
	var k := 1.0 / 3.6
	var slow := 2.2 if big else 3.5
	match kind:
		"right", "left":
			var way := 90.0 if kind == "right" else -90.0
			return Line.new().ahead(55.0, 50.0 * k).turn(way, 13.0 if big else 9.0, (17.0 if big else 23.0) * k).ahead(45.0, 45.0 * k).ease(slow)
		"roundabout":
			var ring := 20.0 if big else 15.0
			var speed := (22.0 if big else 28.0) * k
			return Line.new().ahead(45.0, 45.0 * k).turn(45.0, ring, speed).turn(-270.0, ring, speed).turn(45.0, ring, speed).ahead(45.0, 45.0 * k).ease(slow)
		"lane":
			return Line.new().ahead(60.0, 200.0 * k).weave(90.0 if big else 70.0, 200.0 * k, func(s: float) -> float: return 1.75 - 1.75 * cos(s * PI)).ahead(140.0, 200.0 * k)
		"slalom":
			var wide := 1.3 if big else 2.0
			return Line.new().ahead(40.0, (45.0 if big else 60.0) * k).weave(288.0, (45.0 if big else 60.0) * k, func(s: float) -> float: return wide * sin(s * TAU * 4.0) * smoothstep(0.0, 0.1, s) * smoothstep(1.0, 0.9, s)).ahead(60.0, 60.0 * k).ease(slow)
		"bend":
			return Line.new().ahead(60.0, 70.0 * k).turn(-180.0, 17.0 if big else 14.0, (23.0 if big else 31.0) * k).ahead(60.0, 60.0 * k).ease(slow)
		"bay":
			return Line.new().ahead(14.0, 12.0 * k).turn(90.0, 11.0 if big else 7.0, 9.0 * k).ahead(8.0 if big else 6.0, 8.0 * k).ease(1.2, true)
	return null


## Whoever steers with taps between posts meets them by chance a little early or late, and one hundredth of a second then
## changes the whole drive. So it is driven with several reaction times, and the middle one of every figure counts.
func _middle(kind: String) -> Dictionary:
	var usual := late
	var all: Array[Dictionary] = []
	for more: float in ([-0.02, -0.01, 0.0, 0.01, 0.02] if kind == "slalom" else [-0.02, 0.0, 0.02]):
		late = usual + more
		all.append(await _follow(kind))
	late = usual
	var half := all.size() / 2
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["far"] < b["far"])
	var r := all[half]
	for what: String in ["mean", "esc"]:
		var list := all.map(func(one: Dictionary) -> float: return one[what])
		list.sort()
		r[what] = list[half]
	return r


## Speed to begin with, km/h; 0 is from a standstill.
func _pace(kind: String) -> float:
	return (80.0 if _heavy() else 100.0) if kind == "lane" else 0.0


func _follow(kind: String) -> Dictionary:
	var line := _line(kind)
	for i in line.fast.size():
		line.fast[i] *= sqrt(grip)
	await _reset()
	if _pace(kind) > 0.0:
		var pace := _pace(kind) * sqrt(grip)
		await _up_to(pace)
		await _hold_speed(pace, 0.3, 0.0)
	var from := car.global_position
	var at := 0
	var r := {"far": 0.0, "sum": 0.0, "n": 0, "presses": 0, "esc": 0.0, "up": 1.0, "wrong": 0.0, "speed": 0.0}
	var waiting: Array[Dictionary] = []
	var now := {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	var think := 0.0
	var began := t
	var stand := 0.0
	var last := line.p.size() - 1
	var fixed := car.speed_kmh()
	while at < last - 1 and t - began < patience:
		var here := Vector2(car.global_position.x - from.x, car.global_position.z - from.z)
		while at < last and here.distance_to(line.p[at + 1]) <= here.distance_to(line.p[at]):
			at += 1
		var v := maxf(car.speed, 0.0)
		var off := (here - line.p[at]).dot(Vector2(cos(line.way[at]), sin(line.way[at])))
		r["far"] = maxf(r["far"], absf(off))
		r["sum"] += absf(off)
		r["n"] += 1
		r["esc"] += car.out[Vehicle.O_ESC] / TICKS
		r["up"] = minf(r["up"], car.global_transform.basis.y.y)
		think -= 1.0 / TICKS
		if think <= 0.0:
			think = THINK
			waiting.append({"at": t + late, "keys": _decide(line, at, here, v, now, kind, fixed)})
		while not waiting.is_empty() and float(waiting[0]["at"]) <= t:
			var next: Dictionary = waiting.pop_front()["keys"]
			if next["steer"] != now["steer"] and next["steer"] != 0.0:
				r["presses"] += 1
			now = next
		if Args.has("trace") and int(t * TICKS) % 12 == 0:
			print("    %5.2f s %5.1f km/h at %3d of %d, off %5.2f m, key %4.1f, wheel %5.2f, yaw %5.1f, to %4.1f km/h, lights %d" % [t - began, v * 3.6, at, last, off, now["steer"], car.in_steer, rad_to_deg(_yaw()), line.fast[at] * 3.6, int(car.out[Vehicle.O_ESC])])
		await _tick(now)
		if kind == "bay" and at > last / 2:
			stand = stand + 1.0 / TICKS if v < 0.15 else 0.0
			if stand > 0.4:
				break
	r["mean"] = float(r["sum"]) / maxf(r["n"], 1)
	r["time"] = t - began
	r["done"] = at >= last - 1 or kind == "bay"
	var end := Vector2(car.global_position.x - from.x, car.global_position.z - from.z)
	r["aside"] = absf((end - line.p[last]).dot(Vector2(cos(line.way[last]), sin(line.way[last]))))
	r["askew"] = absf(rad_to_deg(angle_difference(line.way[last], _heading())))
	r["short"] = absf((end - line.p[last]).dot(Vector2(sin(line.way[last]), -cos(line.way[last]))))
	return r


## Which keys a person would hold now. Somebody who knows the car can picture where it goes in the next second if
## they press left, right or nothing now and again in a moment, and does what stays nearest the line.
func _decide(line: Line, at: int, here: Vector2, v: float, now: Dictionary, kind: String, fixed: float) -> Dictionary:
	var keys := {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	var choices: Array[float] = [-1.0, 0.0, 1.0]
	if stick:
		choices = [-1.0, -0.5, -0.2, 0.0, 0.2, 0.5, 1.0]
	var lock := driver._useful_lock(maxf(v, 0.5))
	var rate := _winding(v)
	var least := INF
	for first in choices:
		for then in choices:
			var cost := _picture(line, at, here, maxf(v, 0.5), lock, rate, float(now["steer"]), first, then)
			cost += (0.005 if first != float(now["steer"]) else 0.0) + (0.0025 if first != then else 0.0) + 0.004 * (absf(first) + absf(then))
			if cost < least:
				least = cost
				keys["steer"] = first
	var fast := line.fast[mini(at + int(v * 2.0 * late) + 1, line.p.size() - 1)]
	if kind == "lane":
		keys["throttle"] = 1.0 if car.speed_kmh() < fixed else 0.0
	elif kind == "bay" and at >= line.p.size() - 4:
		keys["brake"] = 1.0 if v > 0.2 else 0.0
	else:
		keys["throttle"] = 1.0 if v < fast - 0.4 else 0.0
		keys["brake"] = 1.0 if v > fast + 0.7 else 0.0
	return keys


## How fast this driver knows the wheel to come round, share of the lock a second.
func _winding(v: float) -> float:
	var weight := float(car.spec.get("steer_feel", 0.35))
	return 0.8 * lerpf(PlayerDriver._along(PlayerDriver.wind[0], v), PlayerDriver._along(PlayerDriver.wind[1], v), weight) / (float(car.spec["lock_to_lock_deg"]) * 0.5)


## How far off the line the next second would be, squared metres on average.
func _picture(line: Line, at: int, here: Vector2, v: float, lock: float, rate: float, held: float, first: float, then: float) -> float:
	const STEP := 0.08
	const STEPS := 13
	var heading := _heading()
	var yaw := _yaw()
	var wheel := car.in_steer
	var most := 0.9 * 9.81 * float(car.spec.get("tyre_mu", 1.0)) / v
	var max_steer := deg_to_rad(float(car.spec["max_steer_deg"]))
	var follow := STEP / ((0.15 if _heavy() else 0.10) + v * 0.003)
	var tap := 1.0 if stick else PlayerDriver._along(PlayerDriver.TAP, v)
	var grow := PlayerDriver.grow_time(car.spec, v)
	var down := driver._held # a key asks for more the longer it is down
	var way := driver._held_way
	var last := line.p.size() - 1
	var cost := 0.0
	for n in STEPS:
		var time := n * STEP
		var key := held if time < late else (first if time < late + 0.24 else then)
		if signf(key) != way:
			way = signf(key)
			down = 0.0
		down += STEP
		wheel += clampf(key * lock * lerpf(tap, 1.0, smoothstep(0.0, grow, down)) - wheel, -rate * STEP, rate * STEP)
		var want := v * tan(wheel * max_steer) / float(car.spec["wheelbase"]) / (1.0 + v * v * 0.0006)
		yaw += (clampf(want, -most, most) - yaw) * follow
		heading += yaw * STEP
		here += Vector2(sin(heading), -cos(heading)) * v * STEP
		if n < 2:
			continue
		while at < last and here.distance_squared_to(line.p[at + 1]) < here.distance_squared_to(line.p[at]):
			at += 1
		var off := (here - line.p[at]).dot(Vector2(cos(line.way[at]), sin(line.way[at])))
		var askew := angle_difference(line.way[at], heading) * 2.5
		cost += off * off + askew * askew
	return cost / STEPS


## Turns round from a standstill: both keys held until it faces the other way.
func _round() -> Dictionary:
	await _reset()
	var began := t
	var left := 0.0
	var right := 0.0
	var turned := 0.0
	var was := _heading()
	while turned < PI * 0.97 and t - began < 40.0:
		await _tick({"throttle": 1.0 if car.speed_kmh() < 14.0 else 0.0, "steer": 1.0})
		turned += angle_difference(was, _heading())
		was = _heading()
		left = minf(left, car.global_position.x)
		right = maxf(right, car.global_position.x)
	var took := t - began
	for i in int(2.0 * TICKS):
		await _tick({"throttle": 1.0 if car.speed_kmh() < 20.0 else 0.0, "steer": 0.0})
	var tightest := 2.0 * float(car.spec["wheelbase"]) / tan(deg_to_rad(float(car.spec["max_steer_deg"])))
	return {"wide": right - left, "least": tightest, "time": took, "past": rad_to_deg(angle_difference(PI, _heading()))}


## Pulls away flat out with a corner held, and brakes hard in a bend: nothing may spin, lock or go straight on.
func _together() -> Dictionary:
	await _reset()
	var r := {"spin": 0.0, "slide": 0.0, "lock": 0.0, "tail": 0.0, "turned": 0.0}
	for i in int(4.0 * TICKS):
		await _tick({"throttle": 1.0, "steer": 1.0})
		for w in car.wheel_count:
			r["spin"] = maxf(r["spin"], car.wheel_value(w, Vehicle.W_SLIP_RATIO) if car.speed > 3.0 else 0.0)
		r["slide"] = maxf(r["slide"], _slide())
	await _hold_speed(50.0, 1.0, 0.0)
	await _up_to(60.0)
	var from := _heading()
	var began := t
	while car.speed > 1.5 and t - began < 12.0:
		await _tick({"brake": 1.0, "steer": 1.0})
		r["turned"] += rad_to_deg(angle_difference(from, _heading()))
		from = _heading()
		r["tail"] = maxf(r["tail"], _slide())
		for w in car.wheel_count:
			r["lock"] = maxf(r["lock"], -car.wheel_value(w, Vehicle.W_SLIP_RATIO) if car.speed > 4.0 else 0.0)
	r["stop"] = t - began
	return r


## A full stop from 80 km/h, straight on, with the brake held down: metres, and seconds with a wheel standing still.
func _stop() -> Dictionary:
	await _reset()
	await _up_to(80.0)
	var from := car.global_position
	var way := _heading()
	var r := {"locked": 0.0}
	var began := t
	while car.speed > 0.5 and t - began < 15.0:
		await _tick({"brake": 1.0})
		if car.speed > 3.0:
			for w in car.wheel_count:
				if car.wheel_value(w, Vehicle.W_SLIP_RATIO) < -0.6:
					r["locked"] += 1.0 / TICKS
					break
	r["metres"] = from.distance_to(car.global_position)
	r["askew"] = absf(rad_to_deg(angle_difference(way, _heading())))
	return r


## An old settings file may hold a key speed that can no longer be chosen.
func _old_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "key_steer_speed", 2.0)
	cfg.set_value("vehicle.bus", "controls.key_steer_speed", 0.4)
	Settings.read(cfg)
	check(is_equal_approx(Settings.base("controls/key_steer_speed"), 1.6), "a key speed of 200 % from an older version becomes 160 %")
	check(is_equal_approx(Settings.for_vehicle("bus", "controls/key_steer_speed"), 0.5), "and a vehicle's own 40 % becomes 50 %")
	Settings.clear_own("bus")
	Settings.put_base("controls/key_steer_speed", 1.0)


## How far the tail hangs out, degrees, measured over the rear axle.
func _slide() -> float:
	if car.speed < 3.0:
		return 0.0
	var b := car.global_transform.basis
	var rear := b.inverse() * (car.linear_velocity + car.angular_velocity.cross(b.z * float(car.spec["wheelbase"]) * 0.5))
	return absf(rad_to_deg(atan2(rear.x, absf(rear.z))))


func _run() -> void:
	await get_tree().process_frame
	late = Args.number("late", late)
	stick = Args.has("stick")
	if stick:
		Controls.script_input = {"stick": true}
		Controls._update_level()
	_tune(Args.text("tune", ""))
	grip = 1.0 - maxf(Args.number("wet", 0.0) * 0.3, Args.number("snow", 0.0) * 0.66)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20000.0, 1.0, 20000.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(shape)
	ground.set_meta("surface", 0)
	add_child(ground)
	_old_settings()
	var ids := VehicleSpecs.ORDER.duplicate()
	if Args.has("vehicle"):
		ids.assign(Args.text("vehicle").split(","))
	for id: String in ids:
		await _vehicle(id)
	var part := ["only", "tune", "late"].any(func(o: String) -> bool: return Args.has(o))
	print(title, " TEST ", "FAILED (%d)" % failures if failures > 0 else ("PART ONLY, not the whole test" if part else "PASSED"))
	get_tree().quit(1 if failures > 0 else 0)


## Other figures for a try-out, such as --tune=wind0:900,800,600,400,300,200/grip:0.97
func _tune(what: String) -> void:
	for part in what.split("/", false):
		var name := part.get_slice(":", 0)
		var list: Array = Array(part.get_slice(":", 1).split(",")).map(func(x: String) -> float: return float(x))
		match name:
			"wind0": PlayerDriver.wind[0] = list
			"wind1": PlayerDriver.wind[1] = list
			"settle0": PlayerDriver.settle[0] = list
			"settle1": PlayerDriver.settle[1] = list
			"back0": PlayerDriver.settle_back[0] = list
			"back1": PlayerDriver.settle_back[1] = list
			"tap": PlayerDriver.TAP = list
			"grow0": PlayerDriver.GROW[0] = list
			"grow1": PlayerDriver.GROW[1] = list
			"grip": PlayerDriver.KEY_GRIP = list
			"slip": PlayerDriver.KEY_SLIP = list[0]
			"gas": PlayerDriver.EASE_GAS = list[0]
			"rear": PlayerDriver.EASE_REAR = list[0]
			"from": PlayerDriver.REAR_FROM = list[0]
			"rack": PlayerDriver.RACK_SHARE = list[0]
			"slow": PlayerDriver.SLOW_BACK = list[0]
			"across": PlayerDriver.ACROSS = list[0]


func _vehicle(id: String) -> void:
	car = Vehicle.new()
	add_child(car)
	car.setup(id)
	car.wetness = Args.number("wet", 0.0)
	car.snow_cover = Args.number("snow", 0.0)
	Settings.set_vehicle(id)
	driver = PlayerDriver.new()
	add_child(driver)
	driver.attach(car)
	await _reset()
	print("%s%s%s" % [id, ", with a stick" if stick else "", ", with %.0f%% of the grip" % (grip * 100.0) if grip < 1.0 else ""])
	var only := Args.text("only", "")
	if not stick and (only == "" or only == "answers"):
		var speeds: Array = [10.0, 20.0, 30.0, 50.0, 80.0, 120.0]
		if _heavy():
			speeds = [10.0, 20.0, 30.0, 50.0, 80.0]
		print("    km/h | held: half, 9/10 turning, tightest radius, pull, swings over | let go: straight, runs on, back | other side | tap 0.1 s, 0.25 s")
		for kmh: float in speeds:
			var r := await _answer(kmh)
			print("    %4.0f | %4.2f s  %4.2f s  %6.1f m  %4.2f g  %3.0f%% | %5.2f s %5.1f deg %4.1f deg/s | %4.2f s | %4.1f  %4.1f deg" % [kmh, r["half"], r["most"], r["radius"], r["g"], r["over"] * 100.0, r["straight"], r["on"], r["back"], r["across"], r["tap10"], r["tap25"]])
			_judge_answer(id, r)
	for kind: String in KEYS:
		if only == "" or kind in only.split(","):
			var r := await _middle(kind)
			print("    %-11s %5.1f s, off the line by %.2f m at most, %.2f on average, %d presses, stability control %.1f s%s" % [kind, r["time"], r["far"], r["mean"], r["presses"], r["esc"], ", stands %.2f m aside, %.1f deg askew" % [r["aside"], r["askew"]] if kind == "bay" else ""])
			_judge(id, kind, r)
	if only == "" or only == "round":
		var r := await _round()
		print("    U-turn      %5.1f s, %.1f m between the wheel tracks' middles (%.1f at the very least), %.1f deg past when let go" % [r["time"], r["wide"], r["least"], r["past"]])
		_judge_round(id, r)
	if only == "" or only == "together":
		var r := await _together()
		print("    both keys   pulling away: wheels slip %.2f, tail out %.1f deg; braking from 60 in a bend: %.1f s, turns %.0f deg, wheels slip %.2f; tail out %.1f deg" % [r["spin"], r["slide"], r["stop"], r["turned"], r["lock"], r["tail"]])
		_judge_together(id, r)
		r = await _stop()
		print("    brake       stops from 80 in %.1f m, wheels locked %.2f s, %.1f deg askew" % [r["metres"], r["locked"], r["askew"]])
		check(r["locked"] < 0.15 and r["askew"] < 4.0, "%s stops straight and without locking its wheels (%.2f s, %.0f degrees)" % [id, r["locked"], r["askew"]])
		if car.spec["assists"]["abs"] == 0.0 and grip > 0.5: # in snow it does not even get to 80 without the help
			Settings.put_base("drive/steer_assist", false)
			var alone := await _stop()
			Settings.put_base("drive/steer_assist", true)
			print("    without help %.1f m, wheels locked %.2f s" % [alone["metres"], alone["locked"]])
			check(alone["locked"] > 0.5, "%s: with the help off the wheels do lock" % id)
			check(r["metres"] < alone["metres"] * 1.1, "%s: the help does not cost much distance" % id)
	driver.queue_free()
	car.queue_free()
	await get_tree().process_frame


## The most that is allowed at each speed: seconds until the car half turns, seconds until it is straight again,
## degrees it runs on after the key is let go, degrees a tap of 0.1 s and one of 0.25 s turn it. First for cars, then
## for what weighs more than five tonnes. Before the steering was made new a hatchback at 20 km/h took 0.71 s, 1.30 s
## and ran on for 61 degrees; at 80 a tap of 0.25 s turned it by 20.
const MOST := {
	10.0: [[0.58, 0.85, 24.0, 3.0, 9.0], [1.00, 1.35, 30.0, 3.0, 9.0]],
	20.0: [[0.85, 1.05, 55.0, 3.5, 14.0], [1.15, 1.50, 58.0, 3.5, 9.0]],
	30.0: [[0.50, 0.80, 36.0, 4.0, 16.0], [0.85, 1.10, 32.0, 3.5, 9.0]],
	50.0: [[0.36, 0.60, 16.0, 4.5, 14.0], [0.65, 0.85, 16.0, 3.5, 9.0]],
	80.0: [[0.40, 0.55, 9.0, 2.5, 6.0], [0.70, 0.80, 9.0, 2.0, 4.0]],
	120.0: [[0.50, 0.65, 7.0, 1.5, 3.5], [0.8, 0.9, 7.0, 1.5, 3.5]]}
## How far off the line the course may be driven, metres at most and on average.
const OFF := {"right": [[1.2, 0.30], [2.6, 0.80]], "left": [[1.2, 0.30], [2.9, 0.85]], "roundabout": [[1.6, 0.35], [3.6, 0.90]],
	"lane": [[1.4, 0.45], [0.9, 0.30]], "slalom": [[2.2, 0.55], [0.9, 0.20]], "bend": [[1.5, 0.35], [2.0, 0.50]], "bay": [[1.5, 0.55], [2.4, 1.0]]}
## Vehicles that are meant to be harder: skinny tyres and nothing to help.
const HARDER := {"classic": 2.2}


func _judge_answer(id: String, r: Dictionary) -> void:
	var most: Array = MOST[float(r["kmh"])][1 if _heavy() else 0].map(func(x: float) -> float: return x / sqrt(grip))
	most[1] /= sqrt(grip) # to stop turning takes grip and nothing else
	most[2] /= sqrt(grip)
	var at := "%s at %.0f km/h: " % [id, r["kmh"]]
	check(r["half"] < most[0], at + "a held key turns it at once (%.2f s, at most %.2f)" % [r["half"], most[0]])
	check(r["straight"] >= 0.0 and r["straight"] < most[1], at + "straight soon after letting go (%.2f s, at most %.2f)" % [r["straight"], most[1]])
	check(r["on"] < most[2], at + "without running on (%.1f degrees, at most %.1f)" % [r["on"], most[2]])
	check(r["back"] < (5.0 if id != "lorry" else 9.0), at + "or swinging back (%.1f degrees a second)" % r["back"])
	check(r["over"] < 0.3 * HARDER.get(id, 1.0), at + "it does not turn in too far first (%.0f%%)" % (r["over"] * 100.0))
	check(r["tap10"] > -0.3 and r["tap10"] < most[3], at + "a tap is a small correction (%.1f degrees, at most %.1f)" % [r["tap10"], most[3]])
	check(r["tap25"] > 0.4 * grip and r["tap25"] < most[4], at + "a longer tap a bigger one (%.1f degrees, at most %.1f)" % [r["tap25"], most[4]])
	check(r["up"] > 0.96, at + "it stays level with the key held (%.0f degrees)" % rad_to_deg(acos(r["up"])))


func _judge(id: String, kind: String, r: Dictionary) -> void:
	var most: Array = OFF[kind][1 if _heavy() else 0]
	var slack: float = HARDER.get(id, 1.0) * (1.25 if stick else 1.0) / sqrt(grip)
	check(r["done"], "%s gets round %s" % [id, NAMES[kind]])
	check(r["far"] < most[0] * slack and r["mean"] < most[1] * slack, "%s, %s: on the line (%.2f m off at most, %.2f on average; %.1f and %.2f allowed)" % [id, NAMES[kind], r["far"], r["mean"], most[0] * slack, most[1] * slack])
	check(r["up"] > 0.96, "%s, %s: stays on its wheels" % [id, NAMES[kind]])
	check(r["esc"] < 2.5, "%s, %s: the stability control has little to do (%.1f s)" % [id, NAMES[kind], r["esc"]])


func _judge_round(id: String, r: Dictionary) -> void:
	check(r["time"] < (8.0 if _heavy() else 5.0) / sqrt(grip) and r["wide"] < r["least"] * 1.35, "%s turns round in one go (%.1f s, %.1f m)" % [id, r["time"], r["wide"]])
	check(r["past"] < 32.0, "%s: and stops turning when let go (%.0f degrees past)" % [id, r["past"]])


func _judge_together(id: String, r: Dictionary) -> void:
	check(r["spin"] < 0.75, "%s pulls away flat out in a turn without spinning its wheels (%.2f)" % [id, r["spin"]])
	check(r["turned"] > 12.0, "%s still turns while it brakes hard (%.0f degrees)" % [id, r["turned"]])
	check(maxf(r["slide"], r["tail"]) < (16.0 if id != "classic" else 22.0) / sqrt(grip), "%s: the tail stays behind (%.0f degrees pulling away, %.0f braking)" % [id, r["slide"], r["tail"]])
	check(r["stop"] < (3.4 if _heavy() or id == "classic" else 2.8) / grip, "%s: and it does stop (%.1f s)" % [id, r["stop"]])
