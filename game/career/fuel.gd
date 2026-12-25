class_name Fuel
extends RefCounted
## What a vehicle uses: worked out from the work it takes to move it, so load, hills, speed and a heavy foot all
## count by themselves. Tanks empty ten times faster than real ones, to suit roads and days that are short.

const DENSITY := {"petrol": 34.2e6, "diesel": 38.6e6, "electric": 3.6e6} # joules in a litre, or a kWh
const EFFICIENCY := {"petrol": 0.34, "diesel": 0.41}

var kind := "petrol"
var tank := 50.0
var per_km := 0.8 # of late, for the range
var used := 0.0 # litres or kWh, at the game's pace
var _idle := 850.0
var _peak := 300.0
var _cda := 0.7 # how much air it pushes aside
var _was := 0.0
var _high := 0.0
var _metres := 0.0
var _since := 0.0
var _wait := 0.0
var _far := 0.0
var _pressed := 0.0


func setup(spec: Dictionary) -> void:
	kind = String(spec.get("fuel", "electric" if spec.get("electric", false) else ("diesel" if float(spec["mass"]) > 2500.0 else "petrol")))
	tank = float(spec.get("tank", 64.0 if kind == "electric" else (60.0 if float(spec["mass"]) < 2500.0 else 130.0)))
	var curve: Array = spec["torque_curve"]
	_idle = float(spec.get("idle_rpm", 0.0))
	_cda = float(spec.get("cda", 0.7))
	_peak = 0.0
	for i in range(1, curve.size(), 2):
		_peak = maxf(_peak, float(curve[i]))
	per_km = usual(spec)


## Litres or kWh in the game's pace for a kilometre of quiet driving, to begin with.
static func usual(spec: Dictionary) -> float:
	var m := float(spec["mass"])
	if spec.get("electric", false) or spec.get("fuel", "") == "electric":
		return 1.8 * m / 1900.0
	return (0.035 + 0.024 * m / 1000.0) * Economy.FUEL_PACE * (1.0 if m < 2500.0 else 0.85)


## Litres or kWh in one second, in the game's pace. force: what pushes the vehicle along, in newtons; below zero when it is held back.
func rate(force: float, speed: float, rpm: float, throttle: float) -> float:
	var power := force * absf(speed)
	if kind == "electric":
		# Slowing down gives a good part of it back.
		return ((power / 0.86 if power > 0.0 else power * 0.6) + 500.0) / float(DENSITY[kind]) * Economy.FUEL_PACE
	# Just turning over also takes some: more for bigger engines (though less for each litre of them) and higher revs, none while the wheels turn the engine.
	var turning := pow(_peak / 262.0, 0.7) * 0.8 / 3600.0 * rpm / maxf(_idle, 300.0)
	if throttle < 0.02:
		return (turning if absf(speed) < 3.0 else turning * 0.15) * Economy.FUEL_PACE
	return (maxf(power, 0.0) / (float(EFFICIENCY[kind]) * float(DENSITY[kind])) + turning) * Economy.FUEL_PACE


## Burns what a moment of driving takes. Returns the litres or kWh used.
func burn(v: Vehicle, dt: float) -> float:
	_wait += dt
	_far += absf(v.speed) * dt
	_pressed += v.in_throttle * dt
	# Judged a second at a time: a trembling foot is not a row of small sprints.
	if _wait < 1.0:
		return 0.0
	var speed := _far / _wait
	var throttle := _pressed / _wait
	_metres += _far
	_far = 0.0
	_pressed = 0.0
	var gain := clampf((absf(v.speed) - absf(_was)) / _wait, -10.0, 10.0)
	_was = v.speed
	var weight := v.mass
	var pulled: RigidBody3D = v.get("trailer") if "trailer" in v else null
	if pulled != null and is_instance_valid(pulled):
		weight += pulled.mass
	# The climb is taken from the height gained: a body leans back even on level ground.
	var high := v.global_position.y
	var gone := speed * _wait
	var up := clampf((high - _high) / gone, -0.3, 0.3) if gone > 0.1 else 0.0
	_high = high
	var rolls := 0.011 if weight < 3500.0 else 0.007
	var force := weight * (gain + 9.8 * (up + (rolls if absf(speed) > 0.3 else 0.0))) + 0.6 * _cda * speed * speed
	var out := rate(force, speed, v.rpm, throttle) * _wait if v.out[Vehicle.O_STALLED] < 0.5 else 0.0
	_wait = 0.0
	v.fuel = clampf(v.fuel - out / tank, 0.0, 1.0)
	used += out
	_since += out
	if _metres > 400.0:
		per_km = lerpf(per_km, maxf(_since / (_metres / 1000.0), 0.05), 0.18)
		_metres = 0.0
		_since = 0.0
	return out


## Kilometres left in the tank.
func reach(share: float) -> float:
	return share * tank / maxf(per_km, 0.05)


## What it costs to fill a share of the tank.
func price(share: float) -> int:
	return ceili(share * tank * float(Economy.FUEL_PRICE[kind]))


func unit() -> String:
	return "kWh" if kind == "electric" else "l"
