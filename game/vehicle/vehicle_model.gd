class_name VehicleModel
extends RefCounted
## Turns a vehicle model file into a working car: gives every surface its game material, puts a
## wheel at each corner, applies the player's options and hands the parts that move or light up
## to the VehicleVisual.

## The rim each vehicle leaves the factory with, and how its designs are named in rims.glb.
const RIMS := ["", "rim_split", "rim_mesh", "rim_turbine", "rim_dish", "rim_classic"]
const RIM_SIZE := Vector2(0.235, 0.125) # radius and half width the rims are drawn at
const TINTS := [0.10, 0.28, 0.62, 0.90]

static var _rims := {}
static var _asked := {} # path -> what was read ahead, null until it is there
## A folder to load freshly built models from instead of the game's own, for the studio viewer.
static var folder := "res://assets/vehicles"


static func open(name: String) -> Node3D:
	var path := "%s/%s.glb" % [folder, name]
	if folder.begins_with("res://"):
		return (load(path) as PackedScene).instantiate() if ResourceLoader.exists(path) else null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	return doc.generate_scene(state) as Node3D if doc.append_from_file(path, state) == OK else null


static func rim_mesh(name: String) -> Mesh:
	if _rims.is_empty():
		var root := open("rims")
		if root == null:
			return null
		for node: Node in root.find_children("*", "MeshInstance3D", true, false):
			_rims[String(node.name)] = (node as MeshInstance3D).mesh
		root.free()
	return _rims.get(name)


## Starts reading a vehicle's files on a thread, so that building it does not have to wait for the disk.
static func ask(id: String) -> void:
	if not folder.begins_with("res://"):
		return
	for name: String in [id, "rims", "driver_arms"]:
		var path := "%s/%s.glb" % [folder, name]
		if not _asked.has(path) and ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
			_asked[path] = null


## Whether all that was asked for is there. It is held until let_go().
static func there() -> bool:
	var all := true
	for path: String in _asked:
		if _asked[path] != null:
			continue
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			all = false
		else:
			_asked[path] = ResourceLoader.load_threaded_get(path)
	return all


static func let_go() -> void:
	if there():
		_asked.clear()


static func build(visual: VehicleVisual, id: String, colour: Color) -> bool:
	for step in build_steps(visual, id, colour):
		step.call()
	return visual.body != null


## The same in pieces, for spreading over several frames.
static func build_steps(visual: VehicleVisual, id: String, colour: Color) -> Array[Callable]:
	var meshes := {}
	return [_open_body.bind(visual, id), _mix.bind(visual, colour), _dress_body.bind(visual, meshes), _seat_driver.bind(visual, meshes), _finish.bind(visual, meshes)]


static func _open_body(visual: VehicleVisual, id: String) -> void:
	visual.body = open(id)
	if visual.body != null:
		visual.add_child(visual.body)


static func _option(visual: VehicleVisual, key: String) -> Variant:
	return visual.options.get(key, VehicleOptions.DEFAULTS[key])


