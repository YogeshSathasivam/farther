class_name Towns
extends Node3D
## Villages, towns, cities and farms: puts up the buildings, streets' furniture, trees and parked cars a
## square of the map at a time near the player, plainer with distance, and takes them away again behind.
##
## Squares of 128 metres hold everything close by (level 0) and plainer fronts further off (level 1).
## Beyond that, groups of four by four squares are drawn as one mesh of plain blocks with their windows lit
## at night (level 2). What comes and what goes fades across, so that nothing pops.

const GROUP := 4 # squares along the side of a group
const SPILL := 120.0 # metres that what belongs to a plot may stand beyond the square it is listed under
const SIGNS := 260.0 # how far off signs are put up, metres
const KEEP := 1.14 # how much further something must be to go than it was when it came
const FADE_TIME := 0.45
const PARK_NEAR := 380.0
const PARK_FAR := 470.0
const MAX_PARKED := [18, 30, 40, 40, 40] # by quality level, like those below
## By quality level: metres to the edge of a square or a group for each level of detail.
const NEAR := [60.0, 85.0, 115.0, 150.0, 220.0]
const MIDDLE := [330.0, 450.0, 600.0, 760.0, 1000.0]
const FAR := [2000.0, 2800.0, 3800.0, 4600.0, 6000.0]
const LAMPS := [4, 6, 8, 10, 14]
const LAMP_ENERGY := 13.0
## Loose things by number (Prop in kit_parts.h): how wide and tall they are and what they weigh.
const PROPS := [[0.3, 1.0, 14.0], [0.3, 0.9, 5.0], [0.4, 0.8, 14.0], [0.35, 1.0, 9.0], [0.35, 1.1, 18.0], [0.5, 1.1, 14.0], [0.3, 0.9, 16.0], [0.35, 0.4, 9.0], [0.3, 2.5, 20.0], [0.2, 0.5, 2.5], [0.25, 0.8, 6.0], [0.3, 1.1, 20.0]]

var world: World
var player: Vehicle
var groups := {} # Vector4i(cell, group) -> {box, squares, merged, near}
var cells := {} # cell -> [ids of its groups]
var roof_material: ShaderMaterial # of the hangars
var sign_meshes := {}
var parked_count := 0
var free_route := {} # squares of Navigator.FREE metres where nobody parks: the way of something long
var free_line := {} # the same for the whole line of a bus
var _streets_full := false # whether the parked cars of the start are all there
var night := 0.0
var _props: Array[ArrayMesh] = []
var _timer := 0.0
var _clock := -100.0
var _level := 2
var _reach := 1.0
var _lights: Array[SpotLight3D] = []
var _lamps := PackedVector4Array() # where those shine now and how strongly, for the glass shader
var _fades: Array = [] # {node, from, to, t}: what is coming and what is going
var _closing := false


func _ready() -> void:
	KitLook.ready_up()
	var shader: Shader = load("res://game/shaders/building.gdshader")
	roof_material = _material(shader, "roofs", 0.0)
	var kit := BuildingKit.new()
	for i in PROPS.size():
		var mesh: ArrayMesh = kit.prop_mesh(i)
		if mesh != null:
			mesh.surface_set_material(0, KitLook.solid)
			if mesh.get_surface_count() > 1:
				mesh.surface_set_material(1, KitLook.cut)
		_props.append(mesh)
	_apply_quality()
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("graphics/"):
			_apply_quality())
	world.roads.cell_added = _on_cell_added
	world.roads.cell_removed = _on_cell_removed
	for cell: Vector2i in world.roads.owned:
		_on_cell_added(cell, world.roads.owned[cell])
	world.shifted.append(_on_shift)


func _exit_tree() -> void:
	_closing = true


