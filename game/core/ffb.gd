class_name ForceFeedback
extends RefCounted
## Turns what the front tyres are doing into force on the steering wheel.

const LEAD := 0.6 # the most force with which autodrive turns the wheel

var force := 0.0 # last force sent, -1..1, positive turns the rim to the right
var clipping := 0.0 # share of recent time spent at the limit
var parts := {"align": 0.0, "road": 0.0, "lock": 0.0, "effects": 0.0}

var _smooth_align := 0.0
var _noise_phase := 0.0
var _abs_phase := 0.0
var _impact := 0.0
var _impact_sign := 1.0
var _rng := RandomNumberGenerator.new()
var _road_lp := 0.0
var _last_sent := 0.0
var _active := false
var _push := 0.0


func kick(strength: float) -> void:
	_impact = clampf(strength / 6.0, 0.0, 1.0)
	_impact_sign = -1.0 if _rng.randf() < 0.5 else 1.0


## Call every physics tick while driving. lead_to: while autodrive steers, the angle to turn the wheel to.
func update(dt: float, vehicle: Vehicle, wheel: Object, wheel_angle_deg: float, wheel_speed_deg: float, lead_to: float = NAN) -> void:
	if wheel == null or not wheel.ffb_available():
		return
	_active = true
	if not is_nan(lead_to):
		_lead(dt, wheel, lead_to - wheel_angle_deg, wheel_speed_deg)
		return
	_push = 0.0
	var spec := vehicle.spec
	var gain: float = Settings.v("wheel/ffb_gain")
	var road_gain: float = Settings.v("wheel/ffb_road")
	var speed := absf(vehicle.speed)

	# 1. Self-aligning torque from the tyres, as felt at the steering column
	# after the car's power steering has taken its share.
	var column: float = vehicle.steer_torque * (1.0 - float(spec["power_steering"]))
	var align := column / (float(spec["ffb_ref"]) * 0.9)
	_smooth_align = lerpf(_smooth_align, align, clampf(dt * 55.0, 0.0, 1.0))
	align = _smooth_align
	# Compress the top end so big loads stay distinguishable instead of flat.
	align = signf(align) * (1.0 - exp(-absf(align) * 1.25)) / (1.0 - exp(-1.25)) * 0.82 if absf(align) < 3.0 else signf(align)
	align = clampf(align, -1.0, 1.0)

	# 2. Road surface and tyre scrub.
	var rough := 0.0
	var slide := 0.0
	for i in 2:
		var surface: int = vehicle.wheel_surface[i]
		if vehicle.contacts[i * 10] > 0.5:
			rough += [0.012, 0.11, 0.07, 0.09, 0.06, 0.035, 0.13, 0.0, 0.01][clampi(surface, 0, 8)]
			slide += clampf((vehicle.wheel_value(i, 5) - 1.5) / 8.0, 0.0, 1.0)
	rough *= 0.5
	slide *= 0.5
	_noise_phase += dt * (18.0 + speed * 2.2)
	var noise := sin(_noise_phase * 6.283) * 0.6 + _rng.randf_range(-1.0, 1.0) * 0.8
	_road_lp = lerpf(_road_lp, noise, 0.5)
	var road := _road_lp * rough * clampf(speed / 12.0, 0.0, 1.0) * 1.6 * road_gain
	road += _rng.randf_range(-1.0, 1.0) * slide * 0.10 * road_gain

	# 3. Effects: anti-lock pulsing, hits, engine shake at idle.
	var effects := 0.0
	if vehicle.out[Vehicle.O_ABS] > 0.5 and speed > 2.0:
		_abs_phase += dt * 14.0
		effects += (0.07 if fmod(_abs_phase, 1.0) < 0.5 else -0.07) * road_gain
	if _impact > 0.01:
		effects += _impact * _impact_sign * 0.6
		_impact = maxf(0.0, _impact - dt * 7.0)
	if not spec.get("electric", false) and speed < 1.0:
		effects += sin(_noise_phase * 6.283 * 0.5) * 0.008 * road_gain

	# 4. Soft lock: a firm stop where this car's steering runs out.
	var lock := 0.0
	var half_lock := PlayerDriver.lock_degrees(spec) * 0.5
	if Settings.v("wheel/ffb_soft_lock") and absf(wheel_angle_deg) > half_lock:
		var over := absf(wheel_angle_deg) - half_lock
		lock = -signf(wheel_angle_deg) * clampf(over / 12.0, 0.0, 1.0)
		lock -= clampf(wheel_speed_deg / 600.0, -0.4, 0.4)

	# Steering in a real car is damped by the tyres and the rack. Without this
	# a wheel let go at speed swings from side to side instead of settling.
	var damper_setting: float = Settings.v("wheel/ffb_damper")
	var damping := -wheel_speed_deg * (0.0005 + 0.0016 * damper_setting) * clampf(speed / 8.0, 0.25, 1.0)
	damping *= 1.0 + 1.6 * smoothstep(10.0, 32.0, speed) # caster fights the rim harder the faster you go
	damping = clampf(damping, -0.6, 0.6)

	var total := (align + road + effects) * gain + damping + lock
	# Small forces get lost in the motor's own friction, so lift them slightly.
	var min_force: float = Settings.v("wheel/ffb_min_force")
	if absf(total) > 0.004 and absf(total) < 1.0:
		total = signf(total) * (min_force + (1.0 - min_force) * absf(total))
	total = clampf(total, -1.0, 1.0)
	# Limit how fast the force may change, so a glitch can never snatch the wheel.
	var max_step := dt * 22.0
	total = clampf(total, _last_sent - max_step, _last_sent + max_step)
	_last_sent = total
	clipping = lerpf(clipping, 1.0 if absf(total) > 0.985 else 0.0, dt * 2.0)
	force = total
	parts["align"] = align * gain
	parts["road"] = road * gain
	parts["effects"] = effects * gain
	parts["lock"] = lock

	wheel.ffb_set_force(-total if Settings.v("wheel/ffb_invert") else total)
	# Weight in the rim: heavy when parked (tyres scrubbing), lighter on the move.
	var damper := damper_setting
	var parked := clampf(1.0 - speed / 4.0, 0.0, 1.0)
	wheel.ffb_set_damper(clampf(damper * (0.35 + 0.65 * parked), 0.0, 1.0))
	wheel.ffb_set_friction(clampf(0.08 + 0.45 * parked * (1.0 - float(spec["power_steering"])), 0.0, 1.0))
	wheel.ffb_set_spring(0.0, 0.0)


