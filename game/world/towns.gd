class_name Towns
extends Node3D
## Villages, towns, cities and farms: puts up the buildings, paving, street
## lamps, signs and parked cars along the built-up stretches of road near the
## player, and takes them away again behind.

const LOAD_DIST := 1500.0
const DROP_DIST := 1900.0
const PARK_NEAR := 380.0
const PARK_FAR := 470.0
const MAX_PARKED := 40
const LIGHTS := 6

var world: World
var player: Vehicle
var runs := {} # id -> record of one built-up stretch
var by_road := {} # road key -> [ids]
var squares := {} # junction cell -> record of where the streets of a town meet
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
	world.roads.road_added = _on_road_added
	world.roads.road_removed = _on_road_removed
	for key: Vector3i in world.roads.roads:
		_on_road_added(key, world.roads.roads[key]["data"])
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


func _on_road_added(key: Vector3i, d: Dictionary) -> void:
	if not d.has("built"):
		return
	var built: PackedByteArray = d["built"]
	var pts: PackedFloat64Array = d["points"]
	var n := built.size()
	var ids: Array = []
	var i := 0
	while i < n:
		var kind := built[i]
		if kind == 0:
			i += 1
			continue
		var j := i
		while j + 1 < n and built[j + 1] == kind:
			j += 1
		if j - i >= 3:
			var id := _next_id
			_next_id += 1
			var marks: Array[Vector2] = []
			for m: int in [i, (i + j) / 2, j]:
				marks.append(Vector2(pts[m * 2], pts[m * 2 + 1]))
			runs[id] = {"key": key, "i0": i, "i1": j, "kind": kind, "marks": marks, "state": 0, "node": null, "spots": [], "cars": {}, "lamps": PackedVector3Array()}
			ids.append(id)
		i = j + 1
	if not ids.is_empty():
		by_road[key] = ids


func _on_road_removed(key: Vector3i) -> void:
	if not by_road.has(key):
		return
	for id: int in by_road[key]:
		_unload(id)
		runs.erase(id)
	by_road.erase(key)


func _unload(id: int) -> void:
	var run: Dictionary = runs[id]
	if run["node"] != null:
		(run["node"] as Node3D).queue_free()
		run["node"] = null
	var cars: Dictionary = run["cars"]
	for k: int in cars:
		_remove_parked(cars[k])
	cars.clear()
	run["spots"] = []
	run["lamps"] = PackedVector3Array()
	run["state"] = 0


func _remove_parked(car: Variant) -> void:
	if car != null and is_instance_valid(car) and world.traffic != null:
		world.traffic.remove(car)
		parked_count -= 1


func _on_shift(delta: Vector3) -> void:
	for id: int in runs:
		var run: Dictionary = runs[id]
		if run["node"] != null:
			(run["node"] as Node3D).position = Vector3(float(run["ox"]) - world.origin_x, 0.0, float(run["oz"]) - world.origin_z)
	for cell: Vector2i in squares:
		var run: Dictionary = squares[cell]
		if run["node"] != null:
			(run["node"] as Node3D).position = Vector3(float(run["ox"]) - world.origin_x, 0.0, float(run["oz"]) - world.origin_z)
	for l in _lights:
		l.position += delta


func _distance(run: Dictionary, px: float, pz: float) -> float:
	var best := 1e12
	for m: Vector2 in run["marks"]:
		best = minf(best, m.distance_to(Vector2(px, pz)))
	return best


