class_name TrailerLook
extends Node3D
## What a trailer looks like: plain boxes and wheels for now. A better model only has to fill "wheels" (one node for
## each wheel, axle by axle, left then right) and "legs"; they are moved from here.

var trailer: Trailer
var wheels: Array[Node3D] = []
var legs: Array[Node3D] = []


func build(t: Trailer) -> void:
	trailer = t
	for c in get_children():
		c.queue_free()
	wheels.clear()
	legs.clear()
	var s := t.spec
	var length: float = s["length"]
	var width: float = s["width"]
	var deck: float = s["deck"]
	var top: float = s["height"]
	var frame := _material(Color(0.09, 0.09, 0.10), 0.7)
	var side := _material({"flatbed": Color(0.30, 0.20, 0.12), "tanker": Color(0.62, 0.64, 0.66), "container": Color(0.10, 0.22, 0.36)}.get(t.spec_id, Color(0.82, 0.83, 0.84)), 0.45)
	_box(Vector3(0.0, deck - 0.12, 0.0), Vector3(width * 0.4, 0.24, length * 0.98), frame)
	if t.spec_id == "tanker":
		var tank := CylinderMesh.new()
		tank.height = length * 0.97
		tank.top_radius = (top - deck) * 0.5
		tank.bottom_radius = tank.top_radius
		var m := _part(tank, side)
		m.rotation.x = PI * 0.5
		m.position = Vector3(0.0, (deck + top) * 0.5, 0.0)
	elif t.spec_id == "flatbed":
		_box(Vector3(0.0, deck + 0.06, 0.0), Vector3(width, 0.12, length), side)
		_box(Vector3(0.0, (deck + top) * 0.5, -length * 0.5 + 0.05), Vector3(width, top - deck, 0.08), frame)
	else:
		_box(Vector3(0.0, (deck + top) * 0.5, 0.0), Vector3(width, top - deck, length), side)
	for x: float in [-0.8, 0.8]:
		legs.append(_box(Vector3(x, 0.55, s["legs"]), Vector3(0.14, 1.1, 0.14), frame))
	var tyre := CylinderMesh.new()
	tyre.height = s["wheel_width"]
	tyre.top_radius = s["wheel_radius"]
	tyre.bottom_radius = tyre.top_radius
	for i in t.wheel_count:
		var hub := Node3D.new()
		add_child(hub)
		var m := _part(tyre, frame)
		remove_child(m)
		hub.add_child(m)
		m.rotation.z = PI * 0.5
		wheels.append(hub)
	_move()


func _physics_process(_dt: float) -> void:
	if trailer != null and trailer.tow != null:
		_move()


func _move() -> void:
	for i in wheels.size():
		wheels[i].position = trailer.wheel_local_position(i)
		wheels[i].rotation.x = -trailer.wheel_spin[i]
	for l in legs:
		l.position.y = 0.55 + 0.45 * (1.0 - trailer.legs)


func _box(at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var part := _part(mesh, m)
	part.position = at
	return part


func _part(mesh: Mesh, m: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = m
	add_child(part)
	return part


static func _material(colour: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = rough
	return m