## Turns the wheel along with autodrive: damped, so that it neither spins nor overshoots, and never so hard that a hand
## could not hold it.
func _lead(dt: float, wheel: Object, off: float, wheel_speed_deg: float) -> void:
	# A hand that rests on it holds it back a little: push harder while it stands off its place.
	if absf(off) > 3.0 and absf(wheel_speed_deg) < 40.0:
		_push = clampf(_push + off * 0.06 * dt, -0.4, 0.4)
	else:
		_push = move_toward(_push, 0.0, dt * 0.5)
	var total := clampf(off * 0.02, -1.1, 1.1) + _push - wheel_speed_deg * 0.004
	total = clampf(total, -LEAD, LEAD)
	var max_step := dt * 22.0
	total = clampf(total, _last_sent - max_step, _last_sent + max_step)
	_last_sent = total
	_smooth_align = 0.0
	_impact = 0.0
	clipping = 0.0
	force = total
	for what: String in parts:
		parts[what] = 0.0
	wheel.ffb_set_force(-total if Settings.v("wheel/ffb_invert") else total)
	wheel.ffb_set_damper(0.1)
	wheel.ffb_set_friction(0.0)
	wheel.ffb_set_spring(0.0, 0.0)


## Call when driving stops (menu, pause, lost focus). Leaves a light centring
## spring so the wheel does not flop about in menus.
func release(wheel: Object) -> void:
	if wheel == null or not _active:
		return
	_active = false
	_last_sent = 0.0
	_smooth_align = 0.0
	force = 0.0
	wheel.ffb_set_force(0.0)
	wheel.ffb_set_damper(0.25)
	wheel.ffb_set_friction(0.1)
	wheel.ffb_set_spring(0.18, 0.0)
