class_name Knockables
extends Node3D
## Small roadside things the player's vehicle can knock over or break: signs, cones, posts, fences, bushes.
## They stand as plain scenery until hit, then become loose bodies for a while.

const KEEP := 40.0 # seconds a knocked thing lies about
const MOST := 48 # loose pieces at once
const CELL := 16.0

var world: Node3D
var vehicle: Vehicle
## Everything that can be knocked over, by 16 m square of the world, so that only what is near the car is looked at.
## Each is {node, radius, height, mass} or {mmi, index, local, radius, height, mass}, with
## "half" (half its length, for panels), "pieces" (what it breaks into) or "bush" where that applies.
var items: Array:
	get:
		var all: Array = []
		for cell: Vector2i in _cells:
			all.append_array(_cells[cell])
		return all
var loose: Array = [] # [[body, seconds left]]
var knocked := 0
var _cells: Dictionary = {}
var _tick := 0
var _leaves: GPUParticles3D


## A whole node (a sign on its post). Its origin is at ground level.
func add_node(node: Node3D, radius: float, height: float, mass: float) -> void:
	_put({"node": node, "radius": radius, "height": height, "mass": mass}, node.global_position)


## Every instance of a MultiMesh (a line of cones). mesh_height is the height of one. Give the numbers the row
## was made from if they are at hand: asking the graphics chip for them holds up a whole frame.
func add_multimesh(mmi: MultiMeshInstance3D, radius: float, mesh_height: float, mass: float, buffer := PackedFloat32Array()) -> void:
	if not buffer.is_empty():
		var row := _row(mmi, buffer)
		for i in row.count():
			var at := row.at(i).origin
			_put({"mmi": mmi, "row": row, "index": i, "local": at, "radius": radius, "height": mesh_height, "mass": mass}, mmi.global_transform * at)
		return
	for i in mmi.multimesh.instance_count:
		var at := mmi.multimesh.get_instance_transform(i).origin
		_put({"mmi": mmi, "index": i, "local": at, "radius": radius, "height": mesh_height, "mass": mass}, mmi.global_transform * at)


## A row of instances together with the numbers it was drawn from. Changing one
## through these avoids fetching them back from the graphics chip, which would hold up a frame.
class Row:
	var mm: MultiMesh
	var data: PackedFloat32Array
	var stride := 12

	func count() -> int:
		return data.size() / stride

	func at(i: int) -> Transform3D:
		var o := i * stride
		return Transform3D(Vector3(data[o], data[o + 4], data[o + 8]), Vector3(data[o + 1], data[o + 5], data[o + 9]), Vector3(data[o + 2], data[o + 6], data[o + 10]), Vector3(data[o + 3], data[o + 7], data[o + 11]))

	func put(i: int, t: Transform3D) -> void:
		var o := i * stride
		for r in 3:
			data[o + r * 4] = t.basis.x[r]
			data[o + r * 4 + 1] = t.basis.y[r]
			data[o + r * 4 + 2] = t.basis.z[r]
			data[o + r * 4 + 3] = t.origin[r]
		mm.buffer = data


static func _row(mmi: MultiMeshInstance3D, buffer: PackedFloat32Array) -> Row:
	var row := Row.new()
	row.mm = mmi.multimesh
	row.data = buffer
	row.stride = 16 if mmi.multimesh.use_custom_data else 12
	return row


## Panels that break apart: pieces is a list of meshes in the panel's own space,
## half how far it reaches each way along its x axis, buffer what the row was made from.
func add_panels(mmi: MultiMeshInstance3D, buffer: PackedFloat32Array, half: float, mesh_height: float, mass: float, pieces: Array) -> void:
	var row := _row(mmi, buffer)
	for i in row.count():
		var at := row.at(i)
		_put({"mmi": mmi, "row": row, "index": i, "local": at.origin, "half": at.basis.x * half, "radius": 0.08, "height": mesh_height, "mass": mass, "pieces": pieces}, mmi.global_transform * at.origin)


