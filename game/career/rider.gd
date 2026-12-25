class_name Rider
extends Node3D
## Somebody who waits, gets in, rides along and gets out again. Shown by the people of the game; where
## they can show nobody, the job goes on all the same. Keeps its own time, so a job never waits for ever for somebody who is stuck.

signal in_seat
signal gone

const PACE := 1.45 # metres a second
const LONGEST := 14.0 # seconds before a walk is taken as done
const LONGEST_TOLD := 60.0 # the same where the body tells by itself, counted while the vehicle stands

enum {WAITING, COMING, RIDING, LEAVING, AWAY}

var world: World
var state := WAITING
var body: Object # a Person
var _walk: Array[Vector3] = []
var _late := 0.0
var _vehicle: Vehicle
var _tells := false # the body says itself when it is in and out
var _look := 0 # the number their looks come from


func appear(w: World, at: Vector3, facing: Vector3, look_seed: int) -> void:
	world = w
	global_position = at
	if facing.length() > 0.01:
		look_at(at + Vector3(facing.x, 0.0, facing.z), Vector3.UP)
	if "people" in w and w.get("people") != null and (w.get("people") as Object).has_method("spawn_waiting"):
		body = (w.get("people") as Object).call("spawn_waiting", at, facing, look_seed)
		if body != null and body.has_signal("boarded"):
			_tells = true
			body.connect("boarded", func() -> void:
				if state == COMING:
					_done())
			if body.has_signal("left_behind"):
				body.connect("left_behind", func() -> void:
					if state == COMING:
						state = WAITING)
			body.connect("left", func() -> void:
				if state == LEAVING:
					_done())


func wave() -> void:
	if body != null and body.has_method("wave"):
		body.call("wave")


## The name of a door; null leaves the choice of the nearest to the people.
static func _which(door: Dictionary) -> Variant:
	var name := String(door.get("name", ""))
	return name if name != "" else null


## Somebody who already sits in the vehicle, after a break. They are seen again when they get out.
func ride(w: World, look_seed: int) -> void:
	world = w
	state = RIDING
	visible = false
	_look = look_seed


## Walks to the door and gets in.
func board(v: Vehicle, door: Dictionary) -> void:
	if state != WAITING:
		return
	state = COMING
	_late = 0.0
	_vehicle = v
	if body != null and body.has_method("board"):
		body.call("board", v, _which(door))
	_walk = [v.global_transform * (door["step"] as Vector3)]


## Gets out and walks off.
func leave(v: Vehicle, door: Dictionary, away: Array[Vector3]) -> void:
	state = LEAVING
	_late = 0.0
	_vehicle = v
	var step := v.global_transform * (door["step"] as Vector3)
	step.y = world.ground_at(step)
	global_position = step
	visible = true
	if body == null and "people" in world and world.get("people") != null:
		# Came along over a break: they step out beside the door and walk off.
		body = (world.get("people") as Object).call("spawn_waiting", step, away[0] - step if not away.is_empty() else Vector3.FORWARD, _look)
		if body != null and body.has_method("walk_to"):
			body.call("walk_to", away)
	elif body != null and body.has_method("leave"):
		body.call("leave", v, _which(door), away)
	_walk = away.duplicate()


## Goes along with everything when the world moves under it.
func shift(by: Vector3) -> void:
	for i in _walk.size():
		_walk[i] += by


## Whether somebody who is getting out has both feet on the ground, so that the doors can close.
func outside() -> bool:
	return state != LEAVING or not _tells or not is_instance_valid(body) or not String(body.get("busy")) in ["leave", "board", "ride"]


func riding() -> bool:
	return state == RIDING


func _physics_process(dt: float) -> void:
	if state != COMING and state != LEAVING:
		return
	if not _tells or not is_instance_valid(_vehicle) or absf(_vehicle.speed) < 0.6:
		_late += dt
	var to := _walk[0] if not _walk.is_empty() else global_position
	var rel := Vector3(to.x - global_position.x, 0.0, to.z - global_position.z)
	var step := PACE * dt
	if rel.length() > step:
		global_position += rel.normalized() * step
		global_position.y = world.ground_at(global_position)
	elif not _walk.is_empty():
		_walk.pop_front()
	if (_tells or not _walk.is_empty()) and _late < (LONGEST_TOLD if _tells else LONGEST):
		return
	_done()


func _done() -> void:
	if state == COMING:
		state = RIDING
		visible = false
		in_seat.emit()
	else:
		state = AWAY
		if is_instance_valid(body) and body.has_method("release"):
			body.call("release")
		gone.emit()
		queue_free()


## No longer needed, wherever it is.
func dismiss() -> void:
	if body != null and is_instance_valid(body) and body.has_method("release"):
		body.call("release")
	queue_free()
