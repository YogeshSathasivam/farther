class_name Tunnels
extends Node3D
## Lines, lights and closes in the stretches where a road runs through a
## mountain. The generator decides where those are; the ground is left open at
## their mouths, and a stone front covers the ragged edge.

const REACH := 1100.0
const ROW := 3.0 # metres between rows of the lining
const LAMP_GAP := 18.0
const WALL := 3.0 # height at which the arch begins
const CROWN := 6.1
const PIER := 1.6 # stone beside the mouth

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


## The tunnels along a road, as [first sample, last sample].
static func runs(d: Dictionary) -> Array:
	var out: Array = []
	var t: PackedByteArray = d.get("tunnel", PackedByteArray())
	var i := t.find(1)
	while i >= 0:
		var j := i
		while j + 1 < t.size() and t[j + 1] == 1:
			j += 1
		out.append([i, j])
		i = t.find(1, j + 1)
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
			if d < REACH + 100.0:
				wanted[id] = true
			if d < REACH and not _built.has(id):
				_built[id] = null
				var data := world.roads.get_data(key)
				if d < 260.0:
					_deliver(_work(data, run[0], run[1]), id)
				else:
					world.jobs.add(d * 0.3, _work.bind(data, int(run[0]), int(run[1])), _deliver.bind(id))
	for id: Vector4i in _built.keys():
		if not wanted.has(id):
			if _built[id] != null:
				(_built[id] as Node).queue_free()
			_built.erase(id)


## A mesh being put together.
class Shell:
	var st := SurfaceTool.new()
	var faces := PackedVector3Array()
	var high := PackedVector3Array() # what is overhead, kept apart so that nothing looking for the ground finds it

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	## Corners in order round the patch; n points to the side it is seen from.
	func quad(p: Array, n: Array, uv: Array, colors: Array, solid: bool, overhead: bool = false) -> void:
		var order := [0, 1, 2, 0, 2, 3]
		if ((p[1] as Vector3) - p[0]).cross((p[2] as Vector3) - p[0]).dot(n[0]) > 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for k: int in order:
			st.set_normal(n[k])
			st.set_uv(uv[k])
			st.set_color(colors[k])
			st.add_vertex(p[k])
			if solid and overhead:
				high.append(p[k])
			elif solid:
				faces.append(p[k])


## The wall's outline on one side, from the walkway up to the crown: distance from the middle, height.
static func _arch(wide: float) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2(wide, 0.16), Vector2(wide, 1.5), Vector2(wide, WALL)])
	for k in range(1, 7):
		var a := PI * 0.5 * k / 6.0
		out.append(Vector2(wide * cos(a), WALL + (CROWN - WALL) * sin(a)))
	return out


## The tubes of a tunnel, as [middle, half of its carriageway, its pier on the left, on the right]: one, or two side
## by side for a dual carriageway, with a thin wall in place of the barrier.
static func tubes(d: Dictionary) -> Array:
	var hw := float(d["half_width"])
	var gap := float(d.get("median", 0.0)) * 0.5
	if gap < 2.0:
		return [[0.0, hw, PIER, PIER]]
	var half := (hw - gap) * 0.5
	var thin := gap - 1.9 # up to the middle, where the two meet
	return [[-gap - half, half, PIER, thin], [gap + half, half, thin, PIER]]


## The same spot of the road, seen from the middle of one of its tubes.
static func _aside(row: Dictionary, off: float) -> Dictionary:
	var out := row.duplicate()
	out["o"] = (row["o"] as Vector3) + (row["right"] as Vector3) * off + Vector3.UP * (float(row["bank"]) * off)
	return out


