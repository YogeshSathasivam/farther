class_name Towns
extends Node3D
## Villages, towns, cities and farms: puts up the buildings, street lamps,
## signs and parked cars a square of the map at a time near the player, plainer
## with distance, and takes them away again behind.

const TILE_DIST := [330.0, 1100.0, 3800.0] # how near a square must be for each level of detail
const PARK_NEAR := 380.0
const PARK_FAR := 470.0
const MAX_PARKED := 40
const LIGHTS := 6

var world: World
var player: Vehicle
var tiles := {} # Vector4i(cell, square) -> what stands there and how it is drawn now
var cells := {} # cell -> [ids of its squares]
var paint_material: ShaderMaterial
var wall_material: ShaderMaterial
var shop_material: ShaderMaterial
var roof_material: ShaderMaterial
var lamp_mesh: ArrayMesh
var lamp_head: StandardMaterial3D
var sign_meshes := {}
var parked_count := 0
var _timer := 0.0
var _night := -1.0
var _lights: Array[SpotLight3D] = []
var _next_id := 1


func _ready() -> void:
	var shader: Shader = load("res://game/shaders/building.gdshader")
	wall_material = _material(shader, "walls", 0.0)
	shop_material = _material(shader, "walls", 1.0)
	roof_material = _material(shader, "roofs", 0.0)
	paint_material = ShaderMaterial.new()
	paint_material.shader = load("res://game/shaders/street_paint.gdshader")
	_build_lamp()
	world.roads.cell_added = _on_cell_added
	world.roads.cell_removed = _on_cell_removed
	for cell: Vector2i in world.roads.owned:
		_on_cell_added(cell, world.roads.owned[cell])
	world.shifted.append(_on_shift)
	for i in LIGHTS:
		var l := SpotLight3D.new()
		l.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		l.spot_range = 17.0
		l.spot_angle = 68.0
		l.spot_angle_attenuation = 0.6
		l.light_energy = 9.0
		l.light_color = Color(1.0, 0.82, 0.58)
		l.shadow_enabled = false
		l.visible = false
		l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(l)
		_lights.append(l)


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


## A street lamp: a tapered post, an arm reaching over the road (towards +Z) and a lit head.
func _build_lamp() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := 8
	var path := [[Vector3(0.0, 0.0, 0.0), 0.085], [Vector3(0.0, 5.6, 0.0), 0.055], [Vector3(0.0, 6.3, 0.25), 0.05], [Vector3(0.0, 6.6, 0.9), 0.045], [Vector3(0.0, 6.62, 1.7), 0.04]]
	for s in path.size() - 1:
		var p0: Vector3 = path[s][0]
		var p1: Vector3 = path[s + 1][0]
		var axis := (p1 - p0).normalized()
		var side := Vector3.RIGHT
		var up := axis.cross(side).normalized()
		for k in ring:
			var a0 := TAU * k / ring
			var a1 := TAU * (k + 1) / ring
			var n0 := side * cos(a0) + up * sin(a0)
			var n1 := side * cos(a1) + up * sin(a1)
			var q := [p0 + n0 * float(path[s][1]), p0 + n1 * float(path[s][1]), p1 + n1 * float(path[s + 1][1]), p1 + n0 * float(path[s + 1][1])]
			var nn := [n0, n1, n1, n0]
			for idx: int in [0, 2, 1, 0, 3, 2]:
				st.set_normal(nn[idx])
				st.add_vertex(q[idx])
	var post := StandardMaterial3D.new()
	post.albedo_color = Color(0.2, 0.22, 0.22)
	post.metallic = 0.7
	post.roughness = 0.45
	lamp_mesh = st.commit()
	lamp_mesh.surface_set_material(0, post)
	var head := BoxMesh.new()
	head.size = Vector3(0.24, 0.09, 0.62)
	var st2 := SurfaceTool.new()
	st2.create_from(head, 0)
	var arr := st2.commit_to_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] += Vector3(0.0, 6.6, 1.95)
	arr[Mesh.ARRAY_VERTEX] = verts
	lamp_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	lamp_head = StandardMaterial3D.new()
	lamp_head.albedo_color = Color(0.75, 0.75, 0.72)
	lamp_head.roughness = 0.4
	lamp_head.emission_enabled = true
	lamp_head.emission = Color(1.0, 0.8, 0.55)
	lamp_head.emission_energy_multiplier = 0.0
	lamp_mesh.surface_set_material(1, lamp_head)


func _on_cell_added(cell: Vector2i, d: Dictionary) -> void:
	cells[cell] = []
	var records: Array = []
	for key: Vector3i in d["keys"]:
		records.append(world.roads.get_data(key))
	var mid := Vector2((cell.x + 0.5) * 3000.0 - world.focus_x, (cell.y + 0.5) * 3000.0 - world.focus_z)
	world.jobs.add(mid.length() * 0.4, _sort.bind(d, records, RoadCursor.side), _sorted.bind(cell))


