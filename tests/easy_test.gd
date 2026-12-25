extends "res://tests/keys_test.gd"
## Is every vehicle easy for a beginner? Somebody with a slow eye, up to a quarter of a second from seeing to pressing, who only presses left
## or right when the car is about to leave the line, drives all 13 on keys: a winding road, a town corner, a roundabout,
## a swerve at 80, a stop at a line, an emergency stop, backing into a space and pulling away uphill.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/easy_test.tscn -- [--vehicle=coupe,bus] [--wet=1] [--snow=1] [--stick]
## --only=road,swerve drives just those and --late, --far, --bear and --drift make another driver, to try figures out.
## --shift=0.005 presses every key that much later, to see how near a limit something is, --spec=rake:0.2/drag:1 changes the vehicle.

const TASKS := ["road", "right", "roundabout", "swerve"]
const TITLES := {"road": "a winding road", "right": "a town corner", "roundabout": "a roundabout", "swerve": "a swerve and back"}
## Metres off the line that are allowed at most and on average: cars, then what weighs more than five tonnes.
const FAR := {"road": [[2.8, 0.9], [1.7, 0.55]], "right": [[2.4, 0.5], [2.6, 0.8]], "roundabout": [[2.4, 0.65], [2.6, 0.9]], "swerve": [[1.9, 0.6], [1.1, 0.45]]}
const SLOPE := 0.12
## Seconds from seeing to pressing. The worst metre of one drive is mostly luck, a wink sooner or later moves it a long
## way, so each line is driven by three people and the one in the middle counts.
const LATE := 0.15

var who := ""


## Each drive begins with a new vehicle, at a new clock and on the same step of a picture, so that what was driven before
## cannot change it: a drive gives the same whatever else is asked for, and on a busy computer.
func _fresh() -> void:
	if car != null:
		driver.queue_free()
		car.queue_free()
		await get_tree().process_frame
	await get_tree().process_frame
	t = 0.0
	car = Vehicle.new()
	add_child(car)
	var spec := Upgrades.apply(VehicleSpecs.get_spec(who), car.fitted).duplicate(true)
	for part in Args.text("spec", "").split("/", false):
		spec[part.get_slice(":", 0)] = float(part.get_slice(":", 1))
	car.setup_from(who, spec)
	car.wetness = Args.number("wet", 0.0)
	car.snow_cover = Args.number("snow", 0.0)
	Settings.set_vehicle(who)
	driver = PlayerDriver.new()
	add_child(driver)
	driver.attach(car)


func _reset() -> void:
	await _fresh()
	await super._reset()


func _three(kind: String) -> Dictionary:
	var all: Array[Dictionary] = []
	for wink: float in ([0.0] if Args.has("late") else [-0.03, 0.0, 0.03]):
		late = Args.number("late", LATE) + Args.number("shift", 0.0) + wink
		all.append(await _follow(kind))
	late = Args.number("late", LATE) + Args.number("shift", 0.0)
	var out := all[0].duplicate()
	for key: String in ["far", "mean", "esc", "presses", "up", "time"]:
		var list := all.map(func(r: Dictionary) -> float: return float(r[key]))
		list.sort()
		out[key] = list[list.size() / 2]
	out["done"] = all.all(func(r: Dictionary) -> bool: return r["done"])
	return out


func _line(kind: String) -> Line:
	var big := _heavy()
	var k := 1.0 / 3.6
	var slow := 1.8 if big else 2.6
	match kind:
		"road":
			var v := (55.0 if big else 70.0) * k
			var l := Line.new().ahead(60.0, v)
			for b: Array in [[35.0, 140.0], [-50.0, 110.0], [30.0, 170.0], [-25.0, 220.0], [55.0, 120.0], [-40.0, 150.0]]:
				l = l.turn(b[0], b[1] * (1.15 if big else 1.0), v).ahead(25.0, v)
			return l.ease(slow)
		"right":
			return Line.new().ahead(55.0, 45.0 * k).turn(90.0, 14.0 if big else 10.0, (16.0 if big else 20.0) * k).ahead(45.0, 40.0 * k).ease(slow)
		"roundabout":
			var ring := 20.0 if big else 15.0
			var v := (20.0 if big else 24.0) * k
			return Line.new().ahead(45.0, 45.0 * k).turn(45.0, ring, v).turn(-270.0, ring, v).turn(45.0, ring, v).ahead(45.0, 45.0 * k).ease(slow)
		"swerve":
			var long := 52.0 if big else 40.0
			return Line.new().ahead(40.0, 200.0 * k).weave(long, 200.0 * k, func(s: float) -> float: return 1.3 - 1.3 * cos(s * PI)).ahead(12.0, 200.0 * k).weave(long, 200.0 * k, func(s: float) -> float: return -1.3 + 1.3 * cos(s * PI)).ahead(110.0, 200.0 * k)
	return null


