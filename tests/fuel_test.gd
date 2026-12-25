extends Node3D
## What each vehicle uses on level ground: at a steady 50 and 90 km/h, in town with a stop every 300 m, standing
## still, and that an empty tank stops the engine pulling.
##   godot --headless --fixed-fps 30 --path . res://tests/fuel_test.tscn

var failures := 0
## Litres or kWh for 100 km that are right for a real one: [at 90 from, to].
const REAL := {"hatchback": [4.0, 8.0], "coupe": [5.0, 10.0], "supercar": [7.0, 15.0], "sedan_ev": [13.0, 24.0], "pickup": [7.0, 14.0], "truck": [14.0, 27.0], "muscle": [7.0, 14.0], "suv": [6.0, 13.0], "classic": [4.0, 9.0], "camper": [8.0, 17.0], "taxi": [4.0, 9.0], "bus": [18.0, 34.0], "lorry": [15.0, 32.0]}


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	# A long slab: the plane that is said to have no end stops after a kilometre.
	var slab := BoxShape3D.new()
	slab.size = Vector3(1200.0, 4.0, 14000.0)
	shape.shape = slab
	shape.position = Vector3(300.0, -2.0, -6500.0)
	body.add_child(shape)
	body.set_meta("surface", 0)
	add_child(body)
	# All of them at once, each in a lane of its own.
	var left := [VehicleSpecs.ORDER.size()]
	for i in VehicleSpecs.ORDER.size():
		_measure(VehicleSpecs.ORDER[i], i * 40.0, left)
	while left[0] > 0:
		await get_tree().physics_frame
	print("FUEL TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _measure(id: String, x: float, left: Array) -> void:
	var v := Vehicle.new()
	add_child(v)
	v.setup(id)
	v.apply_settings(1.0, 1.0, 1.0, true, true, false)
	v.place(Transform3D(Basis.IDENTITY, Vector3(x, 0.15, 0.0)))
	v.set_meta("lane", x)
	v.fuel_used = true
	var f := Fuel.new()
	f.setup(v.spec)
	var idle := await _use(v, f, 0.0, 10.0)
	var slow := await _use(v, f, 50.0, 12.0)
	var fast := await _use(v, f, 90.0, 12.0)
	var town := await _town(v, f)
	var reach := f.tank / (lerpf(fast[0], town[0], 0.5) / 100.0 * Economy.FUEL_PACE)
	print("  %-10s idle %.1f an hour, 50: %.1f, 90: %.1f, town %.1f %s/100 km; a tank lasts %d km in the game (%.1f h at 50)" % [id, idle[1], slow[0], fast[0], town[0], f.unit(), reach, reach / 50.0])
	var r: Array = REAL.get(id, [3.0, 60.0])
	check(fast[0] > r[0] and fast[0] < r[1], "%s is believable at 90" % id)
	check(town[0] > slow[0] and town[0] < fast[0] * 4.0 + 12.0, "%s in town" % id)
	check(reach > 35.0 and reach < 330.0, "%s has a tank that is right for the game" % id)
	v.fuel = 0.0
	v.in_brake = 0.0
	v.in_throttle = 0.0
	await _wait(1.0)
	var before := v.speed
	v.in_throttle = 1.0
	await _wait(2.0)
	check(v.speed < before + 0.3, "%s does not pull with an empty tank" % id)
	check(v.global_position.y > -1.0 and absf(v.global_position.x - x) < 6.0, "%s stayed on its lane" % id)
	left[0] -= 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


## Holds a speed and measures: [for 100 km, for an hour], as a real one would use.
func _use(v: Vehicle, f: Fuel, kmh: float, seconds: float) -> Array:
	var hold := 0.0
	var calm := 0
	for i in int(45.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		hold = _pedal(v, kmh, hold)
		f.burn(v, 1.0 / Engine.physics_ticks_per_second) # as in the game, where it never pauses
		calm = calm + 1 if absf(v.speed_kmh() - kmh) < 0.4 else 0
		if calm > 4 * Engine.physics_ticks_per_second:
			break
	var began := v.speed
	var used := f.used
	var metres := 0.0
	v.fuel = 1.0
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		hold = _pedal(v, kmh, hold)
		metres += v.speed / Engine.physics_ticks_per_second
		f.burn(v, 1.0 / Engine.physics_ticks_per_second)
	if absf(v.speed - began) > 0.12:
		print("    (%s was not steady at %d: %.2f to %.2f m/s)" % [v.spec_id, int(kmh), began, v.speed])
	var real := (f.used - used) / Economy.FUEL_PACE
	return [real / maxf(metres, 1.0) * 1.0e5, real / seconds * 3600.0]


func _pedal(v: Vehicle, kmh: float, hold: float) -> float:
	_straight(v)
	var err := kmh / 3.6 - v.speed
	hold = clampf(hold + err * 0.0006, 0.0, 1.0)
	v.in_throttle = clampf(hold + err * 0.18, 0.0, 1.0) if kmh > 0.0 else 0.0
	v.in_brake = 0.5 if kmh <= 0.0 else 0.0
	return hold


## Keeps to its lane.
func _straight(v: Vehicle) -> void:
	var off := v.global_position.x - float(v.get_meta("lane"))
	var way := -v.global_transform.basis.z.x
	v.in_steer = clampf(-(off * 0.02 + way * 1.5), -0.3, 0.3)


func _town(v: Vehicle, f: Fuel) -> Array:
	while v.speed > 0.5:
		v.in_throttle = 0.0
		v.in_brake = 0.6
		await get_tree().physics_frame
		f.burn(v, 1.0 / Engine.physics_ticks_per_second)
	var used := f.used
	var metres := 0.0
	v.fuel = 1.0
	for go in 3:
		var gone := 0.0
		for i in 9000:
			await get_tree().physics_frame
			var step := maxf(v.speed, 0.0) / Engine.physics_ticks_per_second
			gone += step
			metres += step
			_straight(v)
			var left := 300.0 - gone
			var want := minf(50.0 / 3.6, sqrt(maxf(left, 0.0) * 2.0 * 1.8))
			v.in_throttle = clampf((want - v.speed) * 0.25, 0.0, 0.6) if left > 1.0 else 0.0
			v.in_brake = clampf((v.speed - want) * 0.3, 0.0, 0.7)
			var b := f.burn(v, 1.0 / Engine.physics_ticks_per_second)
			if Args.has("trace") and v.spec_id == Args.text("trace") and i % 24 == 0:
				print("      go %d t=%.1f gone %.1f speed %.2f want %.2f th %.2f br %.2f burn %.5f used %.3f" % [go, i / 120.0, gone, v.speed, want, v.in_throttle, v.in_brake, b, f.used - used])
			if left < 2.0 and v.speed < 1.2:
				break
	return [(f.used - used) / Economy.FUEL_PACE / maxf(metres, 1.0) * 1.0e5]