func _sort(d: Dictionary, records: Array, side: float) -> Dictionary:
	return TownBuilder.sort_cell(world.gen, d, records, side)


func _sorted(result: Dictionary, cell: Vector2i) -> void:
	if not cells.has(cell) or not (cells[cell] as Array).is_empty():
		return
	for square: Vector2i in result:
		var id := Vector4i(cell.x, cell.y, square.x, square.y)
		tiles[id] = {"what": result[square], "lod": -1, "node": null, "spots": [], "cars": {}, "lamps": PackedVector3Array(), "ox": (square.x + 0.5) * TownBuilder.TILE, "oz": (square.y + 0.5) * TownBuilder.TILE}
		cells[cell].append(id)


func _on_cell_removed(cell: Vector2i) -> void:
	if not cells.has(cell):
		return
	for id: Vector4i in cells[cell]:
		_clear(tiles[id])
		tiles.erase(id)
	cells.erase(cell)


func _clear(tile: Dictionary) -> void:
	if tile["node"] != null:
		(tile["node"] as Node3D).queue_free()
		tile["node"] = null
	var cars: Dictionary = tile["cars"]
	for k: int in cars:
		_remove_parked(cars[k])
	cars.clear()
	tile["spots"] = []
	tile["lamps"] = PackedVector3Array()
	tile["lod"] = -1


func _remove_parked(car: Variant) -> void:
	if car != null and is_instance_valid(car) and world.traffic != null:
		world.traffic.remove(car)
		parked_count -= 1


func _on_shift(delta: Vector3) -> void:
	for id: Vector4i in tiles:
		var tile: Dictionary = tiles[id]
		if tile["node"] != null:
			(tile["node"] as Node3D).position = Vector3(float(tile["ox"]) - world.origin_x, 0.0, float(tile["oz"]) - world.origin_z)
	for l in _lights:
		l.position += delta


func _process(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 0.4
	var half := TownBuilder.TILE * 0.5
	for id: Vector4i in tiles:
		var tile: Dictionary = tiles[id]
		var dx := maxf(absf(float(tile["ox"]) - world.focus_x) - half, 0.0)
		var dz := maxf(absf(float(tile["oz"]) - world.focus_z) - half, 0.0)
		var dist := sqrt(dx * dx + dz * dz)
		var current: int = tile["lod"]
		var want := -1
		for l in 3:
			if dist < float(TILE_DIST[l]) * (1.15 if current >= 0 and current <= l else 1.0):
				want = l
				break
		if want == current or tile.get("pending", -2) == want:
			continue
		if want < 0:
			_clear(tile)
			tile.erase("pending")
			continue
		tile["pending"] = want
		world.jobs.add(dist + 200.0, TownBuilder.build.bind(world.gen, Vector2i(id.z, id.w), tile["what"], want), _deliver.bind(id, want))
	_update_night()
	if player != null and is_instance_valid(player):
		_update_parked()


## Trees along the pavement: the same trees as in the woods, cut smaller.
func _plant_trees(trees: PackedFloat32Array, node: Node3D, body: StaticBody3D) -> void:
	var rows: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
	for i in range(0, trees.size(), 4):
		var p := Vector3(trees[i], trees[i + 1] - 0.1, trees[i + 2])
		var s := trees[i + 3]
		var h := absi(hash(Vector2(p.x, p.z)))
		var r1 := float(h % 1000) / 1000.0
		var r2 := float((h >> 10) % 900) / 1000.0
		var c := cos(r1 * TAU) * s * 0.9
		var sn := sin(r1 * TAU) * s * 0.9
		var which := 1 if h % 3 > 0 else 3
		var row := PackedFloat32Array([c, 0.0, sn, p.x, 0.0, s, 0.0, p.y, -sn, 0.0, c, p.z, r1, r2, (which + 0.5) / TreeBuilder.VARIANTS, 0.0])
		rows[0 if which == 1 else 1].append_array(row)
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.22
		shape.height = 4.0
		col.shape = shape
		col.position = p + Vector3(0.0, 2.0, 0.0)
		body.add_child(col)
	for k in 2:
		if rows[k].is_empty():
			continue
		node.add_child(Scatter._multimesh(rows[k], Flora.near_mesh("broadleaf", [1, 3][k]), true))
		node.add_child(Scatter._multimesh(rows[k], Flora.impostor("broadleaf"), true))


func _deliver(result: Dictionary, id: Vector4i, lod: int) -> void:
	if not tiles.has(id) or tiles[id].get("pending", -2) != lod:
		return
	var tile: Dictionary = tiles[id]
	tile.erase("pending")
	_clear(tile) # the parked cars go with the detail
	tile["lod"] = lod
	var node := Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.position = Vector3(float(result["ox"]) - world.origin_x, 0.0, float(result["oz"]) - world.origin_z)
	var meshes: Dictionary = result["meshes"]
	for part: String in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[part]
		mi.material_override = {"walls": wall_material, "shops": shop_material, "roofs": roof_material, "tar": world.roads.junction_material, "paint": paint_material}[part]
		if part in ["tar", "paint"] or lod == 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	tile["node"] = node
	if lod > 0:
		add_child(node)
		return
	# Things to bump into.
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	for b: Array in result["boxes"]:
		var col := CollisionShape3D.new()
		col.shape = b[3]
		col.transform = Transform3D(Basis(b[1], Vector3.UP, b[2]), b[0])
		body.add_child(col)
	var lamps: PackedFloat32Array = result["lamps"]
	var lamp_points := PackedVector3Array()
	if lamps.size() > 0:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = lamp_mesh
		mm.instance_count = lamps.size() / 4
		var post := CylinderShape3D.new()
		post.radius = 0.1
		post.height = 5.0
		for i in mm.instance_count:
			var p := Vector3(lamps[i * 4], lamps[i * 4 + 1], lamps[i * 4 + 2])
			var basis := Basis(Vector3.UP, lamps[i * 4 + 3])
			mm.set_instance_transform(i, Transform3D(basis, p))
			lamp_points.append(Vector3(p.x + float(result["ox"]), p.y, p.z + float(result["oz"])) + basis * Vector3(0.0, 6.5, 1.95))
			var col := CollisionShape3D.new()
			col.shape = post
			col.position = p + Vector3(0.0, 2.5, 0.0)
			body.add_child(col)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mmi)
	tile["lamps"] = lamp_points
	_plant_trees(result["trees"], node, body)
	node.add_child(body)
	if result.has("ground"):
		var paving := StaticBody3D.new()
		paving.collision_layer = 1
		paving.collision_mask = 0
		paving.set_meta("surface", 0)
		var col := CollisionShape3D.new()
		col.shape = result["ground"]
		paving.add_child(col)
		node.add_child(paving)
	var made: Array = []
	for s: Array in result["signs"]:
		var sign_node := _make_sign(s[0], s[1], s[2])
		node.add_child(sign_node)
		made.append(sign_node)
	add_child(node)
	if world.knock != null:
		for sign_node: Node3D in made:
			world.knock.add_node(sign_node, 0.1, 2.8, 16.0)
	tile["spots"] = result["spots"]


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
			var m := StandardMaterial3D.new()
			m.albedo_color = part[2]
			m.roughness = 0.45
			disc.material = m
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


