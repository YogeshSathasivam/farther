class_name VehicleVisual
extends Node3D
## What a vehicle looks like: body, wheels that follow the suspension, lights.
## Uses the modelled body from assets/vehicles when there is one, and a simple
## stand-in shape otherwise.

var vehicle: Vehicle
var spec: Dictionary
var wheel_nodes: Array[Node3D] = []
var spin_nodes: Array[Node3D] = []
var body: Node3D
var paint: StandardMaterial3D
var lights_on := false
var headlights: Array[SpotLight3D] = []
var tail_material: StandardMaterial3D
var head_material: StandardMaterial3D
var reverse_material: StandardMaterial3D
var steering_wheel: Node3D
var needle_rpm: Node3D
var needle_speed: Node3D
var is_player := false


func setup(v: Vehicle, colour: Color = Color(-1, 0, 0)) -> void:
	vehicle = v
	spec = v.spec
	for c in get_children():
		c.queue_free()
	wheel_nodes.clear()
	spin_nodes.clear()
	headlights.clear()
	var path := "res://assets/vehicles/%s.glb" % v.spec_id
	if ResourceLoader.exists(path):
		VehicleModel.build(self, path, colour if colour.r >= 0.0 else spec["paint"])
	else:
		_build_stand_in(colour if colour.r >= 0.0 else spec["paint"])
	_build_lights()


func _build_stand_in(colour: Color) -> void:
	var length: float = spec["length"]
	var width: float = spec["width"]
	var height: float = spec["height"]
	var clearance: float = spec["clearance"]
	body = Node3D.new()
	add_child(body)
	paint = StandardMaterial3D.new()
	paint.albedo_color = colour
	paint.metallic = 0.6
	paint.roughness = 0.35
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.08
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.04, 0.05)
	glass.roughness = 0.05
	glass.metallic = 0.8
	var lower_h := (height - clearance) * 0.52
	_box(body, Vector3(width, lower_h, length), Vector3(0.0, clearance + lower_h * 0.5, 0.0), paint)
	var cabin_h := (height - clearance) * 0.48
	var cabin_len := length * (0.5 if spec_id() != "truck" else 0.2)
	var cabin_z := length * (0.06 if spec_id() != "truck" else -0.36)
	_box(body, Vector3(width * 0.86, cabin_h, cabin_len), Vector3(0.0, clearance + lower_h + cabin_h * 0.5, cabin_z), glass)
	_box(body, Vector3(width * 0.88, 0.04, cabin_len * 0.9), Vector3(0.0, height - 0.02, cabin_z), paint)
	if spec_id() == "truck":
		_box(body, Vector3(width, height - clearance - 0.5, length * 0.68), Vector3(0.0, clearance + 0.5 + (height - clearance - 0.5) * 0.5, length * 0.14), paint)
	var tyre := StandardMaterial3D.new()
	tyre.albedo_color = Color(0.035, 0.035, 0.04)
	tyre.roughness = 0.9
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.7, 0.72, 0.75)
	rim.metallic = 1.0
	rim.roughness = 0.3
	for i in 4:
		var pivot := Node3D.new()
		add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		var radius := vehicle.ray_setup[i * 6 + 5]
		var mesh := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = radius
		cyl.bottom_radius = radius
		cyl.height = spec["wheel_width"]
		cyl.radial_segments = 24
		mesh.mesh = cyl
		mesh.material_override = tyre
		mesh.rotation.z = PI * 0.5
		spin.add_child(mesh)
		var hub := MeshInstance3D.new()
		var hub_mesh := CylinderMesh.new()
		hub_mesh.top_radius = radius * 0.62
		hub_mesh.bottom_radius = radius * 0.62
		hub_mesh.height = float(spec["wheel_width"]) + 0.012
		hub_mesh.radial_segments = 5
		hub.mesh = hub_mesh
		hub.material_override = rim
		hub.rotation.z = PI * 0.5
		spin.add_child(hub)
		wheel_nodes.append(pivot)
		spin_nodes.append(spin)


func spec_id() -> String:
	return vehicle.spec_id


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
	return m


func _build_lights() -> void:
	var length: float = spec["length"]
	var width: float = spec["width"]
	var y: float = float(spec["clearance"]) + (float(spec["height"]) - float(spec["clearance"])) * 0.36
	for side: float in [-1.0, 1.0]:
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(side * width * 0.36, y, -length * 0.5 + 0.05)
		lamp.rotation_degrees = Vector3(-5.0, 0.0, 0.0)
		lamp.spot_range = 90.0
		lamp.spot_angle = 34.0
		lamp.spot_angle_attenuation = 0.7
		lamp.spot_attenuation = 0.9
		lamp.light_energy = 22.0
		lamp.light_color = Color(1.0, 0.96, 0.9)
		lamp.shadow_enabled = false
		lamp.visible = false
		add_child(lamp)
		headlights.append(lamp)


func set_lights(on: bool) -> void:
	lights_on = on
	for i in headlights.size():
		headlights[i].visible = on
		# One shadow-casting lamp is enough and costs half as much.
		headlights[i].shadow_enabled = on and is_player and i == 0
	if head_material != null:
		head_material.emission_energy_multiplier = 6.0 if on else 0.0


func _physics_process(_dt: float) -> void:
	if vehicle == null or wheel_nodes.is_empty():
		return
	for i in 4:
		var pivot := wheel_nodes[i]
		pivot.position = vehicle.wheel_local_position(i)
		pivot.rotation.y = -vehicle.wheel_steer_angle(i)
		spin_nodes[i].rotation.x = -vehicle.wheel_spin[i]
	if tail_material != null:
		var braking := vehicle.in_brake > 0.05
		tail_material.emission_energy_multiplier = 5.0 if braking else (1.2 if lights_on else 0.0)
	if reverse_material != null:
		reverse_material.emission_energy_multiplier = 3.0 if vehicle.gear < 0 or (vehicle.speed < -0.3 and vehicle.in_throttle > 0.0) else 0.0
	if steering_wheel != null:
		steering_wheel.rotation.z = -vehicle.in_steer * deg_to_rad((PlayerDriver.lock_degrees(spec) if is_player else float(spec["lock_to_lock_deg"])) * 0.5)
	# Dials sweep 240 degrees; the red part of the rev counter starts at 82 %.
	if needle_rpm != null:
		needle_rpm.rotation.z = deg_to_rad(120.0 - 240.0 * clampf(vehicle.rpm / (float(spec["redline_rpm"]) / 0.85), 0.0, 1.0))
	if needle_speed != null:
		needle_speed.rotation.z = deg_to_rad(120.0 - 240.0 * clampf(vehicle.speed_kmh() / float(spec.get("dial_kmh", 260.0)), 0.0, 1.0))