static func _mix(visual: VehicleVisual, colour: Color) -> void:
	if visual.body == null:
		return
	var spec := visual.spec
	var look: Dictionary = spec.get("look", {})
	# Materials this vehicle has to itself.
	var own := {}
	for n: String in VehicleMaterials.LAMPS:
		own[n] = VehicleMaterials.lamp(n)
	visual.lamps = own.duplicate()
	var finish := int(_option(visual, "drive/finish"))
	if finish < 0:
		finish = int(look.get("finish", 0))
	visual.paint = VehicleMaterials.paint(colour, finish)
	own["paint"] = visual.paint
	var roof := int(_option(visual, "drive/two_tone"))
	if roof < 0:
		roof = int(look.get("roof", 0))
	match roof:
		1: visual.roof_paint = VehicleMaterials.paint(Color(0.008, 0.008, 0.009), 1)
		2: visual.roof_paint = VehicleMaterials.paint(Color(0.86, 0.86, 0.84), 1)
		3: visual.roof_paint = VehicleMaterials.carbon()
		_: visual.roof_paint = visual.paint
	own["paint_roof"] = visual.roof_paint
	var stripe_i := int(_option(visual, "drive/stripe"))
	var stripe: Color = VehicleOptions.PAINTS[stripe_i][1] if stripe_i >= 0 else look.get("stripe", Color(0.02, 0.02, 0.022))
	own["paint_stripe"] = VehicleMaterials.paint(stripe, int(look.get("stripe_finish", finish)))
	var tint: float = TINTS[clampi(int(_option(visual, "drive/tint")), 0, 3)]
	for g: String in ["glass_ws", "glass"]:
		var m := VehicleMaterials.glass(Color(0.018, 0.026, 0.026, 0.08 if g == "glass_ws" else tint))
		own[g] = m
		visual.glass.append(m)
	var trim_i := int(_option(visual, "drive/trim"))
	var trim: Color = VehicleOptions.TRIMS[trim_i][1] if trim_i >= 0 else look.get("trim", Color(0.026, 0.026, 0.028))
	for n: String in ["seat_side", "leather_b"]:
		own[n] = VehicleMaterials.make(n)
		own[n].albedo_color = trim
	visual.mirror = ShaderMaterial.new()
	visual.mirror.shader = load("res://game/shaders/mirror.gdshader")
	own["mirror"] = visual.mirror
	own["seat_insert"] = VehicleMaterials.make("seat_insert")
	own["seat_insert"].albedo_color = trim.lerp(Color(0.03, 0.03, 0.032), float(look.get("insert_dark", 0.35)))
	own["accent"] = _accent(String(look.get("accent", "aluminium"))) if look.get("accent", "") != "paint" else visual.paint
	for n: String in ["taxi_sign", "tube_light", "bell"]:
		own[n] = VehicleMaterials.make(n)
	var rim_i := int(_option(visual, "drive/rim_colour"))
	var rim_colour: Color = VehicleOptions.RIM_COLOURS[rim_i][1] if rim_i >= 0 else look.get("rim_colour", Color(0.62, 0.63, 0.65))
	own["rim"] = VehicleMaterials.make("rim")
	own["rim"].set_shader_parameter("colour", rim_colour)
	if rim_colour.s > 0.4 and rim_colour.v > 0.5 or rim_colour.v > 0.8:
		own["rim"].set_shader_parameter("metal", 0.2 if rim_colour.v > 0.8 and rim_colour.s < 0.2 else 0.75)
	var cal_i := int(_option(visual, "drive/caliper"))
	own["caliper"] = VehicleMaterials.make("caliper")
	own["caliper"].albedo_color = VehicleOptions.CALIPERS[cal_i][1] if cal_i >= 0 else look.get("caliper", Color(0.1, 0.1, 0.11))
	own["tyre"] = VehicleMaterials.make("tyre")
	own["tyre"].set_shader_parameter("blocky", float(look.get("blocky", 0.0)))
	own["tyre"].set_shader_parameter("radius", float(spec["wheel_radius"]))
	own["disc"] = VehicleMaterials.make("disc")
	visual.tyre = own["tyre"]
	if look.has("grille"):
		own["grille"] = VehicleMaterials.make("grille")
		own["grille"].set_shader_parameter("style", int(look["grille"]))
	visual.own = own