## Windows and street lamps come on as it gets dark.
func _update_night() -> void:
	var night := 0.0
	if world.atmosphere != null:
		night = 1.0 - smoothstep(0.18, 0.42, float(world.atmosphere.get("daylight")))
	if absf(night - _night) > 0.01:
		_night = night
		for m: ShaderMaterial in [wall_material, shop_material, roof_material]:
			m.set_shader_parameter("night", night)
		lamp_head.emission_energy_multiplier = 9.0 * night
	if night < 0.5 or player == null or not is_instance_valid(player):
		for l in _lights:
			l.visible = false
		return
	# Real light from the few lamps nearest the car.
	var here := player.global_position + Vector3(world.origin_x, 0.0, world.origin_z) - player.global_transform.basis.z * 14.0
	var best: Array = []
	for run: Dictionary in tiles.values():
		var pts: PackedVector3Array = run["lamps"]
		for p in pts:
			var d2 := Vector2(p.x - here.x, p.z - here.z).length_squared()
			if d2 < 14400.0:
				best.append([d2, p])
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in LIGHTS:
		var l := _lights[i]
		if i < best.size():
			var p: Vector3 = best[i][1]
			l.position = Vector3(p.x - world.origin_x, p.y - 0.1, p.z - world.origin_z)
			l.visible = true
		else:
			l.visible = false


## Cars parked along the streets near the player.
func _update_parked() -> void:
	if world.traffic == null:
		return
	var share := float(Settings.v("traffic/parked"))
	var here := player.global_position
	var origin := Vector3(world.origin_x, 0.0, world.origin_z)
	for id: Vector4i in tiles:
		var run: Dictionary = tiles[id]
		if run["lod"] != 0 or (run["spots"] as Array).is_empty():
			continue
		var base := Vector3(float(run["ox"]), 0.0, float(run["oz"]))
		var spots: Array = run["spots"]
		var cars: Dictionary = run["cars"]
		for k in spots.size():
			var spot: Array = spots[k]
			var wp: Vector3 = (spot[0] as Vector3) + base
			var dist := (wp - origin).distance_to(here)
			if cars.has(k):
				if dist > PARK_FAR:
					_remove_parked(cars[k])
					cars.erase(k)
			elif dist < PARK_NEAR and dist > 30.0 and float(spot[2]) < share * 0.62 and parked_count < MAX_PARKED:
				cars[k] = world.traffic.add_parked(wp, spot[1], float(spot[3]))
				parked_count += 1
