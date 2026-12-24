class_name VehicleModel
extends RefCounted
## Turns a vehicle model file into a working car: gives every surface its game
## material, copies the one wheel to each corner, and hands the parts that move
## or light up to the VehicleVisual.

static var _shared := {}


static func build(visual: VehicleVisual, path: String, colour: Color) -> void:
	var scene: PackedScene = load(path)
	var root: Node3D = scene.instantiate()
	visual.add_child(root)
	visual.body = root
	var own := {}
	visual.paint = _paint(colour)
	own["paint"] = visual.paint
	visual.head_material = _lamp(Color(0.95, 0.96, 0.98), Color(1.0, 0.96, 0.88), 0.2)
	own["headlight"] = visual.head_material
	visual.tail_material = _lamp(Color(0.5, 0.008, 0.008), Color(1.0, 0.06, 0.03), 0.0)
	own["taillight"] = visual.tail_material
	visual.reverse_material = _lamp(Color(0.8, 0.8, 0.8), Color(1.0, 1.0, 1.0), 0.3)
	own["reverse"] = visual.reverse_material
	var spin_mesh: MeshInstance3D
	var fixed_mesh: MeshInstance3D
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var mat_name: String = src.resource_name if src != null else ""
			mi.set_surface_override_material(s, own[mat_name] if own.has(mat_name) else shared(mat_name))
		match String(mi.name):
			"wheel_spin":
				spin_mesh = mi
			"wheel_fixed":
				fixed_mesh = mi
			"glass":
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"steering_wheel":
				visual.steering_wheel = _on_holder(mi)
			"needle_rpm":
				visual.needle_rpm = _on_holder(mi)
			"needle_speed":
				visual.needle_speed = _on_holder(mi)
	if spin_mesh == null:
		return
	var spec := visual.spec
	var half_track := float(spec["track"]) * 0.5
	var half_base := float(spec["wheelbase"]) * 0.5
	var radius: float = spec["wheel_radius"]
	var twin: bool = spec.get("twin_rear", false)
	for i in 4:
		var left := i % 2 == 0
		var pivot := Node3D.new()
		pivot.position = Vector3(-half_track if left else half_track, radius, -half_base if i < 2 else half_base)
		visual.add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		var offsets := [0.0]
		if twin and i >= 2:
			offsets = [0.0, -float(spec["wheel_width"]) * 1.12]
		for off: float in offsets:
			var w := spin_mesh.duplicate() as MeshInstance3D
			w.transform = Transform3D.IDENTITY
			w.position.x = off * (-1.0 if left else 1.0)
			if left:
				w.rotation.y = PI
			spin.add_child(w)
		if fixed_mesh != null:
			var f := fixed_mesh.duplicate() as MeshInstance3D
			f.transform = Transform3D.IDENTITY
			if left:
				f.rotation.y = PI
			pivot.add_child(f)
		visual.wheel_nodes.append(pivot)
		visual.spin_nodes.append(spin)
	spin_mesh.queue_free()
	if fixed_mesh != null:
		fixed_mesh.queue_free()


## Puts a part on a holder that keeps its place and tilt, so the part itself
## can simply be turned about its own axis.
static func _on_holder(mi: MeshInstance3D) -> Node3D:
	var holder := Node3D.new()
	holder.transform = mi.transform
	mi.get_parent().add_child(holder)
	mi.get_parent().remove_child(mi)
	holder.add_child(mi)
	mi.transform = Transform3D.IDENTITY
	return mi


