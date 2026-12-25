class_name SimWheel
extends RefCounted
## A simulated steering wheel with the same layout and calls as a real
## Logitech G29, used to build and test everything without the hardware.
## The rim has mass and friction and is turned by the force feedback the game
## sends and by "hands" (a target angle and how firmly it is held).

const RANGE_DEG := 900.0 # as it comes
const MAX_TORQUE := 2.1 # Nm at full force, as on the real wheel
const RIM_INERTIA := 0.03 # kg m2, wheel plus motor
const RIM_FRICTION := 0.2 # Nm, the gear train's own drag
const RIM_VISCOUS := 0.0006 # Nm per degree per second

var range_deg := RANGE_DEG # from stop to stop
var really := 0.0 # when set: how far it truly turns, whatever the player has told the game
var sets_range := false # like the wheels whose rotation the game can set
var motor := true # false: a wheel without force
var angle_deg := 0.0
var velocity := 0.0 # degrees per second
var hands_target_deg := 0.0
var hands_grip := 1.0 # 0 = hands off, 1 = firm
var throttle := 0.0
var brake := 0.0
var clutch := 0.0
var buttons := PackedByteArray()
var hat := 0
var shifter_gear := 0 # 0 neutral, 1-6, -1 reverse
var connected := true

# What the game last asked the wheel to do.
var ffb_force := 0.0
var ffb_damper := 0.0
var ffb_friction := 0.0
var ffb_spring := 0.0
var ffb_spring_centre := 0.0
var ffb_gain := 1.0
var ffb_writes := 0
var ffb_peak := 0.0
var leds := 0


func _init() -> void:
	buttons.resize(25)


func init() -> bool:
	return true


func list_devices() -> Array:
	return [{"id": -1, "name": "Simulated G29 (no hardware)", "vendor": 0x046d, "product": 0xc24f, "is_wheel": true}]


func open(_id: int) -> bool:
	connected = true
	return true


func close() -> void:
	ffb_stop()


func is_open() -> bool:
	return connected


func poll() -> bool:
	return connected


func get_error() -> String:
	return ""


func get_info() -> Dictionary:
	return {
		"open": connected, "name": "Simulated G29 (no hardware)", "vendor": 0x046d, "product": 0xc24f,
		"axes": 4, "buttons": 25, "hats": 1, "ffb": true, "ffb_constant": true, "ffb_damper": true,
		"ffb_friction": true, "ffb_spring": true, "ffb_gain": true, "simulated": true,
		"sets_range": sets_range, "range": range_deg if sets_range else 0.0,
	}


## Same order as a G29 through the Logitech driver on Windows: steering,
## accelerator, brake, clutch. Pedals rest at +1 and read -1 when pressed.
func get_axes() -> PackedFloat32Array:
	return PackedFloat32Array([
		clampf(angle_deg / (range_deg * 0.5), -1.0, 1.0),
		1.0 - 2.0 * throttle, 1.0 - 2.0 * brake, 1.0 - 2.0 * clutch,
	])


func get_buttons() -> PackedByteArray:
	var b := buttons.duplicate()
	for g in 6:
		b[12 + g] = 1 if shifter_gear == g + 1 else 0
	b[18] = 1 if shifter_gear == -1 else 0
	return b


func get_hat(_index: int) -> int:
	return hat


func can_set_range() -> bool:
	return connected and sets_range


## Sets how far it turns; the real one does the same and reads its new full travel from then on.
func set_range(degrees: float) -> bool:
	if not can_set_range():
		return false
	range_deg = clampf(degrees, 40.0, 900.0)
	return true


func get_range() -> float:
	return range_deg if sets_range else 0.0


func ffb_available() -> bool:
	return connected and motor


func ffb_set_force(value: float) -> void:
	ffb_force = clampf(value, -1.0, 1.0)
	ffb_peak = maxf(ffb_peak, absf(ffb_force))
	ffb_writes += 1


func ffb_set_damper(value: float) -> void:
	ffb_damper = clampf(value, 0.0, 1.0)


func ffb_set_friction(value: float) -> void:
	ffb_friction = clampf(value, 0.0, 1.0)


func ffb_set_spring(value: float, centre: float) -> void:
	ffb_spring = clampf(value, 0.0, 1.0)
	ffb_spring_centre = centre


func ffb_set_gain(value: float) -> void:
	ffb_gain = clampf(value, 0.0, 1.0)


func ffb_stop() -> void:
	ffb_force = 0.0
	ffb_damper = 0.0
	ffb_friction = 0.0
	ffb_spring = 0.0


func set_rev_leds(count: int) -> void:
	leds = count


func get_ffb_writes() -> int:
	return ffb_writes


## Moves the rim. Call once per physics tick.
func simulate(dt: float) -> void:
	if not connected:
		return
	var steps := 4
	var h := dt / steps
	for i in steps:
		# Positive force turns the rim clockwise (to the right).
		var torque := ffb_force * ffb_gain * MAX_TORQUE
		var pos := angle_deg / (range_deg * 0.5)
		torque -= (pos - ffb_spring_centre) * ffb_spring * MAX_TORQUE * 4.0
		torque -= velocity * (RIM_VISCOUS + ffb_damper * 0.003)
		# Hands: a spring and damper pulling the rim to where the driver wants it.
		torque += deg_to_rad(hands_target_deg - angle_deg) * 9.0 * hands_grip
		torque -= deg_to_rad(velocity) * 0.5 * hands_grip
		var friction := RIM_FRICTION + ffb_friction * 0.6
		var accel := torque / RIM_INERTIA
		var new_velocity := velocity + rad_to_deg(accel) * h
		var friction_dv := rad_to_deg(friction / RIM_INERTIA) * h
		if absf(new_velocity) <= friction_dv:
			new_velocity = 0.0
		else:
			new_velocity -= signf(new_velocity) * friction_dv
		velocity = new_velocity
		angle_deg += velocity * h
		var limit := range_deg * 0.5
		if absf(angle_deg) > limit:
			angle_deg = clampf(angle_deg, -limit, limit)
			velocity = 0.0


func press(button: int, down: bool) -> void:
	if button >= 0 and button < buttons.size():
		buttons[button] = 1 if down else 0