## The old sheets of walls and roofs: landmarks still use them.
func _material(shader: Shader, sheet: String, shops: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("albedo_tex", load("res://assets/buildings/%s_albedo.jpg" % sheet))
	m.set_shader_parameter("normal_tex", load("res://assets/buildings/%s_normal.jpg" % sheet))
	m.set_shader_parameter("arm_tex", load("res://assets/buildings/%s_arm.jpg" % sheet))
	m.set_shader_parameter("shop_fronts", shops)
	m.set_shader_parameter("tex_size", 2.6 if sheet == "walls" else 2.2)
	return m


func set_player(v: Vehicle, _d: PlayerDriver) -> void:
	player = v


func _apply_quality() -> void:
	_level = maxi(["low", "medium", "high", "ultra", "cinematic"].find(String(Settings.v("graphics/preset"))), 0)
	TownPieces.shadow_lod = 2 if _level < 2 else 0 # the plainest walls throw the shadows on Low and Medium
	_reach = clampf(float(Settings.v("graphics/draw_distance")), 0.5, 1.6)
	var count: int = LAMPS[_level]
	_lamps.resize(LAMPS[-1])
	_lamps.fill(Vector4.ZERO)
	while _lights.size() > count:
		(_lights.pop_back() as Node).queue_free()
	while _lights.size() < count:
		var l := SpotLight3D.new()
		l.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		l.spot_angle = 76.0
		l.spot_angle_attenuation = 1.5 # soft at its edge, where it falls on walls
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.light_volumetric_fog_energy = 0.15 # at full strength the lamps turn rainy air into brown soup
		l.visible = false
		l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		l.set_meta("at", Vector3.INF)
		add_child(l)
		_lights.append(l)


# --- What there is ------------------------------------------------------------

func _on_cell_added(cell: Vector2i, d: Dictionary) -> void:
	cells[cell] = []
	var records := {}
	for key: Vector3i in d["keys"]:
		records[key] = world.roads.get_data(key)
	var mid := Vector2((cell.x + 0.5) * 3000.0 - world.focus_x, (cell.y + 0.5) * 3000.0 - world.focus_z)
	world.jobs.add(mid.length() * 0.4, _sort.bind(d, records, RoadCursor.side), _sorted.bind(cell))


func _sort(d: Dictionary, records: Dictionary, side: float) -> Dictionary:
	return TownPlan.sort_cell(world.gen, d, records, side)


func _sorted(result: Dictionary, cell: Vector2i) -> void:
	if not cells.has(cell) or not (cells[cell] as Array).is_empty():
		return
	for at: Vector2i in result:
		var id := Vector4i(cell.x, cell.y, floori(float(at.x) / GROUP), floori(float(at.y) / GROUP))
		if not groups.has(id):
			var corner := Vector2(id.z, id.w) * TownPlan.TILE * GROUP
			groups[id] = {"x": corner.x, "z": corner.y, "squares": {}, "node": null, "asked": false, "near": false}
			cells[cell].append(id)
		groups[id]["squares"][at] = {"what": result[at], "lod": -1, "asked": -1, "node": null, "signs": null, "lights": PackedFloat32Array(), "cars": {}, "x": (at.x + 0.5) * TownPlan.TILE, "z": (at.y + 0.5) * TownPlan.TILE}
	_timer = 0.0


func _on_cell_removed(cell: Vector2i) -> void:
	if not cells.has(cell):
		return
	for id: Vector4i in cells[cell]:
		var group: Dictionary = groups[id]
		_drop(group["node"], false)
		group["node"] = null
		for at: Vector2i in group["squares"]:
			var square: Dictionary = group["squares"][at]
			_drop(square["node"], false)
			if square["signs"] != null:
				(square["signs"] as Node3D).queue_free()
			_empty_cars(square)
		groups.erase(id)
	cells.erase(cell)


func _on_shift(delta: Vector3) -> void:
	for id: Vector4i in groups:
		var group: Dictionary = groups[id]
		_replace(group["node"])
		for at: Vector2i in group["squares"]:
			_replace(group["squares"][at]["node"])
			_replace(group["squares"][at]["signs"])
	for f: Dictionary in _fades:
		if is_instance_valid(f["node"]):
			_replace(f["node"])
	for l in _lights:
		l.position += delta


func _replace(node: Variant) -> void:
	if node != null and is_instance_valid(node):
		var at: Vector2 = (node as Node3D).get_meta("at")
		(node as Node3D).position = Vector3(at.x - world.origin_x, 0.0, at.y - world.origin_z)


# --- What to draw -------------------------------------------------------------

func _process(dt: float) -> void:
	if not _fades.is_empty():
		_fade(dt)
	_dim_lamps(dt)
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 0.25
	# Whole trees stand only in the nearest squares, so those must reach past where trees turn into pictures.
	var near := maxf(NEAR[_level], (world.scatter.near_range if world.scatter != null else 0.0) + 40.0)
	var middle: float = MIDDLE[_level] * _reach
	var far: float = FAR[_level] * _reach
	for id: Vector4i in groups:
		var group: Dictionary = groups[id]
		var dist := _distance(float(group["x"]), float(group["z"]), TownPlan.TILE * GROUP)
		if dist > far * (KEEP if group["node"] != null or group["near"] else 1.0):
			if group["node"] != null:
				_drop(group["node"], true)
				group["node"] = null
			group["asked"] = false
			if group["near"]:
				_leave(group)
			continue
		if dist < middle * (KEEP if group["near"] else 1.0):
			group["near"] = true
			_choose(id, group, near, middle)
		elif group["node"] != null:
			if group["near"]:
				_leave(group)
		elif not group["asked"]:
			# Its squares, if there are any, stay until the group is there to take their place.
			group["asked"] = true
			world.jobs.add(dist + 300.0, TownPieces.build.bind((group["squares"] as Dictionary).values().map(_what), float(group["x"]) + TownPlan.TILE * GROUP * 0.5, float(group["z"]) + TownPlan.TILE * GROUP * 0.5, 2), _deliver_group.bind(id))
	_update_night()
	if player != null and is_instance_valid(player):
		_update_parked()


static func _what(square: Dictionary) -> Dictionary:
	return square["what"]


## Metres from the player to the nearest edge of a square of the map.
func _distance(x: float, z: float, size: float) -> float:
	return _away(x, z, size, world.focus_x, world.focus_z)


static func _away(x: float, z: float, size: float, from_x: float, from_z: float) -> float:
	var dx := maxf(maxf(x - from_x, from_x - x - size), 0.0)
	var dz := maxf(maxf(z - from_z, from_z - z - size), 0.0)
	return sqrt(dx * dx + dz * dz)


## Picks how each square of a group nearby is drawn.
func _choose(id: Vector4i, group: Dictionary, near: float, middle: float) -> void:
	var complete := true
	for at: Vector2i in group["squares"]:
		var square: Dictionary = group["squares"][at]
		var dist := _distance(at.x * TownPlan.TILE, at.y * TownPlan.TILE, TownPlan.TILE)
		var now: int = square["lod"]
		var want := 2
		if dist < near * (KEEP if now == 0 else 1.0):
			want = 0
		elif dist < middle * (KEEP if now == 1 else 1.0):
			want = 1
		if now < 0:
			complete = false
		if square["signs"] == null and dist < SIGNS:
			square["signs"] = _put_up_signs(square)
		elif square["signs"] != null and dist > SIGNS * KEEP:
			(square["signs"] as Node3D).queue_free()
			square["signs"] = null
		if want != now and square["asked"] != want:
			square["asked"] = want
			world.jobs.add(dist + (0.0 if want == 0 else 150.0), TownPieces.build.bind([square["what"]], float(square["x"]), float(square["z"]), want, world.gen), _deliver.bind(id, at, want))
	if complete and group["node"] != null:
		# Everything has arrived: the plain blocks make way.
		_drop(group["node"], true)
		group["node"] = null
		group["asked"] = false
		for at: Vector2i in group["squares"]:
			var node: Node3D = group["squares"][at]["node"]
			if not node.visible:
				_show(node)


## Takes away the squares of a group that is far enough off to be drawn as one.
func _leave(group: Dictionary) -> void:
	group["near"] = false
	for at: Vector2i in group["squares"]:
		var square: Dictionary = group["squares"][at]
		_drop(square["node"], true)
		square["node"] = null
		square["lod"] = -1
		square["asked"] = -1
		square["lights"] = PackedFloat32Array()
		if square["signs"] != null:
			(square["signs"] as Node3D).queue_free()
			square["signs"] = null


## Speed limits and street names of a square. They stay as they are when the square is drawn finer or plainer,
## so that one that was run down stays down.
func _put_up_signs(square: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.set_meta("at", Vector2(float(square["x"]), float(square["z"])))
	_replace(node)
	add_child(node)
	for s: Array in TownPieces.signs([square["what"]], float(square["x"]), float(square["z"])):
		var limit := (s[2] as String).is_valid_int()
		var sign_node := _make_sign(s[0], s[1], s[2]) if limit else _make_name(s[0], s[1], s[2])
		node.add_child(sign_node)
		if world.knock != null:
			world.knock.add_node(sign_node, 0.1, 2.8 if limit else 1.1, 16.0)
	return node


func _deliver_group(result: Dictionary, id: Vector4i) -> void:
	if _closing or not groups.has(id) or not groups[id]["asked"] or groups[id]["node"] != null:
		return
	var group: Dictionary = groups[id]
	group["asked"] = false
	if group["near"]:
		if _distance(float(group["x"]), float(group["z"]), TownPlan.TILE * GROUP) < float(MIDDLE[_level]) * _reach:
			return # the player has turned back: its squares are still there
		_leave(group)
	var node := _pieces(result, 2)
	add_child(node)
	group["node"] = node
	_show(node)


func _deliver(result: Dictionary, id: Vector4i, at: Vector2i, lod: int) -> void:
	if _closing or not groups.has(id):
		return
	var group: Dictionary = groups[id]
	var square: Dictionary = group["squares"][at]
	if square["asked"] != lod or not group["near"]:
		return
	var node := _pieces(result, lod)
	var old: Variant = square["node"]
	if old != null:
		_drop(old, true)
	add_child(node)
	square["node"] = node
	square["lod"] = lod
	square["asked"] = -1
	square["lights"] = result["lights"] if lod == 0 else PackedFloat32Array()
	if lod < 2:
		square["doors"] = result["doors"]
		square["benches"] = result["benches"]
		if not square.has("stands"):
			square["stands"] = result["stands"]
	if group["node"] != null:
		node.visible = false # until the rest of its group has come
	else:
		_show(node)
	if lod == 0:
		_loose(node, result)


## The nodes for one square or group.
func _pieces(result: Dictionary, lod: int) -> Node3D:
	var node := Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.set_meta("at", Vector2(float(result["ox"]), float(result["oz"])))
	_replace(node)
	for part: Array in [["solid", KitLook.solid], ["loose", KitLook.solid], ["cut", KitLook.cut], ["glass", KitLook.glass]]:
		if result[part[0]] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = result[part[0]]
		mi.material_override = part[1]
		mi.set_meta("part", part[0])
		if lod == 2 or part[0] == "glass" or part[0] == "solid" or (part[0] == "cut" and (_level < 2 or lod > 0)):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	if result.get("shadow") != null:
		var mi := MeshInstance3D.new()
		mi.mesh = result["shadow"]
		mi.material_override = KitLook.shadow
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		node.add_child(mi)
	_plant_trees(node, result["rows"], lod)
	if lod == 2:
		return node
	var body := StaticBody3D.new()
	body.collision_layer = TownPieces.SOLID_LAYER
	body.collision_mask = 0
	var shapes: Array[Shape3D] = result["shapes"]
	var places: Array[Transform3D] = result["places"]
	for i in shapes.size():
		var owner_id := body.create_shape_owner(body)
		body.shape_owner_add_shape(owner_id, shapes[i])
		body.shape_owner_set_transform(owner_id, places[i])
	node.add_child(body)
	if result.has("ground"):
		var paving := StaticBody3D.new()
		paving.collision_layer = 1
		paving.collision_mask = 0
		paving.set_meta("surface", 0)
		var owner_id := paving.create_shape_owner(paving)
		paving.shape_owner_add_shape(owner_id, result["ground"])
		node.add_child(paving)
	return node


## The same trees as in the woods, cut smaller.
func _plant_trees(node: Node3D, rows: Dictionary, lod: int) -> void:
	var near_range: float = world.scatter.near_range if world.scatter != null else 70.0
	for kind: int in rows:
		var tree: Array = TownPieces.TREES[kind]
		if lod == 0 or (lod == 1 and not Flora.has_impostor(tree[0])):
			var close := Scatter._multimesh(rows[kind], Flora.near_mesh(tree[0], tree[1]), true)
			if Flora.has_impostor(tree[0]):
				close.visibility_range_end = near_range + Scatter.SWAP_ROOM + TownPlan.TILE
				# As in the woods: plainer trees throw the shadows, and only of those close by.
				close.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var shade := Scatter._multimesh(rows[kind], Flora.shade_mesh(tree[0], tree[1]), true)
				shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				shade.visibility_range_end = minf(near_range, Scatter.SHADOW_SWAP) + Scatter.SWAP_ROOM + TownPlan.TILE * 0.7
				node.add_child(shade)
			node.add_child(close)
		var picture := Flora.impostor(tree[0])
		if picture != null:
			var row := Scatter._multimesh(rows[kind], picture, true)
			if lod == 2:
				row.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(row)


## Bins, chairs, bicycles and signs, which give way when a car runs into them.
func _loose(node: Node3D, result: Dictionary) -> void:
	var rows: Dictionary = result["prop_rows"]
	for kind: int in rows:
		if _props[kind] == null:
			continue
		var mmi := Scatter._multimesh(rows[kind], _props[kind], false)
		mmi.visibility_range_end = 150.0
		mmi.visibility_range_end_margin = 15.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _level >= 2 and float(PROPS[kind][1]) > 0.6: # nobody sees the shadow of a chair two streets away
			var shade := MultiMeshInstance3D.new()
			shade.multimesh = mmi.multimesh
			shade.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shade.visibility_range_end = 25.0 + TownPlan.TILE * 0.7 # from the middle of the square
			node.add_child(shade)
		node.add_child(mmi)
		if world.knock != null:
			world.knock.add_multimesh(mmi, PROPS[kind][0], PROPS[kind][1], PROPS[kind][2], rows[kind])


# --- Coming and going ---------------------------------------------------------

func _looks(node: Node3D, fades: bool) -> void:
	for c in node.get_children():
		if c.has_meta("part"):
			var part: String = c.get_meta("part")
			(c as MeshInstance3D).material_override = KitLook.of(part, fades)


## Fades a piece in.
func _show(node: Node3D) -> void:
	node.visible = true
	_looks(node, true)
	_set_fade(node, 0.001)
	_fades.append({"node": node, "in": true, "t": 0.0})


## Takes a piece away; what it stopped a car with goes at once, what is seen of it fades.
func _drop(node: Variant, slowly: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	var n: Node3D = node
	for i in range(_fades.size() - 1, -1, -1):
		if _fades[i]["node"] == n:
			_fades.remove_at(i)
	if not slowly or not n.visible:
		n.queue_free()
		return
	for c in n.get_children():
		if not c.has_meta("part"):
			c.queue_free()
	_looks(n, true)
	_set_fade(n, -0.001)
	_fades.append({"node": n, "in": false, "t": 0.0})


func _set_fade(node: Node3D, value: float) -> void:
	for c in node.get_children():
		if c.has_meta("part"):
			(c as GeometryInstance3D).set_instance_shader_parameter("fade", value)


func _fade(dt: float) -> void:
	for i in range(_fades.size() - 1, -1, -1):
		var f: Dictionary = _fades[i]
		if not is_instance_valid(f["node"]):
			_fades.remove_at(i)
			continue
		var node: Node3D = f["node"]
		f["t"] = float(f["t"]) + dt / FADE_TIME
		var t := minf(f["t"], 1.0)
		if t < 1.0:
			_set_fade(node, t if f["in"] else -t)
			continue
		_fades.remove_at(i)
		if f["in"]:
			_set_fade(node, 1.0)
			_looks(node, false)
		else:
			node.queue_free()


# --- Signs, lights, cars, doors -----------------------------------------------

## A street's name on a low board with two feet, as it stands at the corner.
func _make_name(pos: Vector3, facing: Vector3, text: String) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.basis = Basis.looking_at(-facing, Vector3.UP)
	if not sign_meshes.has("name"):
		var st := SurfaceTool.new()
		var board := BoxMesh.new()
		board.size = Vector3(1.3, 0.24, 0.03)
		var foot := BoxMesh.new()
		foot.size = Vector3(0.06, 0.95, 0.05)
		st.append_from(board, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.82, 0.0)))
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color(0.86, 0.87, 0.85)
		paint.roughness = 0.5
		var mesh := st.commit()
		mesh.surface_set_material(0, paint)
		var st2 := SurfaceTool.new()
		for x: float in [-0.5, 0.5]:
			st2.append_from(foot, 0, Transform3D(Basis.IDENTITY, Vector3(x, 0.46, -0.04)))
		mesh = st2.commit(mesh)
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.09, 0.1, 0.1)
		dark.roughness = 0.6
		mesh.surface_set_material(1, dark)
		sign_meshes["name"] = mesh
	var mi := MeshInstance3D.new()
	mi.mesh = sign_meshes["name"]
	mi.visibility_range_end = 110.0
	root.add_child(mi)
	var label := Label3D.new()
	label.text = text.to_upper()
	label.font_size = 64
	label.pixel_size = 0.0022
	label.width = 560.0
	label.modulate = Color(0.05, 0.06, 0.07)
	label.outline_size = 0
	label.shaded = true
	label.double_sided = false
	label.position = Vector3(0.0, 0.82, 0.018)
	label.visibility_range_end = 60.0
	root.add_child(label)
	return root


