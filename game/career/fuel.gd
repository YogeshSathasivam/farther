class_name Fuel
extends RefCounted
## What a vehicle uses: worked out from the work its engine does, so load, hills, speed and a heavy foot all
## count by themselves. Tanks empty ten times faster than real ones, to suit roads and days that are short.

const DENSITY := {"petrol": 34.2e6, "diesel": 38.6e6, "electric": 3.6e6} # joules in a litre, or a kWh
const EFFICIENCY := {"petrol": 0.30, "diesel": 0.40, "electric": 0.88}

var kind := "petrol"
var tank := 50.0
var per_km := 0.8 # of late, for the range
var used := 0.0 # litres or kWh, at the game's pace
var _curve: Array = []
var _idle := 850.0
var _peak := 300.0
var _regen := 0.0
var _metres := 0.0
var _since := 0.0
var _wait := 0.0


func setup(spec: Dictionary) -> void:
	kind = String(spec.get("fuel", "electric" if spec.get("electric", false) else ("diesel" if float(spec["mass"]) > 2500.0 else "petrol")))
	tank = float(spec.get("tank", 64.0 if kind == "electric" else (55.0 if float(spec["mass"]) < 2500.0 else 130.0)))
	_curve = spec["torque_curve"]
	_idle = float(spec.get("idle_rpm", 0.0))
	_regen = float(spec.get("regen_torque", 0.0))
	_peak = 0.0
	for i in range(1, _curve.size(), 2):
		_peak = maxf(_peak, float(_curve[i]))
	per_km = usual(spec)


## Litres or kWh in the game's pace for a kilometre of quiet driving, to begin with.
static func usual(spec: Dictionary) -> float:
	var m := float(spec["mass"])
	if spec.get("electric", false) or spec.get("fuel", "") == "electric":
		return 1.8 * m / 1900.0
	return (0.035 + 0.024 * m / 1000.0) * Economy.FUEL_PACE * (1.0 if m < 2500.0 else 0.85)


static func torque(curve: Array, rpm: float) -> float:
	var n := curve.size() / 2
	if rpm <= float(curve[0]):
		return float(curve[1])
	for i in range(1, n):
		if rpm <= float(curve[i * 2]):
			var a := float(curve[i * 2 - 2])
			return lerpf(float(curve[i * 2 - 1]), float(curve[i * 2 + 1]), (rpm - a) / maxf(float(curve[i * 2]) - a, 1.0))
	return float(curve[n * 2 - 1])


## Litres or kWh in one second, in the game's pace.
func rate(rpm: float, throttle: float) -> float:
	var power := torque(_curve, rpm) * clampf(throttle, 0.0, 1.0) * rpm * TAU / 60.0
	if kind == "electric":
		if throttle < 0.02:
			power = -_regen * rpm * TAU / 60.0 * 0.6 # slowing down gives some of it back
		return (power / float(EFFICIENCY[kind]) + 500.0) / float(DENSITY[kind]) * Economy.FUEL_PACE
	# Just turning over also takes some, more for bigger engines and higher revs.
	var turning := _peak / 262.0 * 0.8 / 3600.0 * rpm / maxf(_idle, 300.0)
	return (power / (float(EFFICIENCY[kind]) * float(DENSITY[kind])) + turning) * Economy.FUEL_PACE


## Burns what a moment of driving takes. Returns the litres or kWh used.
func burn(v: Vehicle, dt: float) -> float:
	_wait += dt
	_metres += absf(v.speed) * dt
	if _wait < 0.1:
		return 0.0
	var out := rate(v.rpm, v.out[Vehicle.O_THROTTLE] if v.out[Vehicle.O_STALLED] < 0.5 else 0.0) * _wait
	_wait = 0.0
	v.fuel = clampf(v.fuel - out / tank, 0.0, 1.0)
	used += out
	_since += out
	if _metres > 400.0:
		per_km = lerpf(per_km, _since / (_metres / 1000.0), 0.18)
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
