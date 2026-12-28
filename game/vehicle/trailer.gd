class_name Trailer
extends WheeledBody
## A semi-trailer: a body of its own on its own axles, joined to a lorry at the king pin. The pin carries its weight
## and pulls it along; the lorry's coupling plate also stops it leaning over by itself. Unhitched, it stands on its
## legs with the brakes on and does not move at all.

## How near its pin has to be to hitch, metres, and how far out of line it may stand.
const REACH := 0.9
const HITCH_ANGLE := 0.6
const DRAW_TIME := 0.6
## The plate and the frame twist a little when lorry and trailer lean differently, Nm per radian and per rad/s.
const LEAN_HOLD := 1.6e6
const LEAN_DAMP := 1.5e5
## Greased steel on steel still rubs: this much holds against swinging, Nm for each newton on the pin.
const RUB := 0.045
## Past this angle the cab is about to touch the trailer, so it is pushed back.
const FOLD := 1.35
const FOLD_HOLD := 9.0e5

## The lorry it is hitched to, or null while it is parked.
var tow: Vehicle
## How full it is, 0 to 1. Change it with load_up().
var cargo := 0.0
var in_brake := 0.0
var in_handbrake := 0.0
## Weight on the king pin, kg.
var on_pin := 0.0
## 0 legs up, 1 standing on them.
var legs := 1.0
var _pin := Vector3.ZERO
var _bogie := 0.0
var _joint := RID()
var _waits := false # for its lorry to wake up
var _drawing := -1.0
var _from := Transform3D.IDENTITY
var look: TrailerLook
## Which of its colours it wears, and what a flatbed carries when it is not empty: see TrailerVisual. Use dress_up().
var colour := 0
var load_kind := "timber"


func _init() -> void:
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true


func setup(id: String, how_full: float = 0.0) -> void:
	cargo = clampf(how_full, 0.0, 1.0)
	var plan := TrailerSpecs.get_spec(id)
	var cfg := TrailerSpecs.sim_config(plan, cargo)
	_pin = plan["pin"]
	_bogie = cfg["bogie"]
	on_pin = cfg["on_pin"]
	_set_up(id, plan, cfg)
	sim.set_assists(1.0, 0.0, 0.0, false, true, false)
	rest_pose()
	if not is_in_group("trailers"):
		add_to_group("trailers")
	if look == null:
		look = TrailerLook.new()
		add_child(look)
	look.build(self)


## Changes its colours and, on a flatbed, what it carries: "timber", "pipes", "machine" or "bales".
func dress_up(its_colour: int, its_load: String = "timber") -> void:
	colour = its_colour
	load_kind = its_load
	if look != null:
		look.build(self)


## The load to be seen on it. A closed trailer shows none.
func shown_load() -> String:
	return load_kind if spec_id == "flatbed" and cargo > 0.02 else ""


## Loads or unloads it, 0 empty to 1 full. Works hitched or parked.
func load_up(how_full: float) -> void:
	cargo = clampf(how_full, 0.0, 1.0)
	var cfg := TrailerSpecs.sim_config(TrailerSpecs.get_spec(spec_id), cargo)
	mass = cfg["mass"]
	center_of_mass = cfg["com"]
	on_pin = cfg["on_pin"]
	sim.configure(cfg)
	look.set_cargo(shown_load())
	if tow != null:
		tow.sim.set_carried(on_pin, (tow.spec["hitch"] as Vector3).z)


func _exit_tree() -> void:
	let_go()


## Moves every trailer with the scene when the world shifts its origin.
static func shift_all(tree: SceneTree, delta: Vector3) -> void:
	for t: Trailer in tree.get_nodes_in_group("trailers"):
		t.global_position += delta
		t._from.origin += delta
		t.reset_physics_interpolation()


# --- Standing and following ---

func pin_point() -> Vector3:
	return global_transform * _pin


## Parks it on its legs, level with the ground, with the middle of its body at a place.
func place(xform: Transform3D) -> void:
	var back := _flat(xform.basis.z)
	var pin := xform.origin + back * _pin.z
	pin.y = _ground(pin + Vector3.UP * 2.0, xform.origin.y) + _pin.y
	_settle(_standing(pin, back))


## Puts it straight behind its lorry, wherever that is now.
func come_along() -> void:
	_settle(_standing(tow.hitch_point(), _flat(tow.global_transform.basis.z)))


func _settle(xform: Transform3D) -> void:
	global_transform = xform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sim.reset_state()
	reset_physics_interpolation()


## Its place with the pin at a point, trailing away in a direction, and its wheels on the ground.
func _standing(pin: Vector3, back: Vector3) -> Transform3D:
	var reach := _bogie - _pin.z
	var foot := pin + back * reach
	foot.y = _ground(foot + Vector3.UP * 2.0, pin.y - _pin.y)
	# Tilted so that pin and wheels are both where they belong.
	var tilt := atan2(pin.y - foot.y, reach) - atan2(_pin.y, reach) # nose up is positive
	var basis := Basis(Vector3.UP, atan2(back.x, back.z)) * Basis(Vector3.RIGHT, tilt)
	return Transform3D(basis, pin - basis * _pin)


static func _flat(way: Vector3) -> Vector3:
	way.y = 0.0
	return way.normalized() if way.length() > 0.01 else Vector3.BACK