## Left, right or nothing: whatever brings the car back when it is about to leave the line.
func _decide(line: Line, at: int, here: Vector2, v: float, _now: Dictionary, kind: String, fixed: float) -> Dictionary:
	var keys := {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	var far := maxf(5.0 if not _heavy() else 7.0, v * Args.number("far", 0.7))
	var to: int = mini(at + int(far * 2.0), line.p.size() - 1)
	var heading := _heading()
	var right := Vector2(cos(heading), sin(heading))
	var drift := _yaw() * far * Args.number("drift", 0.4)
	var miss := (line.p[to] - here).dot(right) - drift
	var bears := Args.number("bear", 0.4) + far * Args.number("bear2", 0.012)
	if stick:
		keys["steer"] = clampf(miss / (bears * 4.0), -1.0, 1.0)
	elif absf(miss) > bears:
		keys["steer"] = signf(miss)
	var fast := line.fast[mini(at + int(v * 2.0 * late) + 1, line.p.size() - 1)]
	if kind == "swerve":
		keys["throttle"] = 1.0 if car.speed_kmh() < fixed else 0.0
	else:
		keys["throttle"] = 1.0 if v < fast - 0.5 else 0.0
		keys["brake"] = 1.0 if v > fast + 0.9 else 0.0
	return keys


## Stops from 50 km/h at a line, with the key pressed and let go. Metres from the line, and how it felt.
func _at_the_line() -> Dictionary:
	await _reset()
	await _up_to(50.0 * sqrt(grip))
	var from := car.global_position
	var line := 45.0
	var a := 3.0 * grip
	var pressed: Array[float] = []
	var began := t
	var worst := 0.0
	var was := car.speed
	while t - began < 25.0:
		var left := line - from.distance_to(car.global_position)
		var v := maxf(car.speed, 0.0)
		var want := 1.0 if v * v > 2.0 * a * maxf(left, 0.05) or left < 0.3 else 0.0
		pressed.append(want)
		var brake: float = pressed[maxi(pressed.size() - 1 - int(late * TICKS), 0)]
		await _tick({"brake": brake, "throttle": 1.0 if brake == 0.0 and v < 2.0 and left > 1.0 else 0.0})
		worst = maxf(worst, (was - car.speed) * TICKS / 9.81)
		was = car.speed
		if car.speed < 0.08 and left < 6.0:
			break
	return {"off": line - from.distance_to(car.global_position), "g": worst}


func _emergency() -> Dictionary:
	await _reset()
	var pace := (80.0 if _heavy() else 100.0) * sqrt(grip)
	await _up_to(pace)
	var from := car.global_position
	var way := _heading()
	var began := t
	while car.speed > 0.3 and t - began < 20.0:
		await _tick({"brake": 1.0})
	return {"metres": from.distance_to(car.global_position), "askew": absf(rad_to_deg(angle_difference(way, _heading()))), "g": pow(pace / 3.6, 2.0) / 2.0 / 9.81 / maxf(from.distance_to(car.global_position), 0.1)}


## Backwards round a quarter circle into a space, slowly.
func _back() -> Dictionary:
	await _reset()
	var tight := float(car.spec["wheelbase"]) / tan(deg_to_rad(float(car.spec["max_steer_deg"])))
	var ring := maxf(tight * 1.5, 6.5)
	var line := Line.new().ahead(6.0, 1.4).turn(90.0, ring, 1.4).ahead(9.0, 1.4)
	var axle := Vector3(0.0, 0.0, float(car.axles[-1]["z"]))
	var from := car.global_transform * axle
	var turned := _heading() + PI
	var far := 0.0
	var sum := 0.0
	var n := 0
	var at := 0
	var began := t
	var now := 0.0
	var waiting: Array = []
	var last := line.p.size() - 1
	while at < last - 2 and t - began < 60.0:
		var p := car.global_transform * axle - from
		# Seen over the shoulder: forward is where the tail points.
		var here := Vector2(p.x, p.z).rotated(-turned)
		while at < last and here.distance_to(line.p[at + 1]) <= here.distance_to(line.p[at]):
			at += 1
		var off := (here - line.p[at]).dot(Vector2(cos(line.way[at]), sin(line.way[at])))
		far = maxf(far, absf(off))
		sum += absf(off)
		n += 1
		if n % 12 == 1:
			var v := maxf(absf(car.speed), 0.7)
			var look := 3.5 if not _heavy() else 5.0
			var goal := line.p[mini(at + int(look * 2.0), last)]
			var facing := _heading() + PI - turned
			var miss := (goal - here).dot(Vector2(cos(facing), sin(facing))) - 0.5 * _yaw() / v * look * look
			# Backing to its right, the wheel is turned to the car's own left.
			waiting.append([t + late, -signf(miss) if absf(miss) > 0.25 else 0.0])
		while not waiting.is_empty() and float(waiting[0][0]) <= t:
			now = waiting.pop_front()[1]
		await _tick({"brake": 1.0 if car.speed > -1.4 else 0.0, "steer": now})
	return {"done": at >= last - 2, "far": far, "mean": sum / maxi(n, 1), "askew": absf(rad_to_deg(angle_difference(_heading() + PI - turned, line.way[last]))), "time": t - began}


## Pulls away uphill after letting go of the brake for half a second.
func _uphill() -> Dictionary:
	await _fresh()
	var up := atan(SLOPE * (0.4 if grip < 0.5 else 1.0))
	var tilt := Basis(Vector3.RIGHT, up)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 900.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(shape)
	ground.transform = Transform3D(tilt, Vector3(4000.0, 200.0, 0.0))
	ground.set_meta("surface", 0)
	add_child(ground)
	await get_tree().physics_frame
	car.place(Transform3D(tilt, ground.position + tilt.y * 0.05))
	driver.put(car.global_transform)
	for i in 120:
		await _tick({"handbrake": 1.0})
	var from := car.global_position
	var ahead := -tilt.z
	var rolled := 0.0
	var began := t
	while t - began < 20.0 and car.speed_kmh() < 10.0 or t - began < 1.0:
		await _tick({"throttle": 1.0 if t - began > 0.5 else 0.0})
		rolled = maxf(rolled, -(car.global_position - from).dot(ahead))
	var r := {"rolled": rolled, "time": t - began, "askew": absf(rad_to_deg(_heading()))}
	ground.queue_free()
	return r


func _pace(kind: String) -> float:
	return (60.0 if _heavy() else 80.0) if kind == "swerve" else 0.0


func _vehicle(id: String) -> void:
	title = "EASY"
	patience = 180.0 # a lorry takes its time in snow
	late = Args.number("late", LATE) + Args.number("shift", 0.0)
	who = id
	await _fresh()
	var row := "%-10s" % id
	var took := ""
	var wide := 1.0 / sqrt(grip)
	for kind: String in (Args.text("only").split(",") if Args.has("only") else PackedStringArray(TASKS)):
		var r := await _three(kind)
		row += " | %4.2f %4.2f %3.1fs %2d" % [r["far"], r["mean"], r["esc"], r["presses"]]
		took += " %.0f" % r["time"]
		var most: Array = FAR[kind][1 if _heavy() else 0]
		check(r["done"] and r["far"] < most[0] * wide and r["mean"] < most[1] * wide, "%s, %s: near the line (%.2f m off at most, %.2f on average; %.1f and %.2f allowed; %.0f s)" % [id, TITLES[kind], r["far"], r["mean"], most[0] * wide, most[1] * wide, r["time"]])
		check(r["up"] > 0.95 and r["esc"] < 3.0, "%s, %s: calmly (%.1f s of stability control, leant %.0f degrees)" % [id, TITLES[kind], r["esc"], rad_to_deg(acos(r["up"]))])
	if Args.has("only"):
		print(row + " | seconds" + took)
		driver.queue_free()
		car.queue_free()
		car = null
		await get_tree().process_frame
		return
	var line := await _at_the_line()
	var hard := await _emergency()
	var back := await _back()
	var hill := await _uphill()
	print(row + " | %5.2f %4.2fg | %5.1f %4.2fg %3.0f° | %4.2f %4.2f %3.0f° | %4.2f %4.1fs" % [line["off"], line["g"], hard["metres"], hard["g"], hard["askew"], back["far"], back["mean"], back["askew"], hill["rolled"], hill["time"]])
	check(absf(line["off"]) < 1.5 * wide, "%s stops at a line (%.2f m from it)" % [id, line["off"]])
	check(hard["askew"] < 5.0 and hard["g"] > (0.5 if _heavy() or id == "classic" else 0.7) * grip, "%s: an emergency stop, short and straight (%.2f g, %.0f degrees askew)" % [id, hard["g"], hard["askew"]])
	check(back["done"] and back["far"] < (2.0 if _heavy() else 1.1) and back["askew"] < (20.0 if _heavy() else 10.0), "%s backs into a space (%.2f m off, %.0f degrees askew)" % [id, back["far"], back["askew"]])
	check(hill["rolled"] < 0.25 and hill["time"] < (12.0 if _heavy() else 6.0) / grip, "%s pulls away uphill (back %.2f m, 10 km/h after %.1f s)" % [id, hill["rolled"], hill["time"]])
	driver.queue_free()
	car.queue_free()
	car = null
	await get_tree().process_frame