func _process(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 0.4
	var px := world.focus_x
	var pz := world.focus_z
	for id: int in runs:
		var run: Dictionary = runs[id]
		var dist := _distance(run, px, pz)
		if run["state"] == 0 and dist < LOAD_DIST:
			run["state"] = 1
			var d: Dictionary = world.roads.get_data(run["key"])
			var key: Vector3i = run["key"]
			var seed_value := hash([key, int(run["i0"]), world.gen.get_seed()])
			world.jobs.add(dist + 200.0, TownBuilder.build.bind(world.gen, d, int(run["i0"]), int(run["i1"]), int(run["kind"]), seed_value, RoadCursor.side), _deliver.bind(id))
		elif run["state"] == 2 and dist > DROP_DIST:
			_unload(id)
	_update_squares(px, pz)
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


## The meeting place of a town's streets, once every street there is known.
func _update_squares(px: float, pz: float) -> void:
	for cell: Vector2i in world.roads.nodes:
		var info: Dictionary = world.roads.nodes[cell]
		if squares.has(cell) or not info.get("exists", false) or int(info["type"]) < 2 or int(info["type"]) > 3:
			continue
		var dist := Vector2(float(info["x"]) - px, float(info["z"]) - pz).length()
		if dist > LOAD_DIST:
			continue
		var expected := 0
		for dir in 4:
			expected += int(world.gen.has_road(cell.x, cell.y, dir))
			expected += int(world.gen.has_road(cell.x - RoadStreamer.DI[dir], cell.y - RoadStreamer.DJ[dir], dir))
		var arms: Array = []
		for arm: Array in world.roads.roads_at(cell):
			arms.append([world.roads.get_data(arm[0]), arm[1]])
		if arms.size() < expected or arms.size() < 2:
			continue
		squares[cell] = {"state": 1, "node": null, "lamps": PackedVector3Array(), "x": float(info["x"]), "z": float(info["z"])}
		world.jobs.add(dist + 150.0, TownBuilder.square.bind(world.gen, info, arms, int(info["type"]), RoadCursor.side), _deliver_square.bind(cell))
	var drop: Array[Vector2i] = []
	for cell: Vector2i in squares:
		var run: Dictionary = squares[cell]
		if run["state"] == 2 and Vector2(float(run["x"]) - px, float(run["z"]) - pz).length() > DROP_DIST:
			drop.append(cell)
	for cell in drop:
		if squares[cell]["node"] != null:
			(squares[cell]["node"] as Node3D).queue_free()
		squares.erase(cell)


func _deliver_square(result: Dictionary, cell: Vector2i) -> void:
	if squares.has(cell):
		_put_up(result, squares[cell])


func _deliver(result: Dictionary, id: int) -> void:
	if not runs.has(id) or runs[id]["state"] != 1:
		return
	_put_up(result, runs[id])


func _put_up(result: Dictionary, run: Dictionary) -> void:
	run["state"] = 2
	if result.get("empty", false):
		return
	var node := Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	run["ox"] = float(result["ox"])
	run["oz"] = float(result["oz"])
	node.position = Vector3(float(result["ox"]) - world.origin_x, 0.0, float(result["oz"]) - world.origin_z)
	var kind: int = result["kind"]
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	for part: Array in [["walls", shop_material if kind == 3 else wall_material, true], ["roofs", roof_material, true], ["ground", roof_material, false]]:
		var arr: Array = result[part[0]]
		if arr.is_empty():
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = part[1]
		if not part[2]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	for part: Array in [["tar", world.roads.junction_material], ["paint", paint_material]]:
		if (result[part[0]] as Array).is_empty():
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result[part[0]])
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = part[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if part[0] == "paint":
			mi.visibility_range_end = 260.0
		node.add_child(mi)
	# Things to bump into.
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	for b: Array in result["boxes"]:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[3]
		col.shape = shape
		var a: Vector3 = b[1]
		var o: Vector3 = b[2]
		col.transform = Transform3D(Basis(a, Vector3.UP, o), b[0])
		body.add_child(col)
	var lamps: PackedFloat32Array = result["lamps"]
	var lamp_points := PackedVector3Array()
	if lamps.size() > 0:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = lamp_mesh
		mm.instance_count = lamps.size() / 4
		for i in mm.instance_count:
			var p := Vector3(lamps[i * 4], lamps[i * 4 + 1], lamps[i * 4 + 2])
			var basis := Basis(Vector3.UP, lamps[i * 4 + 3])
			mm.set_instance_transform(i, Transform3D(basis, p))
			lamp_points.append(Vector3(p.x + float(result["ox"]), p.y, p.z + float(result["oz"])) + basis * Vector3(0.0, 6.5, 1.95))
			var col := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = 0.1
			shape.height = 5.0
			col.shape = shape
			col.position = p + Vector3(0.0, 2.5, 0.0)
			body.add_child(col)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mmi)
	run["lamps"] = lamp_points
	_plant_trees(result["trees"], node, body)
	node.add_child(body)
	var faces: PackedVector3Array = result["ground_faces"]
	if faces.size() > 0:
		var paving := StaticBody3D.new()
		paving.collision_layer = 1
		paving.collision_mask = 0
		paving.set_meta("surface", 0)
		var col := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		col.shape = shape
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
	run["node"] = node
	run["spots"] = result["spots"]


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
	for run: Dictionary in runs.values() + squares.values():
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
	for id: int in runs:
		var run: Dictionary = runs[id]
		if run["state"] != 2 or (run["spots"] as Array).is_empty():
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