func _ground(from: Vector3, otherwise: float) -> float:
	if is_inside_tree():
		_query.from = from
		_query.to = from + Vector3.DOWN * 9.0
		var hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if not hit.is_empty():
			return (hit["position"] as Vector3).y
	return float(ground_lookup.call(from)) if ground_lookup.is_valid() else otherwise


# --- Hitching ---

## Slides the last half metre onto a lorry's coupling. Vehicle.hitch() calls this.
func draw_in(v: Vehicle) -> void:
	tow = v
	surface_lookup = v.surface_lookup
	puddle_lookup = v.puddle_lookup
	ground_lookup = v.ground_lookup
	_from = global_transform
	_drawing = 0.0


## Hitches at once, wherever it stood: it is put straight behind the lorry. For starting a drive with a trailer.
func join(v: Vehicle) -> void:
	if tow != null and _joint.is_valid():
		if tow == v:
			return # hangs there already: a second coupling would never be let go
		let_go()
	draw_in(v)
	come_along()
	_couple()


func _couple() -> void:
	_drawing = -1.0
	freeze = false
	linear_velocity = tow.linear_velocity
	angular_velocity = tow.angular_velocity
	var at: Vector3 = tow.spec["hitch"]
	_joint = PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_pin(_joint, tow.get_rid(), at, get_rid(), _pin)
	PhysicsServer3D.joint_disable_collisions_between_bodies(_joint, true)
	tow.sim.add_ignored(get_rid())
	tow.sim.set_carried(on_pin, at.z)
	tow._joining = null
	tow.trailer = self
	tow.trailer_changed.emit()


## Unhitches and parks where it stands.
func let_go() -> void:
	if _joint.is_valid():
		PhysicsServer3D.free_rid(_joint)
		_joint = RID()
	freeze = true
	_waits = false
	_drawing = -1.0
	var v := tow
	tow = null
	if v == null or not is_instance_valid(v):
		return
	v._joining = null
	if v.trailer == self:
		v.trailer = null
		v.sim.set_carried(0.0, 0.0)
		v.trailer_changed.emit()


## How far the lorry is turned to the left of the trailer, radians. 0 is straight.
func fold_angle() -> float:
	if tow == null:
		return 0.0
	var ahead := -tow.global_transform.basis.z
	var up := global_transform.basis.y
	return atan2(-ahead.dot(global_transform.basis.x), -ahead.dot(global_transform.basis.z)) if absf(ahead.dot(up)) < 0.95 else 0.0


## Metres from the middle of the axles to its back.
func overhang() -> float:
	return maxf(float(spec["length"]) * 0.5 - _bogie, 0.3)


## Metres from the king pin to the middle of the axles: how much a bend is cut.
func reach() -> float:
	return _bogie - _pin.z


func _physics_process(dt: float) -> void:
	legs = move_toward(legs, 0.0 if tow != null and _drawing < 0.0 else 1.0, dt * 0.7)
	if tow == null:
		return
	if not tow.can_process():
		# The lorry is being put somewhere else, and wakes up after this. Until then nothing holds the trailer up.
		if _drawing < 0.0 and not freeze:
			freeze = true
			_waits = true
		return
	if _waits:
		_waits = false
		freeze = false
		come_along()
	if _drawing >= 0.0:
		_drawing += dt / DRAW_TIME
		var goal := _standing(tow.hitch_point(), _flat(global_transform.basis.z))
		global_transform = _from.interpolate_with(goal, smoothstep(0.0, 1.0, _drawing))
		if _drawing >= 1.0:
			_couple()
		return
	wetness = tow.wetness
	snow_cover = tow.snow_cover
	wind = tow.wind
	air_temp = tow.air_temp
	sim.set_inputs(0.0, 0.0, in_brake, 0.0, in_handbrake)
	_ride(dt)
	_hold()


## What the coupling plate does besides carrying the pin.
func _hold() -> void:
	var up := global_transform.basis.y
	var across := tow.global_transform.basis.x
	var spin := angular_velocity - tow.angular_velocity
	# The plate rocks fore and aft on the lorry but not sideways: the trailer's floor stays level with its axle.
	var axis := up.cross(across)
	if axis.length() > 0.2:
		axis = axis.normalized()
		_twist(axis * -(asin(clampf(up.dot(across), -1.0, 1.0)) * LEAN_HOLD + spin.dot(axis) * LEAN_DAMP))
	var fold := fold_angle()
	var rate := spin.dot(up) # positive swings the trailer to the left under the lorry
	var rub := on_pin * 9.81 * RUB
	var twist := -clampf(rate * rub * 12.0, -rub, rub)
	if absf(fold) > FOLD:
		twist += signf(fold) * minf((absf(fold) - FOLD) * FOLD_HOLD, 3.0e5) - rate * 9.0e4
	_twist(up * twist)


func _twist(by: Vector3) -> void:
	apply_torque(by)
	tow.apply_torque(-by)


func _build_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			c.queue_free()
	var length: float = spec["length"]
	var width: float = spec["width"]
	var deck: float = spec["deck"]
	var top: float = spec["height"]
	# The body, and the axles and side guards below it behind the legs. The lorry's frame fits under the front.
	for b: Array in [
		[Vector3(0.0, (deck + top) * 0.5, 0.0), Vector3(width, top - deck, length)],
		[Vector3(0.0, (deck + 0.55) * 0.5, (length * 0.5 + float(spec["legs"])) * 0.5), Vector3(width * 0.94, deck - 0.55, length * 0.5 - float(spec["legs"]))],
	]:
		var part := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[1]
		part.shape = box
		part.position = b[0]
		add_child(part)