## A round sign with a speed limit on a post.
func _make_sign(pos: Vector3, facing: Vector3, text: String) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.basis = Basis.looking_at(-facing, Vector3.UP) # +Z towards the reader
	if not sign_meshes.has("post"):
		var post := CylinderMesh.new()
		post.top_radius = 0.035
		post.bottom_radius = 0.035
		post.height = 2.6
		post.radial_segments = 8
		var grey := StandardMaterial3D.new()
		grey.albedo_color = Color(0.55, 0.56, 0.57)
		grey.metallic = 0.8
		grey.roughness = 0.4
		post.material = grey
		sign_meshes["post"] = post
		for part: Array in [["rim", 0.36, Color(0.75, 0.04, 0.04)], ["face", 0.285, Color(0.93, 0.93, 0.92)], ["back", 0.365, Color(0.5, 0.51, 0.52)]]:
			var disc := CylinderMesh.new()
			disc.top_radius = part[1]
			disc.bottom_radius = part[1]
			disc.height = 0.02
			disc.radial_segments = 28
			if part[0] == "back":
				var m := StandardMaterial3D.new()
				m.albedo_color = part[2]
				m.roughness = 0.45
				disc.material = m
			else:
				disc.material = Headlamps.sheeting(part[2])
			sign_meshes[part[0]] = disc
	var post_i := MeshInstance3D.new()
	post_i.mesh = sign_meshes["post"]
	post_i.position.y = 1.3
	root.add_child(post_i)
	for part: Array in [["rim", 0.0], ["face", 0.006], ["back", -0.012]]:
		var mi := MeshInstance3D.new()
		mi.mesh = sign_meshes[part[0]]
		mi.rotation_degrees.x = 90.0
		mi.position = Vector3(0.0, 2.45, 0.045 + float(part[1]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = 0.0034 if text.length() <= 2 else 0.0027
	label.modulate = Color(0.04, 0.04, 0.04)
	label.outline_size = 0
	label.shaded = true
	label.double_sided = false
	label.position = Vector3(0.0, 2.45, 0.066)
	root.add_child(label)
	return root


## Windows and street lamps come on as it gets dark; real light comes from the few lamps nearest the car.
func _update_night() -> void:
	var hour := 12.0
	if world.atmosphere != null:
		night = 1.0 - smoothstep(0.18, 0.42, float(world.atmosphere.get("daylight")))
		hour = float(world.atmosphere.get("time_hours"))
	var clock := night * 40.0 + hour
	if absf(clock - _clock) > 0.02:
		_clock = clock
		KitLook.set_time(night, hour)
		roof_material.set_shader_parameter("night", night)
	if night < 0.3 or player == null or not is_instance_valid(player):
		for l in _lights:
			l.set_meta("wanted", false)
		return
	var ahead := player.global_transform.basis.z * -14.0
	var x := player.global_position.x + ahead.x
	var z := player.global_position.z + ahead.z
	var best: Array = []
	for id: Vector4i in groups:
		var group: Dictionary = groups[id]
		if not group["near"]:
			continue
		for at: Vector2i in group["squares"]:
			var square: Dictionary = group["squares"][at]
			var lights: PackedFloat32Array = square["lights"]
			if lights.is_empty():
				continue
			var ox := float(square["x"]) - world.origin_x
			var oz := float(square["z"]) - world.origin_z
			for i in range(0, lights.size(), 7):
				var dx := ox + lights[i] - x
				var dz := oz + lights[i + 2] - z
				var d2 := dx * dx + dz * dz
				if d2 < 10000.0:
					best.append([d2 / (lights[i + 6] * lights[i + 6]), Vector3(ox + lights[i], lights[i + 1], oz + lights[i + 2]), Color(lights[i + 3], lights[i + 4], lights[i + 5]), lights[i + 6]])
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	best.resize(mini(best.size(), _lights.size()))
	# Lights that are still wanted stay where they are, so that none of them jumps.
	var free: Array[SpotLight3D] = []
	for l in _lights:
		var kept := false
		if l.visible:
			for i in best.size():
				if (best[i][1] as Vector3).distance_squared_to(l.position) < 0.04:
					best.remove_at(i)
					kept = true
					break
		l.set_meta("wanted", kept)
		if not kept and not l.visible:
			free.append(l)
	for i in mini(best.size(), free.size()):
		var l := free[i]
		l.position = best[i][1]
		l.light_color = best[i][2]
		l.spot_range = float(best[i][3]) * 1.3
		l.set_meta("wanted", true)
		l.visible = true


## Lamps with a real light come up and go down over a moment, and the painted pool of light under each gives way
## to it by as much, so that every lamp lights its piece of street and none of them blinks.
func _dim_lamps(dt: float) -> void:
	var moved := false
	for i in _lights.size():
		var l := _lights[i]
		var lit := float(l.get_meta("lit", 0.0))
		var want := 1.0 if l.visible and bool(l.get_meta("wanted", false)) else 0.0
		if lit != want:
			lit = move_toward(lit, want, dt * 1.6)
			l.set_meta("lit", lit)
			if lit <= 0.0:
				l.visible = false
		if l.visible:
			l.light_energy = LAMP_ENERGY * lit * night
		var now := Vector4(l.position.x, l.position.y, l.position.z, lit)
		if _lamps[i] != now:
			_lamps[i] = now
			moved = true
	if moved:
		KitLook.set_lamps(_lamps)


func _empty_cars(square: Dictionary) -> void:
	var cars: Dictionary = square["cars"]
	for k: int in cars:
		_remove_parked(cars[k])
	cars.clear()


func _remove_parked(car: Variant) -> void:
	if car != null and is_instance_valid(car) and world.traffic != null:
		world.traffic.remove(car)
		parked_count -= 1


func _kept_free(spot: Array) -> bool:
	if free_route.is_empty() and free_line.is_empty():
		return false
	var at := Vector2i(floori(float(spot[0]) / Navigator.FREE), floori(float(spot[2]) / Navigator.FREE))
	return free_route.has(at) or free_line.has(at)


func _in_sight(car: Variant) -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam != null and is_instance_valid(car) and cam.is_position_in_frustum((car as Node3D).global_position)


## Cars parked along the streets, on car parks and in drives near the player.
func _update_parked() -> void:
	if world.traffic == null:
		return
	var share := float(Settings.v("traffic/parked"))
	var x := player.global_position.x + world.origin_x
	var z := player.global_position.z + world.origin_z
	var least := 30.0 if _streets_full else 9.0 # none turns up beside the player, but for those that are there at the start
	var free: Array = [] # places waiting for a car: how far, which square, which place
	var there: Array = []
	for id: Vector4i in groups:
		var group: Dictionary = groups[id]
		if _distance(float(group["x"]), float(group["z"]), TownPlan.TILE * GROUP) > PARK_FAR + 200.0:
			continue
		for at: Vector2i in group["squares"]:
			var square: Dictionary = group["squares"][at]
			var spots: Array = square.get("stands", [])
			var cars: Dictionary = square["cars"]
			if spots.is_empty() or (cars.is_empty() and _distance(at.x * TownPlan.TILE, at.y * TownPlan.TILE, TownPlan.TILE) > PARK_NEAR + SPILL):
				continue
			for k in spots.size():
				var spot: Array = spots[k]
				var dx := float(spot[0]) - x
				var dz := float(spot[2]) - z
				var dist := sqrt(dx * dx + dz * dz)
				if cars.has(k):
					if dist > PARK_FAR:
						_remove_parked(cars[k])
						cars.erase(k)
					elif _kept_free(spot) and (dist > 130.0 or not _in_sight(cars[k])):
						_remove_parked(cars[k])
						cars.erase(k)
					else:
						there.append([dist, square, k])
				elif dist < PARK_NEAR and not _kept_free(spot) and dist > least and float(spot[4]) < share * 0.62:
					free.append([dist, square, k])
	# The nearest places first, or a car park two streets away would have all the cars and the street here none.
	var by_distance := func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0])
	free.sort_custom(by_distance)
	there.sort_custom(by_distance)
	for i in mini(free.size(), 3): # a car is a lot to put together: a few at a time
		if parked_count >= int(MAX_PARKED[_level]):
			# One far away makes room, if it is out of the way by a good deal.
			if there.is_empty() or float(there[-1][0]) < float(free[i][0]) + 90.0:
				break
			var far: Array = there.pop_back()
			_remove_parked(far[1]["cars"][far[2]])
			(far[1]["cars"] as Dictionary).erase(far[2])
		var spot: Array = free[i][1]["stands"][free[i][2]]
		free[i][1]["cars"][free[i][2]] = world.traffic.add_parked(Vector3(float(spot[0]), float(spot[1]), float(spot[2])), spot[3], float(spot[5]))
		parked_count += 1
	if parked_count > 0 and (free.size() <= 3 or parked_count >= int(MAX_PARKED[_level])):
		_streets_full = true


