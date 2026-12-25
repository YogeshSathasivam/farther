class_name Rider
extends Node3D
## Somebody who waits, gets in, rides along and gets out again. Shown by the people of the game when they are
## there, and otherwise by a plain figure. Keeps its own time, so a job never waits for ever for somebody who is stuck.

signal in_seat
signal gone

const PACE := 1.45 # metres a second
const LONGEST := 14.0 # seconds before a walk is taken as done

enum {WAITING, COMING, RIDING, LEAVING, AWAY}

static var people: Object # the People of this world, once there are any

var world: World
var state := WAITING
var body: Object # a Person
var _walk: Array[Vector3] = []
var _late := 0.0
var _figure: MeshInstance3D
var _bob := 0.0
var _tells := false # the body says itself when it is in and out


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
			body.connect("left", func() -> void:
				if state == LEAVING:
					_done())
	if body == null:
		_figure = MeshInstance3D.new()
		var m := CapsuleMesh.new()
		m.radius = 0.22
		m.height = 1.72
		m.radial_segments = 10
		m.rings = 3
		_figure.mesh = m
		_figure.position.y = 0.86
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.from_hsv(float(absi(look_seed) % 360) / 360.0, 0.35, 0.45)
		mat.roughness = 0.9
		_figure.material_override = mat
		add_child(_figure)


func wave() -> void:
	if body != null and body.has_method("wave"):
		body.call("wave")


## The name of a door; null leaves the choice of the nearest to the people.
static func _which(door: Dictionary) -> Variant:
	var name := String(door.get("name", ""))
	return name if name != "" else null


## Walks to the door and gets in.
func board(v: Vehicle, door: Dictionary) -> void:
	if state != WAITING:
		return
	state = COMING
	_late = 0.0
	if body != null and body.has_method("board"):
		body.call("board", v, _which(door))
	_walk = [v.global_transform * (door["step"] as Vector3)]


## Gets out and walks off.
func leave(v: Vehicle, door: Dictionary, away: Array[Vector3]) -> void:
	state = LEAVING
	_late = 0.0
	var step := v.global_transform * (door["step"] as Vector3)
	step.y = world.ground_at(step)
	global_position = step
	visible = true
	if body != null and body.has_method("leave"):
		body.call("leave", v, _which(door), away)
	_walk = away.duplicate()


## Goes along with everything when the world moves under it.
func shift(by: Vector3) -> void:
	for i in _walk.size():
		_walk[i] += by


func riding() -> bool:
	return state == RIDING


func _physics_process(dt: float) -> void:
	if state != COMING and state != LEAVING:
		return
	_late += dt
	var to := _walk[0] if not _walk.is_empty() else global_position
	var rel := Vector3(to.x - global_position.x, 0.0, to.z - global_position.z)
	var step := PACE * dt
	if rel.length() > step:
		global_position += rel.normalized() * step
		global_position.y = world.ground_at(global_position)
		if _figure != null:
			_bob += dt * 9.0
			_figure.position.y = 0.86 + absf(sin(_bob)) * 0.03
	elif not _walk.is_empty():
		_walk.pop_front()
	if (_tells or not _walk.is_empty()) and _late < LONGEST:
		return
	_done()


func _done() -> void:
	if state == COMING:
		state = RIDING
		visible = false
		in_seat.emit()
	else:
		state = AWAY
		if _tells and is_instance_valid(body) and body.has_method("release"):
			body.call("release")
		gone.emit()
		_vanish()


func _vanish() -> void:
	if body == null:
		var t := create_tween()
		t.tween_property(_figure, "transparency", 1.0, 0.8)
		t.tween_callback(queue_free)
	else:
		queue_free()


## No longer needed, wherever it is.
func dismiss() -> void:
	if body != null and body is Node and is_instance_valid(body) and state == WAITING and (body as Object).has_method("walk_to"):
		var on := global_position + global_transform.basis.z * 9.0
		body.call("walk_to", [on])
	if body != null and is_instance_valid(body) and body.has_method("release"):
		body.call("release")
	queue_free()
