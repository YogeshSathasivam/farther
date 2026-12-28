class_name Vehicle
extends WheeledBody
## A drivable vehicle, on any number of axles, which can pull a trailer if its spec has a "hitch".

signal gear_ground
signal impact(strength: float)
signal trailer_changed

# Driver inputs, set by whoever is driving (player, autodrive or a test).
var in_steer := 0.0
var in_throttle := 0.0
var in_brake := 0.0
var in_clutch := 0.0
var in_handbrake := 0.0
## How far the player's own steering wheel is turned, radians, right is positive. NAN when there is none: then the
## wheel on screen turns with in_steer.
var rim_angle := NAN
## What the gear is called on the dash, when that is not just its number.
var gear_name := ""
## -1 left, 1 right, 2 both, 0 off.
var indicator := 0
## True while the indicator lamps are lit, so everything that shows them flashes together.
var indicator_lit := false
## 0 off, 1 slow, 2 fast.
var wipers := 0

## How full the tank is, 0 to 1. It only goes down while fuel_used is on (see Fuel), and an empty one stops the engine pulling.
var fuel := 1.0
var fuel_used := false
var fitted := {} # parts bought in the career: {engine: 2, ...}. Set before setup()

var rpm := 0.0
var gear := 1
var steer_torque := 0.0
var frozen_input := false
## What is hitched behind, or null.
var trailer: Trailer
var _joining: Trailer # being drawn in over the last half metre
var _esc := 1.0
var _calm := 0.0
var _hill := 0.0
var _hill_time := 0.0
var _air_brakes := false # how hard roll control is braking the trailer
var not_mine := false # the last impact was the other one's doing
var _last_velocity := Vector3.ZERO


func setup(id: String) -> void:
	setup_from(id, Upgrades.apply(VehicleSpecs.get_spec(id), fitted))


func setup_from(id: String, new_spec: Dictionary) -> void:
	_set_up(id, new_spec, VehicleSpecs.sim_config(new_spec))
	_air_brakes = float(new_spec.get("brake_lag", 0.0)) > 0.0
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)


func _exit_tree() -> void:
	for t: Trailer in [trailer, _joining]:
		if t != null and is_instance_valid(t):
			t.let_go()


func apply_settings(abs_level: float, tc_level: float, esc_level: float, auto_gears: bool, auto_clutch: bool, allow_stall: bool) -> void:
	_esc = esc_level
	sim.set_assists(abs_level, tc_level, esc_level, auto_gears, auto_clutch, allow_stall)


## Puts the vehicle somewhere, at rest and on its wheels. A trailer comes along, straight behind.
func place(xform: Transform3D) -> void:
	global_transform = _resting(xform)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sim.reset_state()
	reset_physics_interpolation()
	if trailer != null:
		trailer.come_along()


## Where a trailer's king pin sits, in the world.
func hitch_point() -> Vector3:
	return global_transform * (spec.get("hitch", Vector3.ZERO) as Vector3)


## The parked trailer this vehicle is backed up to closely enough to hitch, or null.
func can_hitch() -> Trailer:
	if trailer != null or _joining != null or not spec.has("hitch") or absf(speed) > 1.2 or not is_inside_tree():
		return null
	var best: Trailer = null
	var near := Trailer.REACH
	for t: Trailer in get_tree().get_nodes_in_group("trailers"):
		if t.tow != null:
			continue
		var gap := t.pin_point() - hitch_point()
		var aside := Vector2(gap.x, gap.z).length()
		if aside < near and absf(gap.y) < 0.6 and absf(angle_difference(t.global_rotation.y, global_rotation.y)) < Trailer.HITCH_ANGLE:
			near = aside
			best = t
	return best


## Hitches a trailer: the one given, or whatever can_hitch() finds. It is drawn in over half a second.
func hitch(t: Trailer = null) -> bool:
	if t == null:
		t = can_hitch()
	if t == null or t.tow != null or trailer != null or _joining != null or not spec.has("hitch"):
		return false
	_joining = t
	t.draw_in(self)
	return true


## Lets the trailer down on its legs and drives free of it. Only at a standstill.
func unhitch() -> bool:
	if trailer == null or absf(speed) > 0.6:
		return false
	trailer.let_go()
	return true


## Vehicle and trailer together, kg.
func train_mass() -> float:
	return mass + (trailer.mass if trailer != null else 0.0)


## The sideways pull, in g, at which the vehicle or its trailer would start to tip over.
func safe_g() -> float:
	return minf(tip_g(), trailer.tip_g()) if trailer != null else tip_g()


func _physics_process(dt: float) -> void:
	if sim == null:
		return
	var throttle := in_throttle
	var brake := in_brake
	var behind := brake # the trailer's brakes
	if trailer != null and _esc > 0.0 and speed > 5.0:
		# Roll control, as every lorry has: ease off, and brake the trailer, before a bend taken too fast tips it.
		# Braking the trailer more than the lorry keeps the two pulled straight.
		var pull := absf(speed * angular_velocity.dot(global_transform.basis.y)) / (safe_g() * 9.81)
		_calm = lerpf(_calm, clampf((pull - 0.85) * 1.6, 0.0, 0.4) * _esc, 1.0 - exp(-8.0 * dt))
		throttle *= 1.0 - clampf(_calm * 6.0, 0.0, 1.0)
		behind = maxf(brake, _calm)
		brake = maxf(brake, _calm * 0.3)
	else:
		_calm = 0.0
	brake = maxf(brake, _hill_hold(dt))
	behind = maxf(behind, _hill)
	if frozen_input or _joining != null:
		sim.set_inputs(0.0, 0.0, 1.0, 0.0, 1.0)
		behind = 1.0
	else:
		var dry := fuel_used and fuel <= 0.0
		sim.set_inputs(in_steer, 0.0 if dry else throttle, brake, 1.0 if dry else in_clutch, in_handbrake)
	if trailer != null:
		trailer.in_brake = behind
		trailer.in_handbrake = in_handbrake
	_ride(dt)
	rpm = out[O_RPM]
	gear = int(out[O_GEAR])
	steer_torque = out[O_STEER_TORQUE]
	if out[O_GRIND] > 0.5:
		gear_ground.emit()
	_last_velocity = linear_velocity


## Air brakes let go slowly and a loaded lorry rolls back at once, so the brakes stay on after the pedal comes up at
## a standstill, until the clutch pulls.
func _hill_hold(dt: float) -> float:
	if not _air_brakes:
		return 0.0
	if absf(speed) < 0.2 and in_brake > 0.1:
		_hill = minf(in_brake, 0.6)
		_hill_time = 0.0
	elif _hill > 0.0:
		_hill_time += dt
		if _hill_time > 2.0 or absf(speed) > 0.3 or (in_throttle > 0.05 and out[O_CLUTCH] > 0.6):
			_hill = move_toward(_hill, 0.0, dt * 2.0)
	return _hill


func _on_body_entered(body: Node) -> void:
	var dv := (_last_velocity - linear_velocity).length()
	if dv > 0.8:
		not_mine = _was_run_into(body)
		impact.emit(dv)


## Whether another car drove into this one: into it while it stood, or into its back.
func _was_run_into(body: Node) -> bool:
	var other := body as RigidBody3D
	if other == null or not other is TrafficCar:
		return false
	if _last_velocity.length() < 0.7:
		return true
	var fwd := -global_transform.basis.z
	var car := other as TrafficCar
	var from := car.global_position - global_position
	return _last_velocity.dot(fwd) > -0.3 and from.dot(fwd) < -float(spec["length"]) * 0.35 and car.speed > _last_velocity.dot(fwd)
