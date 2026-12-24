class_name Vehicle
extends RigidBody3D
## A drivable vehicle, on any number of axles. Each physics step the native solver feels for the ground under
## the wheels and works out the forces, which are applied here.

signal gear_ground
signal impact(strength: float)

const O_FORCE := 0
const O_TORQUE := 3
const O_RPM := 6
const O_GEAR := 7
const O_SPEED := 8
const O_STEER_TORQUE := 9
const O_ABS := 10
const O_TC := 11
const O_ESC := 12
const O_CLUTCH := 13
const O_BOOST := 14
const O_THROTTLE := 15
const O_STALLED := 16
const O_GRIND := 17
const O_FRONT_SLIP := 19
const O_SHIFTING := 20
const O_YAW := 21
## Sideways slide of the rear tyres; past 1 (either way) they are giving way.
const O_REAR_SLIDE := 24
## How fast a steady car would be turning with this much steering.
const O_REF_YAW := 25
const O_ESC_WORK := 26
const O_TC_WORK := 27
const O_FRONT_SLIDE := 28
const O_WHEELS := 32
const W_STRIDE := 12
## What the solver says about each wheel, for wheel_value().
const W_SPIN := 0
const W_SLIP_RATIO := 1
const W_SLIP_ANGLE := 2
const W_LOAD := 3
const W_COMPRESSION := 4
const W_SLIDING := 5
const W_STEER := 10

var spec_id := "hatchback"
var spec: Dictionary
var sim: VehicleSim
var out := PackedFloat32Array()
var contacts := PackedFloat32Array()
var ray_setup := PackedFloat32Array()
## Wheels go axle by axle from the front, left then right. See VehicleSpecs.axles.
var axles: Array = []
var wheel_count := 4
var wheel_spin := PackedFloat32Array()
var wheel_contact_pos := PackedVector3Array()
var wheel_surface := PackedInt32Array()

# Driver inputs, set by whoever is driving (player, autodrive or a test).
var in_steer := 0.0
var in_throttle := 0.0
var in_brake := 0.0
var in_clutch := 0.0
var in_handbrake := 0.0
## -1 left, 1 right, 2 both, 0 off.
var indicator := 0
## True while the indicator lamps are lit, so everything that shows them flashes together.
var indicator_lit := false
## 0 off, 1 slow, 2 fast.
var wipers := 0

# Callables the world can provide: surface id and standing water at a point.
var surface_lookup: Callable:
	set(value):
		surface_lookup = value
		if sim != null:
			sim.set_ground(surface_lookup, puddle_lookup)
var puddle_lookup: Callable:
	set(value):
		puddle_lookup = value
		if sim != null:
			sim.set_ground(surface_lookup, puddle_lookup)
var ground_lookup: Callable # height of the ground at a point, for before its collision has loaded

var speed := 0.0 # forward speed, m/s
var rpm := 0.0
var gear := 1
var steer_torque := 0.0
var wetness := 0.0
var snow_cover := 0.0
var wind := Vector3.ZERO
var air_temp := 18.0
var frozen_input := false
var _query := PhysicsRayQueryParameters3D.new()
var _last_velocity := Vector3.ZERO


func setup(id: String) -> void:
	spec_id = id
	spec = VehicleSpecs.get_spec(id)
	sim = VehicleSim.new()
	var cfg := VehicleSpecs.sim_config(spec)
	sim.configure(cfg)
	sim.set_ground(surface_lookup, puddle_lookup)
	axles = cfg["axles"]
	ray_setup = sim.get_ray_setup()
	wheel_count = sim.get_wheel_count()
	contacts = sim.get_contacts()
	out.resize(O_WHEELS + wheel_count * W_STRIDE)
	wheel_spin.resize(wheel_count)
	wheel_contact_pos.resize(wheel_count)
	wheel_surface.resize(wheel_count)
	mass = spec["mass"]
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = cfg["com"]
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	var mat := PhysicsMaterial.new()
	mat.friction = 0.35
	mat.bounce = 0.05
	physics_material_override = mat
	collision_layer = 2
	collision_mask = 1 | 2 | 4
	_build_collision()
	_query.collision_mask = 1 | 4
	_query.exclude = [get_rid()]
	sim.set_body(get_rid(), 1 | 4)
	body_entered.connect(_on_body_entered)


func _build_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			c.queue_free()
	var length: float = spec["length"]
	var width: float = spec["width"]
	var height: float = spec["height"]
	var clearance: float = spec["clearance"]
	if spec.has("boxes"):
		# Shapes a cab and a box cannot describe, such as a lorry's cab and frame: [centre, size] each.
		for b: Array in spec["boxes"]:
			var part := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = b[1]
			part.shape = box
			part.position = b[0]
			add_child(part)
		return
	# Lower body and cabin as two boxes, kept clear of the ground so only the wheels touch it.
	var lower := CollisionShape3D.new()
	var lower_box := BoxShape3D.new()
	var lower_h := (height - clearance) * 0.55
	lower_box.size = Vector3(width * 0.96, lower_h, length * 0.97)
	lower.shape = lower_box
	lower.position = Vector3(0.0, clearance + lower_h * 0.5 + 0.06, 0.0)
	add_child(lower)
	var upper := CollisionShape3D.new()
	var upper_box := BoxShape3D.new()
	var upper_h := (height - clearance) * 0.45
	upper_box.size = Vector3(width * 0.84, upper_h, length * 0.55)
	upper.shape = upper_box
	upper.position = Vector3(0.0, clearance + lower_h + upper_h * 0.5, length * 0.04)
	add_child(upper)