## Front doors within reach of a place on the map: [x, y, z, which way it faces] each, for people to use.
func doors_near(x: float, z: float, reach: float) -> Array:
	return _spots_near("doors", 1, x, z, reach)


## Benches within reach of a place on the map that somebody can walk to and sit on: [x, y, z, which way a
## sitter faces] each. Only those that are there to be seen now, which are the ones in the nearest squares.
func benches_near(x: float, z: float, reach: float) -> Array:
	return _spots_near("benches", 0, x, z, reach)


## The spots of one sort in squares that are drawn no plainer than `lod`.
func _spots_near(sort: String, lod: int, x: float, z: float, reach: float) -> Array:
	var list: Array = []
	for id: Vector4i in groups:
		var group: Dictionary = groups[id]
		if not group["near"] or _away(group["x"], group["z"], TownPlan.TILE * GROUP, x, z) > reach + SPILL:
			continue
		for at: Vector2i in group["squares"]:
			var square: Dictionary = group["squares"][at]
			if square["lod"] < 0 or square["lod"] > lod:
				continue
			var spots: PackedFloat32Array = square[sort]
			for i in range(0, spots.size(), 4):
				var dx := float(square["x"]) + spots[i]
				var dz := float(square["z"]) + spots[i + 2]
				if (dx - x) * (dx - x) + (dz - z) * (dz - z) < reach * reach:
					list.append([dx, spots[i + 1], dz, spots[i + 3]])
	return list
