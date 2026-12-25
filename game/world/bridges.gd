class_name Bridges
extends Node3D
## Builds what holds a road up where it crosses water: stone arches with a parapet on
## lesser roads, concrete beams on piers with a low wall and a steel rail on main ones and
## long crossings. The generator decides where the bridges are.

const REACH := 2600.0
const SHOULDER := 1.6 # the road's own surface runs this far out
const WALL := 0.4

var world: World
var _built: Dictionary = {} # Vector4i(ci, cj, dir, first sample) -> Node3D, or null while on its way
var _known: Dictionary = {} # road key -> [[first, last], ...]
var _material: ShaderMaterial
var _timer := 0.0


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = load("res://game/shaders/tunnel.gdshader")
	_material.set_shader_parameter("walls_tex", load("res://assets/buildings/walls_albedo.jpg"))
	_material.set_shader_parameter("walls_nm", load("res://assets/buildings/walls_normal.jpg"))
	world.shifted.append(_on_shift)


## The bridges along a road, as [first sample, last sample].
static func runs(d: Dictionary) -> Array:
	var out: Array = []
	var b: PackedByteArray = d.get("bridge", PackedByteArray())
	var i := b.find(1)
	while i >= 0:
		var j := i
		while j + 1 < b.size() and b[j + 1] == 1:
			j += 1
		out.append([i, j])
		i = b.find(1, j + 1)
	return out


