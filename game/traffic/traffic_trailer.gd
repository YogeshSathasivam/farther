class_name TrafficTrailer
extends AnimatableBody3D
## The trailer behind a lorry of the traffic. It follows the lorry's coupling round every bend, cutting the corner as
## a real one does, and is solid to run into. It is a child of its TrafficCar but keeps its own place in the world.

const KINDS: Array[String] = ["box", "box", "container", "container", "flatbed", "tanker"]

var car: TrafficCar
var spec: Dictionary
var visual: Dictionary
## How far it reaches back behind the tail of the lorry, metres.
var tail := 0.0
var length := 13.6
var _way := Vector3.FORWARD # the way it points, level
var _reach := 7.0 # from the pin to the middle of its axles
var _pin := Vector3.ZERO
var _hitch := Vector3.ZERO
var _off := Vector3.ZERO # from the lorry's middle to its coupling, when it was last moved
var _rise := 0.0
var _spin := 0.0
var _brake := false


func setup(c: TrafficCar, throw: float) -> void:
	car = c
	var id := KINDS[mini(int(throw * KINDS.size()), KINDS.size() - 1)]
	var pick := int(throw * 9973.0) # any whole number will do: it chooses the colours and the load
	spec = TrailerSpecs.get_spec(id)
	visual = TrailerVisual.light(id, pick, TrailerVisual.LOADS[pick % TrailerVisual.LOADS.size()] if id == "flatbed" else "")
	add_child(visual["root"])
	_pin = spec["pin"]
	_hitch = car.spec["hitch"]
	var middle := 0.0
	for z: float in spec["axles"]:
		middle += z / (spec["axles"] as Array).size()
	_reach = middle - _pin.z
	length = spec["length"]
	tail = _hitch.z + float(spec["length"]) * 0.5 - _pin.z - float(car.spec["length"]) * 0.5
	var deck := float(spec["deck"])
	var top := float(spec["height"])
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(float(spec["width"]) * 0.97, top - deck, spec["length"])
	col.shape = box
	col.position = Vector3(0.0, (top + deck) * 0.5, 0.0)
	add_child(col)
	var under := CollisionShape3D.new()
	var low := BoxShape3D.new()
	low.size = Vector3(float(spec["width"]) * 0.92, deck - 0.5, float(spec["length"]) * 0.5)
	under.shape = low
	under.position = Vector3(0.0, (deck + 0.5) * 0.5, float(spec["length"]) * 0.25)
	add_child(under)
	sync_to_physics = false
	top_level = true
	collision_layer = car.collision_layer
	collision_mask = 0
	set_meta("traffic", true)
	add_collision_exception_with(car)


## Straight behind the lorry, wherever that has been put.
func snap() -> void:
	_way = _level(-car.global_transform.basis.z)
	_off = car.global_transform.basis * _hitch
	_rise = 0.0
	_place(1.0)
	reset_physics_interpolation()


## The way it points, level.
func way() -> Vector3:
	return _way


## Follows the lorry, which has just moved by this much.
func follow(moved: Vector3, dt: float, near: bool) -> void:
	var off := car.global_transform.basis * _hitch
	var pull := moved + off - _off
	_off = off
	var before := _way
	_way = _level(before * _reach + pull)
	var dist := pull.dot(before)
	_place(clampf(absf(dist) / _reach, 0.0, 1.0))
	if collision_layer != car.collision_layer:
		collision_layer = car.collision_layer
	if near:
		_spin += dist / float(spec["wheel_radius"])
		for w: Node3D in visual["wheels"]:
			w.rotation.x = -_spin
		var on := car.accel < -0.9 or car.speed < 0.2
		if on != _brake and int(visual["tail"]) >= 0:
			_brake = on
			(visual["body"] as MeshInstance3D).set_surface_override_material(int(visual["tail"]), VehicleModel.light_material("brake" if on else "taillight"))


## The same turn signals as the lorry: -1 left, 1 right, 2 both, 0 none.
func signal_way(way: int) -> void:
	for side: int in visual["indicators"]:
		(visual["body"] as MeshInstance3D).set_surface_override_material(int(visual["indicators"][side]), VehicleModel.light_material("blink" if way == side or way == 2 else ("ind_l" if side < 0 else "ind_r")))


## Its axles come to the height that the lorry had one trailer's length ago.
func _place(part: float) -> void:
	var basis_z := car.global_transform.basis.z
	var slope := -basis_z.y
	_rise = lerpf(_rise, slope, part) if part < 1.0 else slope
	var fwd := Vector3(_way.x, _rise, _way.z).normalized()
	var turned := Basis.looking_at(fwd, Vector3.UP)
	global_transform = Transform3D(turned, car.global_position + _off - turned * _pin)


static func _level(way: Vector3) -> Vector3:
	way.y = 0.0
	return way.normalized() if way.length() > 0.01 else Vector3.FORWARD