## Bushes are run over rather than knocked away: they stay, flattened.
func add_bushes(mmi: MultiMeshInstance3D, buffer: PackedFloat32Array) -> void:
	var row := _row(mmi, buffer)
	for i in row.count():
		var at := row.at(i)
		_put({"mmi": mmi, "row": row, "index": i, "local": at.origin, "bush": at, "radius": 0.25, "height": 1.0, "mass": 12.0}, mmi.global_transform * at.origin)


func _put(it: Dictionary, at: Vector3) -> void:
	var cell := Vector2i(int(floor((at.x + world.origin_x) / CELL)), int(floor((at.z + world.origin_z) / CELL)))
	if not _cells.has(cell):
		_cells[cell] = []
	(_cells[cell] as Array).append(it)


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
	var here := vehicle.global_position
	var mid := Vector2i(int(floor((here.x + world.origin_x) / CELL)), int(floor((here.z + world.origin_z) / CELL)))
	if _tick % 1200 == 0:
		for cell: Vector2i in _cells.keys():
			if absi(cell.x - mid.x) > 150 or absi(cell.y - mid.y) > 150:
				_cells.erase(cell)
	var speed := vehicle.linear_velocity.length()
	if speed < 1.5:
		return
	var inv := vehicle.global_transform.affine_inverse()
	var half_w := float(vehicle.spec["width"]) * 0.5
	var half_l := float(vehicle.spec["length"]) * 0.5
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var list: Array = _cells.get(mid + Vector2i(dx, dz), [])
			for i in range(list.size() - 1, -1, -1):
				var it: Dictionary = list[i]
				# The scenery these belong to is unloaded as the player moves on, so look before touching.
				var raw: Variant = it["node"] if it.has("node") else it["mmi"]
				if not is_instance_valid(raw) or not (raw as Node).is_inside_tree():
					list.remove_at(i)
					continue
				var pos: Vector3 = (raw as Node3D).global_position if it.has("node") else (raw as Node3D).global_transform * (it["local"] as Vector3)
				if absf(pos.x - here.x) > 8.0 or absf(pos.z - here.z) > 8.0:
					continue
				if _touches(it, inv, pos, half_w, half_l):
					list.remove_at(i)
					if it.has("bush"):
						_flatten(it, pos, speed)
					elif it.has("pieces"):
						_break(it, pos, speed)
					else:
						_knock(it, pos, speed)


## Whether the thing (or any part along a panel) is within the car's outline.
func _touches(it: Dictionary, inv: Transform3D, pos: Vector3, half_w: float, half_l: float) -> bool:
	var r: float = it["radius"]
	var half: Vector3 = it.get("half", Vector3.ZERO)
	var steps := 0 if half == Vector3.ZERO else 3
	for k in range(-steps, steps + 1):
		var local := inv * (pos + half * (k / 3.0))
		if absf(local.x) < half_w + r and absf(local.z) < half_l + r and local.y > -1.5 and local.y < 2.5:
			return true
	return false


## Takes one out of a row of instances.
func _hide(it: Dictionary) -> void:
	var gone := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0.0, -50.0, 0.0))
	if it.has("row"):
		(it["row"] as Row).put(int(it["index"]), gone)
	else:
		(it["mmi"] as MultiMeshInstance3D).multimesh.set_instance_transform(int(it["index"]), gone)


## The car feels it: a small loss of speed and a knock through the wheel and speakers.
func _feel(mass: float, give: float) -> void:
	knocked += 1
	var v := vehicle.linear_velocity
	var share := mass / (vehicle.mass + mass)
	vehicle.linear_velocity -= v * share
	vehicle.impact.emit(clampf(give + v.length() * share * 12.0, give, 5.0))


