class_name VehicleDoors
extends RefCounted
## The doors of one vehicle that really open. Each is told to open or shut by the name it has in the
## vehicle's "doors" list, and moves by itself: hinged doors swing, vans' slide back, buses' pop out and part.

## Told when a door starts to move, so it can be heard and people can wait for it.
signal moving(name: String, opening: bool)
## Told when it has stopped, fully open or shut.
signal stopped(name: String, is_open: bool)

const SECONDS := {"hinged": 0.9, "slide": 1.7, "plug": 1.9}

var share := {} # name -> 0 shut .. 1 open
var _want := {}
var _parts := {} # name -> [[node, kind, side, way], ...]
var _kinds := {}
var _spec: Dictionary


func setup(spec: Dictionary) -> void:
	_spec = spec
	share.clear()
	_want.clear()
	_parts.clear()
	_kinds.clear()


## Takes a part named door_<name>_<l or r>[_glass]; a bus door has two leaves, <name>_a and <name>_b.
func add(part: String, node: Node3D) -> void:
	var bits := part.trim_prefix("door_").trim_suffix("_glass").split("_")
	var side := -1 if bits[-1] == "l" else 1
	var base := bits[0]
	var way := 0.0
	if bits.size() > 2:
		way = -1.0 if bits[1] == "a" else 1.0
	for d: Dictionary in _spec.get("doors", []):
		var n: String = d["name"]
		if int(d["side"]) == side and (n == base or n == base + ("_left" if side < 0 else "_right")):
			if not _parts.has(n):
				_parts[n] = []
				share[n] = 0.0
				_want[n] = 0.0
				_kinds[n] = d["kind"]
			node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # it moves in every frame
			_parts[n].append([node, side, way, float(d.get("width", 1.2))])


## The names of the doors that can move.
func names() -> Array:
	return _parts.keys()


func open(name: String, on: bool = true) -> void:
	if not _parts.has(name) or (_want[name] > 0.5) == on:
		return
	_want[name] = 1.0 if on else 0.0
	moving.emit(name, on)


func open_all(on: bool = true) -> void:
	for n: String in _parts:
		open(n, on)


func is_open(name: String) -> bool:
	return float(share.get(name, 0.0)) > 0.98


func any_open() -> bool:
	for n: String in share:
		if share[n] > 0.0 or _want[n] > 0.0:
			return true
	return false


func process(dt: float) -> void:
	for n: String in _parts:
		if share[n] == _want[n]:
			continue
		share[n] = move_toward(float(share[n]), float(_want[n]), dt / float(SECONDS[_kinds[n]]))
		_pose(n)
		if share[n] == _want[n]:
			stopped.emit(n, share[n] > 0.5)


func _pose(n: String) -> void:
	var s: float = share[n]
	for p: Array in _parts[n]:
		var node: Node3D = p[0]
		var side := float(p[1])
		match String(_kinds[n]):
			"hinged":
				node.rotation.y = side * smoothstep(0.0, 1.0, s) * 1.15
			"slide":
				node.position = Vector3(side * 0.085 * smoothstep(0.0, 0.22, s), 0.0, smoothstep(0.12, 1.0, s) * 1.12)
			"plug":
				node.position = Vector3(side * 0.10 * smoothstep(0.0, 0.30, s), 0.0, float(p[2]) * smoothstep(0.18, 1.0, s) * float(p[3]) * 0.49)