func _work(d: Dictionary, i0: int, i1: int) -> Dictionary:
	var pipes := tubes(d)
	var pts: PackedFloat64Array = d["points"]
	var ox := pts[i0 * 2]
	var oz := pts[i0 * 2 + 1]
	var shell := Shell.new()
	var arch := _arch(float(pipes[0][1]) + 1.9)
	var gap := LAMP_GAP if pipes.size() == 1 else LAMP_GAP * 1.5
	var n := (d["y"] as PackedFloat32Array).size()
	# A long one goes on in the next length of road: there is no mouth where the two meet.
	var mouths := [i0 > 0 or pipes.size() == 1, i1 < n - 1 or pipes.size() == 1]
	var rows := int((i1 - i0) * 6.0 / ROW)
	var length := (i1 - i0) * 6.0
	var lamps: Array = []
	var prev: Dictionary = {}
	for r in rows + 1:
		var at := TownBuilder.curve_at(d, i0 + (i1 - i0) * float(r) / rows)
		var along := length * r / rows
		var o := Vector3(float(at["x"]) - ox, float(at["y"]), float(at["z"]) - oz)
		var right := Vector3(-float(at["tz"]), 0.0, float(at["tx"]))
		var here := {"o": o, "right": right, "bank": float(at["bank"]), "along": along, "deep": smoothstep(0.0, 22.0, minf(along if mouths[0] else INF, length - along if mouths[1] else INF))}
		if not prev.is_empty():
			for pipe: Array in pipes:
				var a := _aside(prev, pipe[0])
				var b := _aside(here, pipe[0])
				_ring(shell, a, b, arch, pipe[1])
				if r % int(gap / ROW) == 3:
					lamps.append([(b["o"] as Vector3) + Vector3.UP * (CROWN - 0.75), right])
					_lamp(shell, a, b)
		prev = here
	for end in 2:
		if mouths[end]:
			for pipe: Array in pipes:
				_front(shell, d, float(i0 if end == 0 else i1), 1.0 if end == 0 else -1.0, arch, pipe, ox, oz)
	shell.st.generate_tangents()
	var shapes: Array = []
	for faces: PackedVector3Array in [shell.faces, shell.high]:
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		shapes.append(shape)
	return {"ox": ox, "oz": oz, "mesh": shell.st.commit(), "shapes": shapes, "lamps": lamps}


## One length of walkway, wall and arch, both sides.
func _ring(shell: Shell, a: Dictionary, b: Dictionary, arch: PackedVector2Array, hw: float) -> void:
	var tone := func(row: Dictionary, kind: float) -> Color: return Color(kind, float(row["deep"]), 0.0)
	for side: float in [-1.0, 1.0]:
		var spot := func(row: Dictionary, lat: float, up: float) -> Vector3:
			return (row["o"] as Vector3) + (row["right"] as Vector3) * (lat * side) + Vector3.UP * (up + float(row["bank"]) * clampf(lat, 0.0, hw + 0.45) * side)
		# The kerb and the walkway behind it.
		var walk := [Vector2(hw + 0.45, -0.3), Vector2(hw + 0.45, 0.16), Vector2(hw + 1.9, 0.16)]
		for k in 2:
			var p: Vector2 = walk[k]
			var q: Vector2 = walk[k + 1]
			var n: Vector3 = Vector3.UP if k == 1 else (a["right"] as Vector3) * -side
			shell.quad([spot.call(a, p.x, p.y), spot.call(b, p.x, p.y), spot.call(b, q.x, q.y), spot.call(a, q.x, q.y)], [n, n, n, n], [Vector2(a["along"], 0.5 * k), Vector2(b["along"], 0.5 * k), Vector2(b["along"], 0.5 * k + 0.46 * (k + 1)), Vector2(a["along"], 0.5 * k + 0.46 * (k + 1))], [tone.call(a, 0.5), tone.call(b, 0.5), tone.call(b, 0.5), tone.call(a, 0.5)], true)
		var round_way := 0.0
		for k in arch.size() - 1:
			var p := arch[k]
			var q := arch[k + 1]
			var step := p.distance_to(q)
			var ns: Array = []
			for c: Array in [[a, p], [b, p], [b, q], [a, q]]:
				# Smooth round the arch, square on the wall.
				var v: Vector2 = c[1]
				var out := Vector2(1.0, 0.0) if v.y <= WALL else Vector2(v.x / (hw + 1.9), (v.y - WALL) / (CROWN - WALL)).normalized()
				ns.append((((c[0] as Dictionary)["right"] as Vector3) * (-side * out.x) + Vector3.DOWN * out.y).normalized())
			shell.quad([spot.call(a, p.x, p.y), spot.call(b, p.x, p.y), spot.call(b, q.x, q.y), spot.call(a, q.x, q.y)], ns, [Vector2(a["along"], round_way), Vector2(b["along"], round_way), Vector2(b["along"], round_way + step), Vector2(a["along"], round_way + step)], [tone.call(a, 0.0), tone.call(b, 0.0), tone.call(b, 0.0), tone.call(a, 0.0)], true, q.y > WALL)
			round_way += step


