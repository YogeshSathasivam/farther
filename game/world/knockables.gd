class_name Knockables
extends Node3D
## Small roadside things the player's vehicle can knock over: signs, cones, boards.
## They stand as plain scenery until hit, then become loose bodies for a while.

const KEEP := 40.0 # seconds a knocked thing lies about

var world: Node3D
var vehicle: Vehicle
var items: Array = [] # [{node, radius, height, mass}] or [{mmi, index, local, radius, height, mass}]
var loose: Array = [] # [[body, seconds left]]
var knocked := 0
var _tick := 0


## A whole node (a sign on its post). Its origin is at ground level.
func add_node(node: Node3D, radius: float, height: float, mass: float) -> void:
	items.append({"node": node, "radius": radius, "height": height, "mass": mass})


## Every instance of a MultiMesh (a line of cones). mesh_height is the height of one.
func add_multimesh(mmi: MultiMeshInstance3D, radius: float, mesh_height: float, mass: float) -> void:
	for i in mmi.multimesh.instance_count:
		items.append({"mmi": mmi, "index": i, "local": mmi.multimesh.get_instance_transform(i).origin, "radius": radius, "height": mesh_height, "mass": mass})


func _physics_process(dt: float) -> void:
	for i in range(loose.size() - 1, -1, -1):
		loose[i][1] -= dt
		var body: RigidBody3D = loose[i][0]
		if loose[i][1] <= 0.0 or not is_instance_valid(body):
			if is_instance_valid(body):
				body.queue_free()
			loose.remove_at(i)
	_tick += 1
	if _tick % 2 != 0 or vehicle == null or not is_instance_valid(vehicle):
		return
	var speed := vehicle.linear_velocity.length()
	if speed < 1.5:
		return
	var inv := vehicle.global_transform.affine_inverse()
	var here := vehicle.global_position
	var half_w := float(vehicle.spec["width"]) * 0.5
	var half_l := float(vehicle.spec["length"]) * 0.5
	for i in range(items.size() - 1, -1, -1):
		var it: Dictionary = items[i]
		var pos: Vector3
		# The scenery these belong to is unloaded as the player moves on, so look before touching.
		var raw: Variant = it["node"] if it.has("node") else it["mmi"]
		if not is_instance_valid(raw) or not (raw as Node).is_inside_tree():
			items.remove_at(i)
			continue
		if it.has("node"):
			pos = (raw as Node3D).global_position
		else:
			pos = (raw as Node3D).global_transform * (it["local"] as Vector3)
		if absf(pos.x - here.x) > 8.0 or absf(pos.z - here.z) > 8.0:
			continue
		var local := inv * pos
		var r: float = it["radius"]
		if absf(local.x) < half_w + r and absf(local.z) < half_l + r and local.y > -1.5 and local.y < 2.5:
			_knock(it, pos, speed)
			items.remove_at(i)


func _knock(it: Dictionary, pos: Vector3, speed: float) -> void:
	knocked += 1
	var body := RigidBody3D.new()
	body.mass = it["mass"]
	body.collision_layer = 8
	body.collision_mask = 1
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	var h: float = it["height"]
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(float(it["radius"]) * 2.0, 0.12), h, maxf(float(it["radius"]) * 2.0, 0.12))
	shape.shape = box
	add_child(body)
	if it.has("node"):
		var n: Node3D = it["node"]
		var xf := n.global_transform
		shape.position = Vector3(0.0, h * 0.5, 0.0)
		body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		body.center_of_mass = Vector3(0.0, h * 0.5, 0.0)
		body.global_transform = xf
		n.get_parent().remove_child(n)
		body.add_child(n)
		n.transform = Transform3D.IDENTITY
	else:
		var m: MultiMeshInstance3D = it["mmi"]
		# Take the cone out of the row and stand a loose one in its place.
		m.multimesh.set_instance_transform(int(it["index"]), Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0.0, -50.0, 0.0)))
		var mi := MeshInstance3D.new()
		mi.mesh = m.multimesh.mesh
		body.add_child(mi)
		body.global_position = pos
	body.add_child(shape)
	body.reset_physics_interpolation()
	# Thrown the way the car is going, up a little, and spinning.
	var v := vehicle.linear_velocity
	var light := clampf(40.0 / maxf(float(it["mass"]), 1.0), 0.5, 1.2)
	body.linear_velocity = v * (0.9 * light) + Vector3.UP * minf(1.0 + speed * 0.08, 4.0)
	var side := v.cross(Vector3.UP).normalized()
	body.angular_velocity = side * -minf(speed * 0.5, 9.0) + Vector3(randf_range(-2.0, 2.0), randf_range(-3.0, 3.0), randf_range(-2.0, 2.0))
	# The car feels it: a small loss of speed and a knock through the wheel and speakers.
	var share := float(it["mass"]) / (vehicle.mass + float(it["mass"]))
	vehicle.linear_velocity -= v * share
	vehicle.impact.emit(clampf(1.0 + speed * share * 12.0, 1.0, 5.0))
	loose.append([body, KEEP])


## Loose things move with everything else when the world is recentred.
func shift(delta: Vector3) -> void:
	for l: Array in loose:
		if is_instance_valid(l[0]):
			(l[0] as RigidBody3D).global_position += delta
			(l[0] as RigidBody3D).reset_physics_interpolation()