func _process(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0 and not world.sync_loading:
		return
	_timer = 0.5
	refresh()


func refresh() -> void:
	var here := Vector2(world.focus_x, world.focus_z)
	for key: Vector3i in _known.keys():
		if not world.roads.roads.has(key):
			_known.erase(key)
	var wanted: Dictionary = {}
	for key: Vector3i in world.roads.roads:
		if not _known.has(key):
			_known[key] = runs(world.roads.get_data(key))
		for run: Array in _known[key]:
			var pts: PackedFloat64Array = world.roads.get_data(key)["points"]
			var d := INF
			for i: int in [run[0], (int(run[0]) + int(run[1])) / 2, run[1]]:
				d = minf(d, Vector2(pts[i * 2], pts[i * 2 + 1]).distance_to(here))
			var id := Vector4i(key.x, key.y, key.z, run[0])
			if d < REACH + 200.0:
				wanted[id] = true
			if d < REACH and not _built.has(id):
				_built[id] = null
				world.jobs.add(d * 0.4, _work.bind(world.roads.get_data(key), int(run[0]), int(run[1])), _deliver.bind(id))
	for id: Vector4i in _built.keys():
		if not wanted.has(id):
			if _built[id] != null:
				(_built[id] as Node).queue_free()
			_built.erase(id)


## Where the underside is, along the bridge: [metres along, height below the road, or INF for down
## to the ground]. Two entries at one place make a face standing upright. A high viaduct stands on
## fewer and stouter piers, and its beam is deeper over each of them.
static func _underside(length: float, stone: bool, height: float) -> Array:
	var out: Array = [[0.0, INF]]
	var tall := 0.0 if stone else smoothstep(22.0, 80.0, height)
	var span := 13.0 if stone else lerpf(24.0, 58.0, tall)
	var pier := 1.8 if stone else lerpf(1.1, 4.2, tall)
	var count := maxi(1, roundi((length - pier) / (span + pier)))
	var open := (length - pier * (count + 1)) / count
	var s := pier
	for k in count:
		out.append([s, INF])
		if stone:
			# A flat arch: highest in the middle, springing low from the piers.
			for q in 11:
				var u := q / 10.0
				var rise := sqrt(maxf(1.0 - pow(u * 2.0 - 1.0, 2.0) * 0.93, 0.0))
				out.append([s + open * u, lerpf(2.5, 0.75, rise)])
		elif tall > 0.02:
			for q in 13:
				var u := q / 12.0
				out.append([s + open * u, lerpf(1.25, 2.0, tall) + 2.6 * tall * pow(absf(u * 2.0 - 1.0), 2.0)])
		else:
			out.append([s, 1.25])
			out.append([s + open, 1.25])
		s += open
		out.append([s, INF])
		s += pier
	out.append([length, INF])
	return out


func _work(d: Dictionary, i0: int, i1: int) -> Dictionary:
	return build(world.gen, d, i0, i1)


## The mesh and the solid shape of one bridge, from its first sample to its last.
func build(gen: WorldGen, d: Dictionary, i0: int, i1: int) -> Dictionary:
	var hw := float(d["half_width"])
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	# The ground is left alone one sample further each way; the ends stand in the banks there.
	var f0 := maxf(i0 - 1.2, 0.0)
	var f1 := minf(i1 + 1.2, n - 1.01)
	var ox := pts[i0 * 2]
	var oz := pts[i0 * 2 + 1]
	var length := (f1 - f0) * 6.0
	var stone := int(d["cls"]) != 0 and length < 110.0
	var shell := Tunnels.Shell.new()
	var height := 0.0
	for i in range(i0, i1 + 1, 3):
		height = maxf(height, float(d["y"][i]) - gen.base_height(pts[i * 2], pts[i * 2 + 1]))
	var profile := _underside(length, stone, height)
	var tight := _tight(d, int(f0), int(f1), hw + SHOULDER + WALL)
	# More rows where the underside runs straight, so that the bridge follows the road; many round a corner.
	var rows: Array = []
	for k in profile.size():
		if k > 0:
			var gap := float(profile[k][0]) - float(profile[k - 1][0])
			var middle := f0 + (float(profile[k][0]) + float(profile[k - 1][0])) / 12.0
			var fine := Array(tight).any(func(i: int) -> bool: return absf(i - middle) < 2.5 + gap / 12.0)
			var parts := int(ceil(gap / (0.4 if fine else 3.0)))
			for q in range(1, parts):
				rows.append([lerpf(profile[k - 1][0], profile[k][0], float(q) / parts), profile[k][1] if is_inf(profile[k - 1][1]) else lerpf(profile[k - 1][1], profile[k][1], float(q) / parts)])
		rows.append(profile[k])
	var out := hw + SHOULDER + WALL
	var inner := hw + SHOULDER - 0.05
	var top := 0.85 if stone else 0.5
	var tone := Color(1.0, 0.0, 0.0) if stone else Color(0.5, 0.0, 0.0)
	var tones := [tone, tone, tone, tone]
	var prev: Dictionary = {}
	for row: Array in rows:
		var at := TownBuilder.curve_at(d, f0 + float(row[0]) / 6.0)
		var o := Vector3(float(at["x"]) - ox, float(at["y"]), float(at["z"]) - oz)
		var right := Vector3(-float(at["tz"]), 0.0, float(at["tx"]))
		var under := o.y - float(row[1])
		if is_inf(row[1]):
			var ground := INF
			for side: float in [-1.0, 0.0, 1.0]:
				ground = minf(ground, gen.base_height(float(at["x"]) + right.x * out * side, float(at["z"]) + right.z * out * side))
			under = minf(ground - 0.8, o.y - 1.5)
		var here := {"o": o, "right": right, "bank": float(at["bank"]), "s": float(row[0]), "under": under, "ahead": Vector3(float(at["tx"]), 0.0, float(at["tz"]))}
		for side: float in [-1.0, 1.0]:
			here[side] = not tight.is_empty() and _on_road(d, f0 + float(row[0]) / 6.0, float(at["x"]) + right.x * inner * side, float(at["z"]) + right.z * inner * side)
		if not prev.is_empty():
			_piece(shell, prev, here, out, inner, top, tones, stone)
		prev = here
	if not stone:
		_rails(shell, d, f0, length, hw, ox, oz, top)
	shell.st.generate_tangents()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(shell.faces)
	return {"ox": ox, "oz": oz, "mesh": shell.st.commit(), "shape": shape}


## The samples at which the road bends so sharply that a wall on the inside of the bend would come to stand
## on the road.
static func _tight(d: Dictionary, i0: int, i1: int, out: float) -> PackedInt32Array:
	var found := PackedInt32Array()
	var pts: PackedFloat64Array = d["points"]
	for i in range(maxi(i0, 1), mini(i1 + 1, pts.size() / 2 - 1)):
		var a := Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1])
		var b := Vector2(pts[i * 2 + 2] - pts[i * 2], pts[i * 2 + 3] - pts[i * 2 + 1])
		if absf(a.angle_to(b)) * (out + 3.0) > (a.length() + b.length()) * 0.5:
			found.append(i)
	return found