## A pair of long glowing fittings under the crown.
func _lamp(shell: Shell, a: Dictionary, b: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		var c: Array = []
		for part: Array in [[a, 1.35], [b, 1.35], [b, 1.6], [a, 1.6]]:
			c.append(((part[0] as Dictionary)["o"] as Vector3) + ((part[0] as Dictionary)["right"] as Vector3) * (side * float(part[1])) + Vector3.UP * (CROWN - 0.42))
		var glow := Color(0.0, 1.0, 1.0)
		shell.quad(c, [Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN], [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN], [glow, glow, glow, glow], false)


## The stone front at one end. inward is +1 where the tunnel runs on along the road from here, -1 where it ends.
func _front(shell: Shell, d: Dictionary, f: float, inward: float, arch: PackedVector2Array, pipe: Array, ox: float, oz: float) -> void:
	var hw: float = pipe[1]
	var at := TownBuilder.curve_at(d, f)
	var o := Vector3(float(at["x"]) - ox, float(at["y"]), float(at["z"]) - oz)
	var right := Vector3(-float(at["tz"]), 0.0, float(at["tx"]))
	o += right * float(pipe[0]) + Vector3.UP * (float(at["bank"]) * float(pipe[0]))
	var ahead := Vector3(float(at["tx"]), 0.0, float(at["tz"])) * inward
	var ys: PackedFloat32Array = d["y"]
	var i := int(f)
	var grade := (ys[i + 1] - ys[i - 1]) / 12.0 * inward
	var stone := Color(1.0, 0.0, 0.0)
	var stones := [stone, stone, stone, stone]
	var put := func(lat: float, up: float, deep: float) -> Vector3: return o + right * lat + Vector3.UP * up + ahead * deep
	var wide := hw + 1.9
	var reach := wide + 8.0
	const OUT := -0.9 # the face stands this far before the first ring
	const BACK := 3.6
	# The top edge: level over the mouth, stepping down to each side.
	var top := func(lat: float) -> float: return 9.2 if absf(lat) <= wide + 1.6 else lerpf(9.2, 6.0, clampf((absf(lat) - wide - 1.6) / (reach - wide - 1.6), 0.0, 1.0))
	var flat := func(list: Array) -> Array:
		var uv: Array = []
		for p: Vector3 in list:
			uv.append(Vector2((p - o).dot(right), -(p - o).y))
		return uv
	for side: float in [-1.0, 1.0]:
		var pier: float = pipe[2] if side < 0.0 else pipe[3]
		var wings := pier >= PIER # between two tubes there is only the wall
		# Face, from the arch outwards.
		var outline: Array = [Vector2(wide, -3.0)]
		for v in arch:
			outline.append(v)
		for k in outline.size() - 1:
			var p: Vector2 = outline[k]
			var q: Vector2 = outline[k + 1]
			var list: Array
			if q.x >= wide - 0.001:
				list = [put.call(p.x * side, p.y, OUT), put.call((wide + pier) * side, p.y, OUT), put.call((wide + pier) * side, q.y, OUT), put.call(q.x * side, q.y, OUT)]
			else:
				list = [put.call(p.x * side, p.y, OUT), put.call(p.x * side, 9.2, OUT), put.call(q.x * side, 9.2, OUT), put.call(q.x * side, q.y, OUT)]
			shell.quad(list, [-ahead, -ahead, -ahead, -ahead], flat.call(list), stones, true, q.y > WALL)
			# The thickness of the arch.
			var n := (right * -side * (1.0 if q.x >= wide - 0.001 else 0.4) + Vector3.DOWN * (0.0 if q.x >= wide - 0.001 else 1.0)).normalized()
			list = [put.call(p.x * side, p.y, OUT), put.call(p.x * side, p.y, 0.1), put.call(q.x * side, q.y, 0.1), put.call(q.x * side, q.y, OUT)]
			shell.quad(list, [n, n, n, n], [Vector2(0.0, k), Vector2(1.0, k), Vector2(1.0, k + 1), Vector2(0.0, k + 1)], stones, true, q.y > WALL)
		var above := [put.call(wide * side, WALL, OUT), put.call((wide + pier) * side, WALL, OUT), put.call((wide + pier) * side, 9.2, OUT), put.call(wide * side, 9.2, OUT)]
		shell.quad(above, [-ahead, -ahead, -ahead, -ahead], flat.call(above), stones, true, true)
		# The wing walls.
		var cols := 4
		for k in cols if wings else 0:
			var l0 := lerpf(wide + pier, reach, float(k) / cols)
			var l1 := lerpf(wide + pier, reach, float(k + 1) / cols)
			var list := [put.call(l0 * side, -3.0, OUT), put.call(l1 * side, -3.0, OUT), put.call(l1 * side, top.call(l1), OUT), put.call(l0 * side, top.call(l0), OUT)]
			shell.quad(list, [-ahead, -ahead, -ahead, -ahead], flat.call(list), stones, true)
		# A coping along the top, reaching back over the gap in the ground.
		var laps := [0.0, wide + pier, reach]
		for k in 2 if wings else 1:
			var l0: float = laps[k]
			var l1: float = laps[k + 1]
			var h0: float = top.call(l0)
			var h1: float = top.call(l1)
			var tilt := (Vector3.UP * (l1 - l0) - right * side * (h1 - h0)).normalized()
			var lid := [put.call(l0 * side, h0, OUT - 0.25), put.call(l1 * side, h1, OUT - 0.25), put.call(l1 * side, h1, BACK), put.call(l0 * side, h0, BACK)]
			shell.quad(lid, [tilt, tilt, tilt, tilt], [Vector2(l0, 0.0), Vector2(l1, 0.0), Vector2(l1, 3.0), Vector2(l0, 3.0)], stones, true, true)
			var lip := [put.call(l0 * side, h0 - 0.35, OUT - 0.25), put.call(l1 * side, h1 - 0.35, OUT - 0.25), put.call(l1 * side, h1, OUT - 0.25), put.call(l0 * side, h0, OUT - 0.25)]
			shell.quad(lip, [-ahead, -ahead, -ahead, -ahead], flat.call(lip), stones, true, true)
			var under := [put.call(l0 * side, h0 - 0.35, OUT - 0.25), put.call(l1 * side, h1 - 0.35, OUT - 0.25), put.call(l1 * side, h1 - 0.35, OUT), put.call(l0 * side, h0 - 0.35, OUT)]
			shell.quad(under, [Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN], [Vector2(l0, 0.0), Vector2(l1, 0.0), Vector2(l1, 0.3), Vector2(l0, 0.3)], stones, false)
			var back := [put.call(l0 * side, 5.0 if k == 1 else 6.6, BACK), put.call(l1 * side, 5.0, BACK), put.call(l1 * side, h1, BACK), put.call(l0 * side, h0, BACK)]
			shell.quad(back, [ahead, ahead, ahead, ahead], flat.call(back), stones, false)
		if wings:
			var tip := [put.call(reach * side, -3.0, OUT), put.call(reach * side, -3.0, BACK), put.call(reach * side, 6.0, BACK), put.call(reach * side, 6.0, OUT)]
			var tn := right * side
			shell.quad(tip, [tn, tn, tn, tn], [Vector2(0.0, 0.0), Vector2(4.5, 0.0), Vector2(4.5, -9.0), Vector2(0.0, -9.0)], stones, true)
		# Paving where the ground was cut away in front.
		var near := -4.6
		var tone := Color(0.5, 0.0, 0.0)
		# It leans with the road, or its edge would stand up through a banked one.
		var lean := float(at["bank"]) * side * (hw + 0.4)
		for part: Array in [[0.0, 0.0, hw + 0.4, lean], [hw + 0.4, lean, wide + (3.6 if wings else pier), lean]]:
			var l0 := float(part[0]) * side
			var l1 := float(part[2]) * side
			var h0 := float(part[1]) - 0.13
			var h1 := float(part[3]) - 0.13
			var slab := [put.call(l0, h0 + grade * near, near), put.call(l1, h1 + grade * near, near), put.call(l1, h1, 0.2), put.call(l0, h0, 0.2)]
			shell.quad(slab, [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP], [Vector2(0.0, 1.0 + absf(l0)), Vector2(0.0, 1.0 + absf(l1)), Vector2(4.8, 1.0 + absf(l1)), Vector2(4.8, 1.0 + absf(l0))], [tone, tone, tone, tone], true)


func _deliver(result: Dictionary, id: Vector4i) -> void:
	if not _built.has(id):
		return
	var node := Node3D.new()
	node.set_meta("wx", result["ox"])
	node.set_meta("wz", result["oz"])
	node.position = Vector3(float(result["ox"]) - world.origin_x, 0.0, float(result["oz"]) - world.origin_z)
	var mi := MeshInstance3D.new()
	mi.mesh = result["mesh"]
	mi.material_override = _material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.add_child(mi)
	for k in 2:
		var body := StaticBody3D.new()
		body.collision_layer = 1 if k == 0 else 4
		body.collision_mask = 0
		body.set_meta("surface", 0)
		body.set_meta("tunnel", true)
		var col := CollisionShape3D.new()
		col.shape = result["shapes"][k]
		body.add_child(col)
		node.add_child(body)
	for l: Array in result["lamps"]:
		var lamp := SpotLight3D.new()
		lamp.light_color = Color(1.0, 0.84, 0.62)
		lamp.light_energy = 5.0
		lamp.light_specular = 0.6
		lamp.spot_range = 17.0
		lamp.spot_angle = 82.0
		lamp.spot_angle_attenuation = 0.35
		lamp.spot_attenuation = 0.9
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 150.0
		lamp.distance_fade_length = 50.0
		lamp.position = l[0]
		lamp.rotation.x = -PI * 0.5
		node.add_child(lamp)
	add_child(node)
	_built[id] = node


func _on_shift(_delta: Vector3) -> void:
	for id: Vector4i in _built:
		var node: Node3D = _built[id]
		if node != null:
			node.position = Vector3(float(node.get_meta("wx")) - world.origin_x, 0.0, float(node.get_meta("wz")) - world.origin_z)