func apply_settings(abs_level: float, tc_level: float, esc_level: float, auto_gears: bool, auto_clutch: bool, allow_stall: bool) -> void:
	sim.set_assists(abs_level, tc_level, esc_level, auto_gears, auto_clutch, allow_stall)


func place(xform: Transform3D) -> void:
	global_transform = _resting(xform)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sim.reset_state()
	reset_physics_interpolation()


## Sets the vehicle down on its wheels: finds the ground under the first and last axles, tilts to match it
## and rests at ride height, so a car never drops, bounces or slides into the world.
func _resting(xform: Transform3D) -> Transform3D:
	if not is_inside_tree():
		return xform
	var space := get_world_3d().direct_space_state
	var points: Array[Vector3] = []
	var flat_up := xform.basis.y
	for i: int in [0, 1, wheel_count - 2, wheel_count - 1]:
		var b := i * 6
		var foot := xform * Vector3(ray_setup[b], 0.0, ray_setup[b + 2])
		_query.from = foot + flat_up * 2.5
		_query.to = foot - flat_up * 4.0
		var hit := space.intersect_ray(_query)
		if not hit.is_empty():
			points.append(hit["position"])
		elif ground_lookup.is_valid():
			points.append(Vector3(foot.x, float(ground_lookup.call(foot)), foot.z))
		else:
			return xform
	var front := (points[0] + points[1]) * 0.5
	var rear := (points[2] + points[3]) * 0.5
	var ahead := (front - rear).normalized()
	var right := ((points[1] + points[3]) - (points[0] + points[2])).normalized()
	var up := right.cross(ahead).normalized()
	if up.dot(Vector3.UP) < 0.5:
		return xform # far too steep to be the ground
	return Transform3D(Basis(ahead.cross(up).normalized(), up, -ahead).orthonormalized(), front.lerp(rear, _middle()))


## Where the middle of the body lies between the first and the last axle.
func _middle() -> float:
	var first := ray_setup[2]
	return -first / (ray_setup[(wheel_count - 1) * 6 + 2] - first)


func _physics_process(dt: float) -> void:
	if sim == null:
		return
	var xf := global_transform
	if frozen_input:
		sim.set_inputs(0.0, 0.0, 1.0, 0.0, 1.0)
	else:
		sim.set_inputs(in_steer, in_throttle, in_brake, in_clutch, in_handbrake)
	sim.set_environment(1.2, wind, wetness, snow_cover, air_temp)
	out = sim.drive(get_world_3d().direct_space_state, dt, xf, xf * center_of_mass, linear_velocity, angular_velocity)
	contacts = sim.get_contacts()
	wheel_contact_pos = sim.get_contact_points()
	wheel_surface = sim.get_surfaces()
	wheel_spin = sim.get_spins()
	apply_central_force(Vector3(out[0], out[1], out[2]))
	apply_torque(Vector3(out[3], out[4], out[5]))
	speed = out[O_SPEED]
	rpm = out[O_RPM]
	gear = int(out[O_GEAR])
	steer_torque = out[O_STEER_TORQUE]
	if out[O_GRIND] > 0.5:
		gear_ground.emit()
	_last_velocity = linear_velocity


func wheels_on_ground() -> int:
	var n := 0
	for i in wheel_count:
		if contacts[i * 10] > 0.5:
			n += 1
	return n


func wheel_value(i: int, field: int) -> float:
	return out[O_WHEELS + i * W_STRIDE + field]


## Wheel centre in body space, following the suspension.
func wheel_local_position(i: int) -> Vector3:
	var b := i * 6
	var centre := Vector3(ray_setup[b], ray_setup[b + 1], ray_setup[b + 2])
	var t_down := ray_setup[b + 4]
	var compression := out[O_WHEELS + i * W_STRIDE + 4] if contacts[i * 10] > 0.5 else 0.0
	var t_up := ray_setup[b + 3]
	compression = minf(compression, t_up + t_down)
	return centre + Vector3.UP * (compression - t_down)


func wheel_steer_angle(i: int) -> float:
	return out[O_WHEELS + i * W_STRIDE + W_STEER]


## True for the wheels behind the middle of the weight.
func wheel_is_rear(i: int) -> bool:
	return ray_setup[i * 6 + 2] > center_of_mass.z


## For a vehicle that is only shown, never driven: sits it on its wheels at ride height, steered a little.
func rest_pose(steer: float = 0.0) -> void:
	for i in wheel_count:
		contacts[i * 10] = 1.0
		out[O_WHEELS + i * W_STRIDE + W_COMPRESSION] = ray_setup[i * 6 + 4]
		out[O_WHEELS + i * W_STRIDE + W_STEER] = steer * float(axles[i / 2]["steer"])


func speed_kmh() -> float:
	return absf(speed) * 3.6


func _on_body_entered(_body: Node) -> void:
	var dv := (_last_velocity - linear_velocity).length()
	if dv > 0.8:
		impact.emit(dv)