## Whether a place beside the road at sample f is on the road's own carriageway a little further along. The two
## walls on the inside of a corner run on half a metre past the point where they meet, so that it is closed.
static func _on_road(d: Dictionary, f: float, x: float, z: float) -> bool:
	var pts: PackedFloat64Array = d["points"]
	var room := float(d["half_width"]) + 1.0
	for i in range(maxi(int(f) - 6, 0), mini(int(f) + 7, pts.size() / 2 - 1)):
		# From the place itself, so that the numbers stay small.
		var a := Vector2(pts[i * 2] - x, pts[i * 2 + 1] - z)
		var b := Vector2(pts[i * 2 + 2] - x, pts[i * 2 + 3] - z)
		if Geometry2D.get_closest_point_to_segment(Vector2.ZERO, a, b).length() < room:
			return true
	return false


## One length of the bridge: both walls, the coping on them, and the underside.
func _piece(shell: Tunnels.Shell, a: Dictionary, b: Dictionary, out: float, inner: float, top: float, tones: Array, stone: bool) -> void:
	var at := func(r: Dictionary, lat: float, y: float) -> Vector3:
		var o: Vector3 = r["o"]
		var p := o + (r["right"] as Vector3) * lat
		p.y = y
		return p
	var deck := func(r: Dictionary, side: float) -> float: return (r["o"] as Vector3).y + float(r["bank"]) * side * inner
	var sa := float(a["s"])
	var sb := float(b["s"])
	if sb - sa < 0.001:
		# A face standing upright: the side of a pier.
		var n: Vector3 = (a["ahead"] as Vector3) * (1.0 if float(a["under"]) < float(b["under"]) else -1.0)
		var h := float(b["under"]) - float(a["under"])
		shell.quad([at.call(a, -out, a["under"]), at.call(a, out, a["under"]), at.call(b, out, b["under"]), at.call(b, -out, b["under"])], [n, n, n, n], [Vector2(0.0, 0.0), Vector2(out * 2.0, 0.0), Vector2(out * 2.0, -h), Vector2(0.0, -h)], tones, false)
		return
	for side: float in [-1.0, 1.0]:
		if a[side] or b[side]:
			continue # the road itself lies there
		var ta: float = deck.call(a, side) + top
		var tb: float = deck.call(b, side) + top
		var n0: Vector3 = (a["right"] as Vector3) * side
		var n1: Vector3 = (b["right"] as Vector3) * side
		shell.quad([at.call(a, out * side, a["under"]), at.call(b, out * side, b["under"]), at.call(b, out * side, tb), at.call(a, out * side, ta)], [n0, n1, n1, n0], [Vector2(sa, ta - float(a["under"]) + 0.2), Vector2(sb, tb - float(b["under"]) + 0.2), Vector2(sb, 0.2), Vector2(sa, 0.2)], tones, false)
		shell.quad([at.call(a, inner * side, ta - top - 0.4), at.call(b, inner * side, tb - top - 0.4), at.call(b, inner * side, tb), at.call(a, inner * side, ta)], [-n0, -n1, -n1, -n0], [Vector2(sa, top + 0.4), Vector2(sb, top + 0.4), Vector2(sb, 0.0), Vector2(sa, 0.0)], tones, true)
		# The coping stands out a little on both sides.
		var lip := 0.07 if stone else 0.03
		var high := 0.14
		var up := [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
		shell.quad([at.call(a, (inner - lip) * side, ta + high), at.call(b, (inner - lip) * side, tb + high), at.call(b, (out + lip) * side, tb + high), at.call(a, (out + lip) * side, ta + high)], up, [Vector2(sa, 0.2), Vector2(sb, 0.2), Vector2(sb, 0.7), Vector2(sa, 0.7)], tones, true)
		for edge: Array in [[out + lip, 1.0], [inner - lip, -1.0]]:
			var e0 := n0 * float(edge[1])
			var e1 := n1 * float(edge[1])
			shell.quad([at.call(a, float(edge[0]) * side, ta - 0.02), at.call(b, float(edge[0]) * side, tb - 0.02), at.call(b, float(edge[0]) * side, tb + high), at.call(a, float(edge[0]) * side, ta + high)], [e0, e1, e1, e0], [Vector2(sa, 0.3), Vector2(sb, 0.3), Vector2(sb, 0.15), Vector2(sa, 0.15)], tones, false)
	var slope := (float(b["under"]) - float(a["under"])) / (sb - sa)
	var down := ((a["ahead"] as Vector3) * slope + Vector3.DOWN).normalized()
	shell.quad([at.call(a, -out, a["under"]), at.call(b, -out, b["under"]), at.call(b, out, b["under"]), at.call(a, out, a["under"])], [down, down, down, down], [Vector2(sa, 0.0), Vector2(sb, 0.0), Vector2(sb, out * 2.0), Vector2(sa, out * 2.0)], tones, false)


## A pair of steel rails on posts along each low wall.
func _rails(shell: Tunnels.Shell, d: Dictionary, f0: float, length: float, hw: float, ox: float, oz: float, top: float) -> void:
	var lat := hw + SHOULDER + WALL * 0.5
	var tone := Color(0.5, 0.0, 0.0)
	var tones := [tone, tone, tone, tone]
	var uv := [Vector2(0.0, 0.5), Vector2(1.0, 0.5), Vector2(1.0, 0.6), Vector2(0.0, 0.6)]
	var count := int(length / 2.5)
	var tight := _tight(d, int(f0), int(f0 + length / 6.0), hw + SHOULDER + WALL)
	for side: float in [-1.0, 1.0]:
		var before := Vector3.ZERO
		var stood := false
		for k in count + 1:
			var at := TownBuilder.curve_at(d, f0 + length * k / count / 6.0)
			var right := Vector3(-float(at["tz"]), 0.0, float(at["tx"]))
			var ahead := Vector3(float(at["tx"]), 0.0, float(at["tz"]))
			var foot := Vector3(float(at["x"]) - ox, float(at["y"]) + float(at["bank"]) * side * lat + top + 0.1, float(at["z"]) - oz) + right * (lat * side)
			if not tight.is_empty() and _on_road(d, f0 + length * k / count / 6.0, float(at["x"]) + right.x * lat * side, float(at["z"]) + right.z * lat * side):
				stood = false
				continue
			for f: Array in [[right, ahead], [-right, ahead], [ahead, right], [-ahead, right]]:
				var n: Vector3 = f[0]
				var w: Vector3 = (f[1] as Vector3) * 0.04
				shell.quad([foot + n * 0.04 - w, foot + n * 0.04 + w, foot + n * 0.04 + w + Vector3.UP * 0.62, foot + n * 0.04 - w + Vector3.UP * 0.62], [n, n, n, n], uv, tones, false)
			if stood:
				for h: float in [0.28, 0.58]:
					for f: Array in [[right * 0.05, Vector3.UP * 0.05], [right * -0.05, Vector3.UP * 0.05], [Vector3.UP * 0.05, right * 0.05]]:
						var o: Vector3 = Vector3.UP * h + (f[0] as Vector3)
						var w: Vector3 = f[1]
						var n: Vector3 = (f[0] as Vector3).normalized()
						shell.quad([before + o - w, foot + o - w, foot + o + w, before + o + w], [n, n, n, n], uv, tones, false)
			before = foot
			stood = true


func _deliver(result: Dictionary, id: Vector4i) -> void:
	if not _built.has(id) or _built[id] != null:
		return
	var node := MeshInstance3D.new()
	node.mesh = result["mesh"]
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.set_meta("wx", result["ox"])
	node.set_meta("wz", result["oz"])
	node.position = Vector3(float(result["ox"]) - world.origin_x, 0.0, float(result["oz"]) - world.origin_z)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", 0)
	var col := CollisionShape3D.new()
	col.shape = result["shape"]
	body.add_child(col)
	node.add_child(body)
	add_child(node)
	_built[id] = node


func _on_shift(_delta: Vector3) -> void:
	for id: Vector4i in _built:
		var node: Node3D = _built[id]
		if node != null:
			node.position = Vector3(float(node.get_meta("wx")) - world.origin_x, 0.0, float(node.get_meta("wz")) - world.origin_z)