static func _dress_body(visual: VehicleVisual, meshes: Dictionary) -> void:
	var root := visual.body
	if root == null:
		return
	var own := visual.own
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		meshes[String(mi.name)] = mi
		_dress(mi, own)
	if meshes.has("glass"):
		(meshes["glass"] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if meshes.has("lens"):
		(meshes["lens"] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not meshes.has("steering_rim") and meshes.has("steering_wheel"):
		meshes["steering_rim"] = meshes["steering_wheel"] # its name in older model files
	for n: String in ["interior", "column", "steering_rim", "cluster", "screen", "wiper_l", "wiper_r"]:
		if meshes.has(n):
			(meshes[n] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if n == "interior" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(meshes[n] as MeshInstance3D).visibility_range_end = 60.0
	for n: String in meshes:
		if n.ends_with("_glass"):
			(meshes[n] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if n.begins_with("door_"):
			visual.doors.add(n, _on_holder(meshes[n]))
		elif n.begins_with("display") or n.begins_with("meter") or n.begins_with("taxi_word"):
			visual.boards[n] = meshes[n]
	if meshes.has("steering_rim"):
		visual.steering_wheel = _on_holder(meshes["steering_rim"])
		visual.steering_wheel.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # turned every frame
	for n: String in ["wiper_l", "wiper_r"]:
		if meshes.has(n):
			visual.wipers.append(_on_holder(meshes[n]))
			visual.wipers[-1].physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # so are these
	visual.cluster = meshes.get("cluster")


static func _seat_driver(visual: VehicleVisual, meshes: Dictionary) -> void:
	var root := visual.body
	if root == null:
		return
	if meshes.has("driver"):
		(meshes["driver"] as MeshInstance3D).queue_free() # the stiff figure in older model files
	for n: String in ["driver_legs", "driver_torso", "driver_head"]:
		if meshes.has(n):
			(meshes[n] as MeshInstance3D).visibility_range_end = 90.0
	visual.driver = DriverArms.seat(visual, root, meshes, visual.own) if visual.is_player or visual.driven else null
	if visual.driver == null:
		for n: String in ["driver_legs", "driver_torso", "driver_head"]:
			if meshes.has(n):
				(meshes[n] as MeshInstance3D).visible = false # nobody in it


static func _finish(visual: VehicleVisual, meshes: Dictionary) -> void:
	var root := visual.body
	if root == null:
		return
	var spec := visual.spec
	var look: Dictionary = spec.get("look", {})
	visual.screen = meshes.get("screen")
	visual.plate_text = String(_option(visual, "drive/plate"))
	# Rear wing: factory, none, lip, wing.
	var wing := int(_option(visual, "drive/spoiler"))
	if wing == 0 or String(spec["category"]) in ["van", "truck", "bus"]:
		wing = int(look.get("spoiler", 1))
	for n: String in ["spoiler_lip", "spoiler_wing"]:
		if meshes.has(n):
			(meshes[n] as Node3D).visible = (n == "spoiler_lip" and wing == 2) or (n == "spoiler_wing" and wing == 3)
	# Lower or higher on its springs, within what the arches allow.
	visual.ride = float(_option(visual, "drive/ride_height")) * 0.022
	root.position.y = visual.ride
	_wheels(visual, meshes, visual.own, look, int(_option(visual, "drive/rim_style")))


static func _accent(kind: String) -> Material:
	match kind:
		"carbon": return VehicleMaterials.carbon()
		"wood": return VehicleMaterials.make("wood")
		"black": return VehicleMaterials.make("gloss_black")
		"rubber": return VehicleMaterials.make("trim")
	return VehicleMaterials.make("accent")


static func _dress(mi: MeshInstance3D, own: Dictionary) -> void:
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s)
		var n: String = src.resource_name if src != null else ""
		mi.set_surface_override_material(s, own[n] if own.has(n) else VehicleMaterials.get_shared(n))


static func _wheels(visual: VehicleVisual, meshes: Dictionary, own: Dictionary, look: Dictionary, style: int) -> void:
	var spec := visual.spec
	var radius: float = spec["wheel_radius"]
	var width: float = spec["wheel_width"]
	var axles := VehicleSpecs.axles(spec)
	var front_rim := rim_mesh(RIMS[style] if style > 0 and style < RIMS.size() else String(look.get("rim", "rim_split")))
	var rear_rim := rim_mesh(String(look["rim_rear"])) if look.has("rim_rear") else front_rim
	var rim_r := radius - float(look.get("sidewall", 0.095))
	var rim_scale := Vector3(width * 0.5 / RIM_SIZE.y * 0.97, rim_r / RIM_SIZE.x, rim_r / RIM_SIZE.x)
	for i in axles.size() * 2:
		var left := i % 2 == 0
		var axle: Dictionary = axles[i / 2]
		var rim: Mesh = rear_rim if axle["dual"] else front_rim
		var pivot := Node3D.new()
		pivot.position = Vector3(float(axle["track"]) * (-0.5 if left else 0.5), radius, axle["z"])
		visual.add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		var offsets := [0.0]
		if axle["dual"]: # the pair stands either side of the middle; an old single spec keeps its outer wheel in place
			offsets = [width * 0.56, -width * 0.56] if spec.has("axles") else [0.0, -width * 1.12]
		for off: float in offsets:
			var set_node := Node3D.new()
			set_node.position.x = off * (-1.0 if left else 1.0)
			if left:
				set_node.rotation.y = PI
			spin.add_child(set_node)
			for part: String in ["tyre", "disc"]:
				if meshes.has(part):
					var w := (meshes[part] as MeshInstance3D).duplicate() as MeshInstance3D
					w.transform = Transform3D.IDENTITY
					set_node.add_child(w)
			if rim != null:
				var r := MeshInstance3D.new()
				r.mesh = rim
				r.scale = rim_scale
				_dress(r, own)
				set_node.add_child(r)
		if meshes.has("caliper"):
			var f := (meshes["caliper"] as MeshInstance3D).duplicate() as MeshInstance3D
			f.transform = Transform3D.IDENTITY
			if left:
				f.rotation.y = PI
			pivot.add_child(f)
		visual.wheel_nodes.append(pivot)
		visual.spin_nodes.append(spin)
	for part: String in ["tyre", "disc", "caliper"]:
		if meshes.has(part):
			(meshes[part] as Node3D).queue_free()


## Puts a part on a holder that keeps its place and tilt, so the part itself can simply be turned
## about its own axis.
static func _on_holder(mi: MeshInstance3D) -> Node3D:
	var holder := Node3D.new()
	holder.transform = mi.transform
	mi.get_parent().add_child(holder)
	mi.get_parent().remove_child(mi)
	holder.add_child(mi)
	mi.transform = Transform3D.IDENTITY
	return mi


# --- Light copies for traffic and parked cars ---

static var _light := {}
static var _light_meshes := {}
static var _shades := {} # body -> all of it in one piece
static var _glows := {} # body mesh -> the glow of its lamps


static func light_material(mat_name: String, colour: Color = Color.WHITE, id: String = "") -> Material:
	var key := mat_name if not mat_name.begins_with("paint") else "%s_%s_%s" % [mat_name, colour.to_html(false) if mat_name == "paint" else "", id]
	if _light.has(key):
		return _light[key]
	var m: Material
	match mat_name:
		"paint": m = _with_slope(VehicleMaterials.paint(colour, 0), id)
		"glass_dark": m = VehicleMaterials.plain(Color(0.012, 0.016, 0.018), 0.03, 0.0, 1.0)
		"headlight", "taillight", "brake", "ind_l", "ind_r", "blink":
			m = VehicleMaterials.lamp(mat_name if mat_name != "blink" else "ind_l")
			if mat_name == "brake":
				m.emission_energy_multiplier = 5.0
		"paint_stripe": m = _with_slope(VehicleMaterials.paint(Color(0.02, 0.02, 0.022), 0), id)
		"taxi_sign": m = VehicleMaterials.make("taxi_sign")
		"brake_off": m = VehicleMaterials.lamp("brake")
		"headlight_off", "taillight_off": m = VehicleMaterials.lamp(mat_name.trim_suffix("_off"))
		"lens_dark": m = VehicleMaterials.plain(Color(0.075, 0.004, 0.005), 0.12, 0.0, 1.0)
		"rim": m = VehicleMaterials.plain(Color(0.4, 0.41, 0.42), 0.3, 1.0)
		"tyre": m = VehicleMaterials.plain(Color(0.045, 0.0445, 0.045), 0.85)
		"line":
			m = ShaderMaterial.new()
			(m as ShaderMaterial).shader = load("res://game/shaders/gap_line.gdshader")
		_: m = VehicleMaterials.get_shared(mat_name)
	_light[key] = m
	return m


## Lays the picture of the true slope of its sides on the paint of a light copy, see car_paint.gdshader.
static func _with_slope(m: ShaderMaterial, id: String) -> ShaderMaterial:
	if id == "":
		return m
	var path := folder.path_join(id + "_slope.png")
	var pic: Texture2D
	if path.begins_with("res://"):
		pic = load(path) if ResourceLoader.exists(path) else null
	elif FileAccess.file_exists(path):
		var im := Image.load_from_file(path)
		im.generate_mipmaps()
		pic = ImageTexture.create_from_image(im)
	if pic != null:
		var spec: Dictionary = VehicleSpecs.SPECS[id]
		m.set_shader_parameter("slope", pic)
		m.set_shader_parameter("slope_box", Vector4(-float(spec["wheelbase"]) * 0.5 - float(spec["overhang"]) - 0.05, float(spec["height"]) + 0.05, 1.0 / (float(spec["length"]) + 0.10), 1.0 / (float(spec["height"]) + 0.05)))
	return m


## Where buses in traffic say they are going.
const LINES := [["12", "Town Hall"], ["4", "Station"], ["27", "Riverside"], ["8", "Market Square"], ["31", "Hospital"], ["15", "North Park"], ["2", "Old Quarter"], ["X9", "Airfield"]]


static func _stripe(id: String, look: Dictionary) -> Material:
	var key := "stripe_" + id
	if not _light.has(key):
		_light[key] = _with_slope(VehicleMaterials.paint(look["stripe"], int(look.get("stripe_finish", 1))), id)
	return _light[key]


static func _light_entry(id: String) -> Dictionary:
	if _light_meshes.has(id):
		return _light_meshes[id]
	var entry := {}
	var src := open(id + "_lod")
	if src != null:
		for node: Node in src.find_children("*", "MeshInstance3D", true, false):
			entry[String(node.name)] = (node as MeshInstance3D).mesh
		src.free()
	_light_meshes[id] = entry
	return entry


## One body for traffic: its materials, and which of its surfaces are lamps that change.
static func _light_body(mesh: Mesh, id: String, colour: Color, line: Array) -> Dictionary:
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(_shade(mesh))
	var out := {"body": body, "head": -1, "tail": -1, "brake": -1, "indicators": {}}
	for s in mesh.get_surface_count():
		var src := mesh.surface_get_material(s)
		var n: String = src.resource_name if src != null else ""
		if n == "display": # a bus going somewhere
			body.set_surface_override_material(s, LedBoard.route(Vector2i(128, 16), line[0], line[1]))
		elif n == "paint_stripe" and (VehicleSpecs.SPECS[id]["look"] as Dictionary).has("stripe"):
			body.set_surface_override_material(s, _stripe(id, VehicleSpecs.SPECS[id]["look"]))
		else:
			body.set_surface_override_material(s, light_material("brake_off" if n == "brake" else n, colour, id))
		match n:
			"headlight": out["head"] = s
			"taillight": out["tail"] = s
			"brake": out["brake"] = s
			"ind_l": out["indicators"][-1] = s
			"ind_r": out["indicators"][1] = s
	return out


const SHADE_FAR := 90.0 # metres; farther off the soft dark under a car has to do


## What throws the shadow of a body in traffic: all of it but the glass in a single piece, so that a street full of
## cars is drawn into the shadows with one call for each and not with one for every paint and lamp.
static func _shade(mesh: Mesh) -> MeshInstance3D:
	if not _shades.has(mesh):
		var points := PackedVector3Array()
		var corners := PackedInt32Array()
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			if src != null and src.resource_name.contains("glass"):
				continue
			var a := mesh.surface_get_arrays(s)
			var first := points.size()
			points.append_array(a[Mesh.ARRAY_VERTEX])
			for i: int in a[Mesh.ARRAY_INDEX]:
				corners.append(first + i)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_INDEX] = corners
		var made := ArrayMesh.new()
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_shades[mesh] = made
	var mi := MeshInstance3D.new()
	mi.name = "Shade"
	mi.mesh = _shades[mesh]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mi.visibility_range_end = SHADE_FAR
	return mi


## Lights the brake lamps of a light copy, or puts them out.
static func show_brake(copy: Dictionary, on: bool) -> void:
	for part: Dictionary in copy["parts"]:
		var body: MeshInstance3D = part["body"]
		if int(part["brake"]) >= 0:
			body.set_surface_override_material(int(part["brake"]), light_material("brake" if on else "brake_off"))
		elif int(part["tail"]) >= 0:
			body.set_surface_override_material(int(part["tail"]), light_material("brake" if on else "taillight"))


## A light copy that nobody sits in shows dark lamps, whatever the time of day.
static func lamps_out(copy: Dictionary) -> void:
	for part: Dictionary in copy["parts"]:
		for lamp: String in ["head", "tail"]:
			if int(part[lamp]) >= 0:
				(part["body"] as MeshInstance3D).set_surface_override_material(int(part[lamp]), light_material(lamp + "light_off"))


## The glow of a light copy's lamps, which makes them seen from afar at night. Hidden until the lamps are on.
static func glow(copy: Dictionary) -> MeshInstance3D:
	var body: Mesh = (copy["parts"][0]["body"] as MeshInstance3D).mesh
	if not _glows.has(body):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for lamp: String in ["head", "tail"]:
			var s := int(copy["parts"][0][lamp])
			if s < 0:
				continue
			var points: PackedVector3Array = body.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			var way := -1.0 if lamp == "head" else 1.0
			var wide := 0.0
			for p in points:
				wide = maxf(wide, p.x)
			var sum := Vector3.ZERO
			var n := 0
			var out := -INF
			for p in points:
				if p.x > wide * 0.6:
					sum += p
					n += 1
					out = maxf(out, p.z * way)
			if n == 0:
				continue
			var tint := Color(1.0, 0.95, 0.86, 1.0) if lamp == "head" else Color(1.0, 0.05, 0.03, 0.3)
			for side: float in [-1.0, 1.0]:
				for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
					st.set_color(tint)
					st.set_uv(corner)
					st.set_normal(Vector3(0.0, 0.0, way))
					st.add_vertex(Vector3(sum.x / n * side, sum.y / n, out * way))
		_glows[body] = st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = _glows[body]
	mi.material_override = glow_material()
	mi.extra_cull_margin = 4.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visible = false
	return mi


static func glow_material() -> ShaderMaterial:
	if not _light.has("glow"):
		var m := ShaderMaterial.new()
		m.shader = preload("res://game/shaders/lamp_glow.gdshader")
		_light["glow"] = m
	return _light["glow"]


## Which indicators of a light copy blink: -1 left, 1 right, 2 both, 0 none.
static func show_signal(copy: Dictionary, way: int) -> void:
	for part: Dictionary in copy["parts"]:
		for side: int in part["indicators"]:
			(part["body"] as MeshInstance3D).set_surface_override_material(int(part["indicators"][side]), light_material("blink" if way == side or way == 2 else ("ind_l" if side < 0 else "ind_r")))


static func _light_wheel(mesh: Mesh, id: String) -> MeshInstance3D:
	var w := MeshInstance3D.new()
	w.mesh = mesh
	for s in mesh.get_surface_count():
		var src := mesh.surface_get_material(s)
		var n: String = src.resource_name if src != null else ""
		if n == "rim":
			var key := "rim_" + id
			if not _light.has(key):
				# Dark rims would read as black discs in the shade of the arches, so traffic wears brighter ones.
				var c: Color = VehicleSpecs.SPECS[id]["look"].get("rim_colour", Color(0.4, 0.41, 0.42))
				if c.v < 0.45:
					c = c.lerp(Color(0.62, 0.63, 0.65), 0.75)
				_light[key] = VehicleMaterials.shiny(c, 0.3, 0.6)
			w.set_surface_override_material(s, _light[key])
		else:
			w.set_surface_override_material(s, light_material(n))
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return w


## Builds the light copy of a vehicle: {"root", "wheels", "parts"}, where parts are its bodies (one, but a trailer may have
## more; "sprung" is what leans over the wheels), each {"body", "head", "tail", "brake", "indicators"}, the latter
## the numbers of its surfaces or -1. See show_brake(), show_signal(), lamps_out() and glow().
static func light(id: String, colour: Color) -> Dictionary:
	var meshes := _light_entry(id)
	var spec: Dictionary = VehicleSpecs.SPECS[id]
	var root := Node3D.new()
	var line: Array = LINES[randi() % LINES.size()]
	var parts: Array[Dictionary] = [_light_body(meshes["lod_body"], id, colour, line)]
	var body: MeshInstance3D = parts[0]["body"]
	Fades.far(body, 900.0, 120.0)
	var sprung := Node3D.new() # all that rides on the springs
	root.add_child(sprung)
	sprung.add_child(body)
	if meshes.has("lod_lines"):
		var lines := MeshInstance3D.new()
		lines.mesh = meshes["lod_lines"]
		lines.material_override = light_material("line")
		lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lines.visibility_range_end = 45.0
		sprung.add_child(lines)
	root.add_child(ContactShadow.make(spec))
	var wheels: Array[Node3D] = []
	var axles := VehicleSpecs.axles(spec)
	for i in axles.size() * 2:
		var left := i % 2 == 0
		var axle: Dictionary = axles[i / 2]
		var kind := "tyre_dual" if axle["dual"] and meshes.has("lod_tyre_dual") else "tyre"
		var pivot := Node3D.new()
		pivot.position = Vector3(float(axle["track"]) * (-0.5 if left else 0.5), float(spec["wheel_radius"]) * (1.0 - WheeledBody.TYRE_SITS), axle["z"])
		root.add_child(pivot)
		var w := _light_wheel(meshes["lod_" + kind], id)
		Fades.far(w, 260.0, 50.0)
		pivot.add_child(w)
		if left:
			w.rotation.y = PI
		wheels.append(pivot)
	return {"root": root, "sprung": sprung, "wheels": wheels, "parts": parts}