## Splinters a panel: each piece flies off on its own.
func _break(it: Dictionary, pos: Vector3, speed: float) -> void:
	var m: MultiMeshInstance3D = it["mmi"]
	var xf := m.global_transform * (it["row"] as Row).at(int(it["index"]))
	_hide(it)
	var v := vehicle.linear_velocity
	var pieces: Array = it["pieces"]
	for mesh: Mesh in pieces:
		var box := mesh.get_aabb()
		var body := RigidBody3D.new()
		body.mass = maxf(float(it["mass"]) / pieces.size(), 0.5)
		body.collision_layer = 8
		body.collision_mask = 1
		body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = -box.get_center()
		body.add_child(mi)
		var shape := CollisionShape3D.new()
		var solid := BoxShape3D.new()
		solid.size = box.size.max(Vector3.ONE * 0.06)
		shape.shape = solid
		body.add_child(shape)
		add_child(body)
		body.global_transform = Transform3D(xf.basis.orthonormalized(), xf * box.get_center())
		body.reset_physics_interpolation()
		body.linear_velocity = v * randf_range(0.35, 0.95) + Vector3(randf_range(-0.12, 0.12) * speed, minf(0.6 + speed * randf_range(0.04, 0.14), 5.0), randf_range(-0.12, 0.12) * speed)
		body.angular_velocity = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * minf(speed * 0.8, 12.0)
		loose.append([body, KEEP * randf_range(0.5, 1.0)])
	while loose.size() > MOST:
		if is_instance_valid(loose[0][0]):
			(loose[0][0] as Node).queue_free()
		loose.remove_at(0)
	_feel(float(it["mass"]), 1.2)


func _flatten(it: Dictionary, pos: Vector3, speed: float) -> void:
	var m: MultiMeshInstance3D = it["mmi"]
	var at: Transform3D = it["bush"]
	# Bent over the way the car went, and pressed low.
	var ahead := m.global_transform.basis.inverse() * vehicle.linear_velocity.normalized()
	var lean := Basis(Vector3.UP.cross(ahead).normalized(), 0.5)
	(it["row"] as Row).put(int(it["index"]), Transform3D(lean * Basis.from_scale(Vector3(1.15, 0.38, 1.15)) * at.basis, at.origin))
	_burst(pos + Vector3.UP * 0.5, speed)
	_feel(float(it["mass"]), 0.6)


## A handful of torn leaves.
func _burst(at: Vector3, speed: float) -> void:
	if _leaves == null:
		_leaves = GPUParticles3D.new()
		_leaves.amount = 60
		_leaves.lifetime = 1.6
		_leaves.emitting = false
		_leaves.local_coords = false
		var how := ParticleProcessMaterial.new()
		how.gravity = Vector3(0.0, -5.0, 0.0)
		how.damping_min = 1.5
		how.damping_max = 3.0
		how.angle_max = 360.0
		how.angular_velocity_min = -300.0
		how.angular_velocity_max = 300.0
		_leaves.process_material = how
		var leaf := QuadMesh.new()
		leaf.size = Vector2(0.05, 0.08)
		var look := StandardMaterial3D.new()
		look.albedo_color = Color(0.11, 0.17, 0.05)
		look.cull_mode = BaseMaterial3D.CULL_DISABLED
		look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		leaf.material = look
		_leaves.draw_pass_1 = leaf
		add_child(_leaves)
	for i in 14:
		var off := Vector3(randf_range(-0.6, 0.6), randf_range(-0.3, 0.5), randf_range(-0.6, 0.6))
		var fly := vehicle.linear_velocity * randf_range(0.1, 0.45) + off * 2.0 + Vector3.UP * randf_range(0.5, 1.0 + speed * 0.08)
		_leaves.emit_particle(Transform3D(Basis.IDENTITY, at + off), fly, Color.WHITE, Color.BLACK, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)


func _knock(it: Dictionary, pos: Vector3, speed: float) -> void:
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
		_hide(it)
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
	_feel(float(it["mass"]), 1.0)
	loose.append([body, KEEP])


## Loose things move with everything else when the world is recentred.
func shift(delta: Vector3) -> void:
	for l: Array in loose:
		if is_instance_valid(l[0]):
			(l[0] as RigidBody3D).global_position += delta
			(l[0] as RigidBody3D).reset_physics_interpolation()