static func _paint(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.metallic = 0.72
	m.metallic_specular = 0.6
	m.roughness = 0.34
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.03
	return m


static func _lamp(albedo: Color, glow: Color, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metal
	m.roughness = 0.12
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.02
	m.emission_enabled = true
	m.emission = glow
	m.emission_energy_multiplier = 0.0
	return m


static func _plain(albedo: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metal
	return m


static func _glow(albedo: Color, glow: Color, energy: float) -> StandardMaterial3D:
	var m := _plain(albedo, 0.4)
	m.emission_enabled = true
	m.emission = glow
	m.emission_energy_multiplier = energy
	return m


## Materials every car shares.
static func shared(mat_name: String) -> StandardMaterial3D:
	if _shared.has(mat_name):
		return _shared[mat_name]
	var m: StandardMaterial3D
	match mat_name:
		"glass":
			m = _plain(Color(0.02, 0.03, 0.035, 0.5), 0.02)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic_specular = 0.9
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
			m.clearcoat_roughness = 0.01
		"pillar", "trim":
			m = _plain(Color(0.012, 0.012, 0.014), 0.22)
		"well", "under":
			m = _plain(Color(0.012, 0.012, 0.012), 0.95)
		"liner":
			m = _plain(Color(0.3, 0.3, 0.305), 0.95)
		"lamp_chrome":
			m = _plain(Color(0.62, 0.64, 0.67), 0.16, 0.95)
			m.clearcoat_enabled = true
			m.clearcoat_roughness = 0.02
		"drl":
			m = _glow(Color(0.95, 0.95, 0.95), Color(0.9, 0.95, 1.0), 2.2)
		"chrome":
			m = _plain(Color(0.9, 0.9, 0.9), 0.08, 1.0)
		"indicator":
			m = _plain(Color(0.85, 0.36, 0.03), 0.15)
			m.clearcoat_enabled = true
		"grille", "lamp_dark":
			m = _plain(Color(0.01, 0.01, 0.012), 0.45)
		"line":
			m = _plain(Color(0.004, 0.004, 0.004), 0.8)
		"plate":
			m = _plain(Color(0.82, 0.82, 0.78), 0.45)
		"tyre":
			m = _plain(Color(0.018, 0.018, 0.02), 0.82)
		"rim":
			m = _plain(Color(0.78, 0.79, 0.81), 0.24, 1.0)
		"rim_dark":
			m = _plain(Color(0.06, 0.06, 0.065), 0.3, 1.0)
		"disc":
			m = _plain(Color(0.5, 0.5, 0.5), 0.38, 1.0)
		"caliper":
			m = _plain(Color(0.6, 0.04, 0.03), 0.35)
		"dash":
			m = _plain(Color(0.12, 0.12, 0.125), 0.7)
		"seat":
			m = _plain(Color(0.17, 0.17, 0.175), 0.8)
		"seat_accent":
			m = _plain(Color(0.26, 0.26, 0.265), 0.9)
		"carpet":
			m = _plain(Color(0.06, 0.06, 0.062), 0.98)
		"screen":
			m = _glow(Color(0.008, 0.01, 0.014), Color(0.25, 0.5, 0.9), 0.02)
			m.roughness = 0.08
		"dial":
			m = _plain(Color(0.008, 0.008, 0.01), 0.5)
		"tick":
			m = _glow(Color(0.9, 0.9, 0.9), Color(0.9, 0.95, 1.0), 0.5)
		"tick_red":
			m = _glow(Color(0.9, 0.08, 0.04), Color(1.0, 0.1, 0.05), 0.5)
		"needle":
			m = _glow(Color(0.95, 0.3, 0.05), Color(1.0, 0.35, 0.05), 1.2)
		"wheel_leather":
			m = _plain(Color(0.08, 0.08, 0.084), 0.55)
		"metal":
			m = _plain(Color(0.6, 0.6, 0.62), 0.3, 1.0)
		"mirror":
			m = _plain(Color(0.9, 0.92, 0.95), 0.02, 1.0)
		"box":
			m = _plain(Color(0.86, 0.86, 0.84), 0.45)
		"frame":
			m = _plain(Color(0.03, 0.03, 0.034), 0.6, 0.4)
		"bed":
			m = _plain(Color(0.03, 0.03, 0.033), 0.85)
		_:
			m = _plain(Color(0.5, 0.5, 0.5), 0.6)
	_shared[mat_name] = m
	return m


# --- Light copies for traffic and parked cars ---

static var _light := {}
static var _light_meshes := {}


static func light_material(mat_name: String, colour: Color = Color.WHITE) -> StandardMaterial3D:
	var id := mat_name if mat_name != "paint" else "paint_%s" % colour.to_html(false)
	if _light.has(id):
		return _light[id]
	var m: StandardMaterial3D
	match mat_name:
		"paint":
			m = _plain(colour, 0.36, 0.6)
			m.clearcoat_enabled = true
			m.clearcoat_roughness = 0.05
		"glass_dark":
			m = _plain(Color(0.025, 0.035, 0.045), 0.04, 0.0)
			m.metallic_specular = 0.9
			m.clearcoat_enabled = true
			m.clearcoat_roughness = 0.02
		"headlight":
			m = _lamp(Color(0.8, 0.82, 0.85), Color(1.0, 0.96, 0.88), 0.6)
		"taillight":
			m = _lamp(Color(0.45, 0.01, 0.01), Color(1.0, 0.06, 0.03), 0.0)
		"brake":
			m = _lamp(Color(0.45, 0.01, 0.01), Color(1.0, 0.06, 0.03), 0.0)
			m.emission_energy_multiplier = 5.0
		"box":
			m = _plain(Color(0.84, 0.84, 0.82), 0.5)
		"metal":
			m = _plain(Color(0.62, 0.63, 0.65), 0.3, 1.0)
		_:
			m = _plain(Color(0.014, 0.014, 0.016), 0.6)
	_light[id] = m
	return m


## Builds the light copy of a vehicle. Returns the node, its four wheels, the
## body mesh and which of its surfaces is the tail lamps (-1 if none).
static func light(id: String, colour: Color) -> Dictionary:
	if not _light_meshes.has(id):
		var scene: PackedScene = load("res://assets/vehicles/%s_lod.glb" % id)
		var src: Node3D = scene.instantiate()
		var entry := {}
		for node: Node in src.find_children("*", "MeshInstance3D", true, false):
			entry[String(node.name)] = (node as MeshInstance3D).mesh
		src.free()
		_light_meshes[id] = entry
	var meshes: Dictionary = _light_meshes[id]
	var spec: Dictionary = VehicleSpecs.SPECS[id]
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = meshes["lod_body"]
	var tail := -1
	for s in body.mesh.get_surface_count():
		var src_mat := body.mesh.surface_get_material(s)
		var mat_name: String = src_mat.resource_name if src_mat != null else ""
		body.set_surface_override_material(s, light_material(mat_name, colour))
		if mat_name == "taillight":
			tail = s
	body.visibility_range_end = 900.0
	root.add_child(body)
	var wheels: Array[Node3D] = []
	var wheel_mesh: Mesh = meshes["lod_tyre"]
	var half_track := float(spec["track"]) * 0.5
	var half_base := float(spec["wheelbase"]) * 0.5
	for i in 4:
		var left := i % 2 == 0
		var pivot := Node3D.new()
		pivot.position = Vector3(-half_track if left else half_track, float(spec["wheel_radius"]), -half_base if i < 2 else half_base)
		root.add_child(pivot)
		var w := MeshInstance3D.new()
		w.mesh = wheel_mesh
		for s in wheel_mesh.get_surface_count():
			var src_mat := wheel_mesh.surface_get_material(s)
			w.set_surface_override_material(s, light_material(src_mat.resource_name if src_mat != null else ""))
		if left:
			w.rotation.y = PI
		w.visibility_range_end = 250.0
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(w)
		wheels.append(pivot)
	return {"root": root, "wheels": wheels, "body": body, "tail": tail}
