class_name RoadSigns
extends Node3D
## Direction signs before junctions and on motorways, and the chevrons on roundabouts.
## What they say comes from Places.signs(). A car can knock them over.

const REACH := 850.0
const WAITS := {"town": 42.0, "open": 100.0, "fast": 380.0} # metres before the junction
const READ := {"town": 24.0, "open": 55.0, "fast": 130.0} # metres before a sign from which it has to be in sight
const LINE := {"town": 0.36, "open": 0.46, "fast": 1.35} # height of a line of text
const FOOT := {"town": 2.1, "open": 1.5, "fast": 2.0} # height of the lower edge
const GREEN := Color(0.0, 0.17, 0.09)
const BLUE := Color(0.005, 0.09, 0.32)
const PALE := Color(0.86, 0.87, 0.85)
const INK := Color(0.035, 0.035, 0.04)
const STEEL := Color(0.42, 0.43, 0.44)

var world: World
var _built := {} # node -> Node3D, or null while on its way
var _timer := 0.0
var _seen := -1
var _last := Vector2.INF
var _paint: StandardMaterial3D
var _font: Font
var _chevrons: Array[Mesh] = [null, null]
var _far := 1.0 # share of the full distance at which they are drawn
var _night := false
var _shade := GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _ready() -> void:
	_paint = StandardMaterial3D.new()
	_paint.vertex_color_use_as_albedo = true
	_paint.vertex_color_is_srgb = false
	_paint.roughness = 0.42
	_font = load("res://assets/ui/fonts/inter.woff2")
	world.shifted.append(_on_shift)
	Settings.changed.connect(_on_setting)
	_judge()


func _on_setting(key: String) -> void:
	if key != "" and not key.begins_with("graphics/"):
		return
	var was := _far
	_judge()
	if was != _far:
		for id: Vector3i in _built.keys():
			if _built[id] != null: # one still on its way is made for the new level when it arrives
				(_built[id] as Node).queue_free()
				_built.erase(id)
		_seen = -1


## On modest computers signs are drawn from less far away, and throw no shadows. They can still be read in time.
func _judge() -> void:
	var level := String(Settings.v("graphics/preset"))
	_far = {"low": 0.62, "medium": 0.8}.get(level, 1.0)
	_shade = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if level == "low" else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## Road signs throw a driver's own light back at them: after dark they stand out from far away.
func _shine() -> void:
	var night: bool = world.atmosphere != null and float(world.atmosphere.get("daylight")) < 0.3
	if night == _night:
		return
	_night = night
	_paint.albedo_color = Color(2.2, 2.2, 2.2).linear_to_srgb() if night else Color.WHITE
	for root: Variant in _built.values():
		if root != null:
			for label: Label3D in (root as Node).find_children("*", "Label3D", true, false):
				_light(label)


func _light(label: Label3D) -> void:
	var pale: bool = label.get_meta("pale")
	label.shaded = not (_night and pale)
	label.modulate = (PALE.darkened(0.45) if _night else PALE) if pale else INK


func _process(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0 and not world.sync_loading:
		return
	_timer = 0.5
	_shine()
	var here := Vector2(world.focus_x, world.focus_z)
	if _seen == world.roads.revision and here.distance_to(_last) < 40.0:
		return
	_seen = world.roads.revision
	_last = here
	var near := {}
	for id: Vector3i in world.roads.nodes:
		var info: Dictionary = world.roads.nodes[id]
		var d := Vector2(float(info["x"]) - here.x, float(info["z"]) - here.y).length()
		if d > REACH + 80.0:
			continue
		near[id] = true
		if d < REACH and not _built.has(id) and says_something(info):
			_built[id] = null
			world.jobs.add(d + 250.0, _work.bind(id, info), _deliver.bind(id))
	for id: Vector3i in _built.keys():
		if not near.has(id):
			if _built[id] != null:
				(_built[id] as Node).queue_free()
			_built.erase(id)


## Ordinary corners in a town have no direction signs.
static func says_something(info: Dictionary) -> bool:
	if (info.get("arms", []) as Array).size() < 3:
		return false
	return int(info["district"]) < 1 or int(info["control"]) in [2, 3]


## How far before the junction a sign stands.
static func gap_before(style: String, length: float) -> float:
	return minf(float(WAITS[style]), length * 0.55)


## The same for a street, where it stands before a bus stop or taxi rank rather than behind it. last: at the end of the
## street, not its start. side: 1 for the right-hand kerb, seen along the street. facilities: those of the street's cell.
static func town_gap(key: Vector3i, length: float, last: bool, side: int, facilities: Array) -> float:
	var gap := gap_before("town", length)
	for l: Dictionary in facilities:
		if not int(l["use"]) in [LotUse.BUS_STOP, LotUse.TAXI_RANK] or l.get("road") != key or int(l.get("side", 0)) != side:
			continue
		var far := length - float(l["along"]) if last else float(l["along"])
		var half := float(l["w"]) * 0.5 + 2.0
		if far + half > gap and far - half < gap + 24.0 and far + half < length * 0.75:
			return far + half
	return gap


## Runs on a worker: where the signs of a junction stand, and what is on them.
func _work(id: Vector3i, info: Dictionary) -> Dictionary:
	var gen := world.gen
	var ox := float(info["x"])
	var oz := float(info["z"])
	var out := {"ox": ox, "oz": oz, "boards": [], "chevrons": []}
	var ways := world.places.signs(id)
	var leaves := 0
	for arm: Array in info["arms"]:
		var r := gen.get_road(arm[0].x, arm[0].y, arm[0].z)
		if r.get("exists", false) and not (bool(r["one_way"]) and bool(arm[1]) != (RoadCursor.side > 0.0)):
			leaves += 1
	for arm: Array in info["arms"]:
		var key: Vector3i = arm[0]
		var starts: bool = arm[1]
		var r := gen.get_road(key.x, key.y, key.z)
		if not r.get("exists", false) or (bool(r["one_way"]) and starts == (RoadCursor.side > 0.0)):
			continue
		var pts: PackedFloat64Array = r["points"]
		var n := pts.size() / 2
		if float(info["ring"]) > 0.0:
			var i := mini(5, n - 1) if starts else maxi(n - 6, 0)
			var way := Vector2(pts[i * 2] - ox, pts[i * 2 + 1] - oz).normalized()
			var p := way * (float(info["ring"]) - 5.5)
			var y := float(info["y"]) + p.x * float(info["gx"]) + p.y * float(info["gz"]) + 0.2
			out["chevrons"].append([Vector3(p.x, y, p.y), Vector3(way.x, 0.0, way.y)])
		if leaves < (3 if not r["one_way"] else 2):
			continue
		var lines: Array = []
		var style := "fast" if int(r["kind"]) == 2 else ("town" if r["in_town"] else "open")
		var gap := gap_before(style, float(r["length"]))
		if style == "town":
			gap = town_gap(key, float(r["length"]), not starts, (-1 if starts else 1) * (1 if RoadCursor.side > 0.0 else -1), gen.get_cell(key.x, key.y).get("facilities", []))
		if gap < float(info["radius"]) + 12.0:
			continue
		# Back along the road from the junction.
		var at := 0 if starts else n - 1
		var on := 1 if starts else -1
		var gone := 0.0
		while gone < gap and at + on >= 0 and at + on < n:
			gone += Vector2(pts[(at + on) * 2] - pts[at * 2], pts[(at + on) * 2 + 1] - pts[at * 2 + 1]).length()
			at += on
		if at == 0 or at == n - 1 or (r["bridge"] as PackedByteArray)[at] != 0 or (r["tunnel"] as PackedByteArray)[at] != 0:
			continue
		var here := Vector2(pts[at * 2], pts[at * 2 + 1])
		var travel := (Vector2(pts[(at - on) * 2], pts[(at - on) * 2 + 1]) - Vector2(pts[(at + on) * 2], pts[(at + on) * 2 + 1])).normalized()
		var last := mini(4, n - 1) if starts else maxi(n - 5, 0)
		var end := 0 if starts else n - 1
		var coming := (Vector2(pts[end * 2], pts[end * 2 + 1]) - Vector2(pts[last * 2], pts[last * 2 + 1])).normalized()
		var off := false
		for w: Dictionary in ways:
			if w["road"] == key and w["starts"] == starts:
				continue
			var text := ""
			for to: Dictionary in w["to"]:
				text = "%s  %d" % [to["name"], maxi(1, roundi(float(to["dist"]) / 1000.0))]
				break
			if w["number"] != "":
				text = w["number"] if text == "" else "%s  %s" % [w["number"], text]
			if w["services"]:
				text = "Services"
			elif w["centre"]:
				text = "Centre"
			var angle := coming.angle_to(w["way"])
			if w["slip"]:
				if absf(angle) > 1.2:
					continue # it leaves the other carriageway
				off = true
				angle = 0.75 * RoadCursor.side # it only bears off a little, but nobody could tell from the arrow
			if absf(angle) < 2.7 and text != "":
				lines.append([angle, text, w["motorway"]])
		if lines.is_empty() or (int(info["control"]) == RoadStreamer.MERGE and not off):
			continue
		if style == "town" and lines.all(func(l: Array) -> bool: return absf(l[0]) < 0.35):
			continue # nobody needs telling to go straight on along a street
		# Two ways to the same place: only the shorter one.
		var best := {}
		for l: Array in lines:
			if not best.has(l[1]) or absf(l[0]) < absf(best[l[1]][0]):
				best[l[1]] = l
		lines = best.values()
		# Straight on at the top, then what is to the left, then what is to the right.
		lines.sort_custom(func(a: Array, b: Array) -> bool:
			var ka := 0 if absf(a[0]) < 0.35 else (1 if a[0] < 0.0 else 2)
			var kb := 0 if absf(b[0]) < 0.35 else (1 if b[0] < 0.0 else 2)
			return ka < kb if ka != kb else absf(a[0]) < absf(b[0]))
		var right := Vector2(-travel.y, travel.x) * RoadCursor.side
		var edge := float(r["half_width"]) + 2.4
		if style == "fast":
			edge = float(r["half_width"]) + float(r["shoulder"]) + 3.2
		elif style == "town":
			edge = float(r["half_width"]) + float(r["park"]) + 0.7
		var spot := here + right * edge
		out["boards"].append({"at": Vector3(spot.x - ox, gen.surface_at(spot.x, spot.y)[6], spot.y - oz), "face": Vector3(-travel.x, 0.0, -travel.y), "outward": right.dot(Vector2(-travel.y, travel.x)), "style": style, "lines": lines.slice(0, 4), "motorway": style == "fast", "road": key, "starts": starts, "room": float(r["pave"]) - 0.3 if style == "town" else INF, "raise": 0.0 if style == "town" else _raise(r, at, on, spot, right, style)})
	return out


## How much higher a board has to stand where the road bends round a bank or lies in a cutting, so that the ground and
## the grass on it do not cover it: seen from the driver's seat at three distances.
func _raise(r: Dictionary, at: int, on: int, spot: Vector2, right: Vector2, style: String) -> float:
	var gen := world.gen
	var pts: PackedFloat64Array = r["points"]
	var ys: PackedFloat32Array = r["y"]
	var lane := 0.0 if bool(r["one_way"]) else float(r["median"]) * 0.5 + float(r["lane_width"]) * (float(r["lanes"]) - 0.5)
	var foot := float(gen.surface_at(spot.x, spot.y)[6]) + float(FOOT[style])
	var need := 0.0
	var gone := 0.0
	var i := at
	for part: float in [0.4, 0.7, 1.0]:
		while gone < float(READ[style]) * part and i + on >= 0 and i + on < ys.size():
			gone += Vector2(pts[(i + on) * 2] - pts[i * 2], pts[(i + on) * 2 + 1] - pts[i * 2 + 1]).length()
			i += on
		var way := (Vector2(pts[(i - on) * 2], pts[(i - on) * 2 + 1]) - Vector2(pts[i * 2], pts[i * 2 + 1])).normalized()
		var eye := Vector2(pts[i * 2], pts[i * 2 + 1]) + Vector2(-way.y, way.x) * RoadCursor.side * lane
		var high := float(ys[i]) + 1.25
		for edge: float in [0.0, 5.0 if style == "fast" else 2.5]:
			for k in range(4, 20):
				var t := k / 20.0
				var p := eye.lerp(spot + right * edge, t)
				need = maxf(need, high + (float(gen.surface_at(p.x, p.y)[6]) + 0.6 - high) / t - foot)
	return minf(need, 3.0)


func _deliver(made: Dictionary, id: Vector3i) -> void:
	if not _built.has(id) or _built[id] != null:
		return
	var root := Node3D.new()
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.set_meta("wx", made["ox"])
	root.set_meta("wz", made["oz"])
	root.position = Vector3(float(made["ox"]) - world.origin_x, 0.0, float(made["oz"]) - world.origin_z)
	add_child(root)
	_built[id] = root
	for b: Dictionary in made["boards"]:
		var one := _board(b)
		if one == null:
			continue
		one.set_meta("board", b)
		root.add_child(one)
		if world.knock != null:
			world.knock.add_node(one, 0.12, float(FOOT[b["style"]]) + 1.0, 300.0 if b["style"] == "fast" else 45.0)
	for c: Array in made["chevrons"]:
		var mi := MeshInstance3D.new()
		mi.mesh = _chevron()
		mi.position = c[0]
		mi.basis = Basis.looking_at(-(c[1] as Vector3), Vector3.UP)
		mi.visibility_range_end = 260.0 * _far
		mi.cast_shadow = _shade
		root.add_child(mi)
		if world.knock != null:
			world.knock.add_node(mi, 0.5, 1.0, 14.0)


## Flat shapes and boxes that share one mesh.
class Sheet:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()

	func flat(corners: Array, z: float, colour: Color, back := false) -> void:
		for k in range(1, corners.size() - 1):
			for p: Vector2 in ([corners[0], corners[k + 1], corners[k]] if back else [corners[0], corners[k], corners[k + 1]]):
				v.append(Vector3(p.x, p.y, z))
				n.append(Vector3(0.0, 0.0, -1.0 if back else 1.0))
				c.append(colour)

	func rect(x0: float, y0: float, x1: float, y1: float, z: float, colour: Color, back := false) -> void:
		flat([Vector2(x0, y1), Vector2(x1, y1), Vector2(x1, y0), Vector2(x0, y0)], z, colour, back)

	func post(x: float, y0: float, y1: float, thick: float, z: float, colour: Color) -> void:
		var h := thick * 0.5
		rect(x - h, y0, x + h, y1, z + h, colour)
		rect(x - h, y0, x + h, y1, z - h, colour, true)
		for s: float in [-1.0, 1.0]:
			var q := [Vector3(x + s * h, y1, z + s * h), Vector3(x + s * h, y1, z - s * h), Vector3(x + s * h, y0, z - s * h), Vector3(x + s * h, y0, z + s * h)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				v.append(q[k])
				n.append(Vector3(s, 0.0, 0.0))
				c.append(colour)

	func mesh(material: Material) -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_COLOR] = c
		var out := ArrayMesh.new()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(0, material)
		return out


## Null where there is no room for it.
func _board(b: Dictionary, small: float = 1.0) -> Node3D:
	var style: String = b["style"]
	var line := float(LINE[style]) * small
	var em := line * 0.62
	var lines: Array = b["lines"]
	var size := 64
	var pixel := em / size
	var wide := 0.0
	var text := ""
	for l: Array in lines:
		wide = maxf(wide, _font.get_string_size(l[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * pixel)
		text += ("" if text == "" else "\n") + str(l[1])
	var arrow := line * 0.95 # room for the arrows
	var pad := line * 0.32
	var w := wide + arrow + pad * 2.0
	if w > float(b["room"]):
		# Between the kerb and the houses: a smaller one, if it can still be read.
		var fit := float(b["room"]) / w * 0.99
		return _board(b, fit) if small == 1.0 and fit > 0.68 else null
	var h := line * lines.size() + pad * 1.2
	var low := float(FOOT[style]) + float(b["raise"])
	var ground: Color = BLUE if b["motorway"] else (GREEN if style == "open" else PALE)
	var ink: Color = INK if style == "town" else PALE
	var s := Sheet.new()
	s.rect(-w * 0.5, low, w * 0.5, low + h, 0.05, ink)
	var rim := line * 0.055
	s.rect(-w * 0.5 + rim, low + rim, w * 0.5 - rim, low + h - rim, 0.056, ground)
	s.rect(-w * 0.5, low, w * 0.5, low + h, 0.03, STEEL, true)
	var thick := 0.16 if style == "fast" else 0.08
	if w > 1.6:
		s.post(-w * 0.32, -0.6, low + h * 0.9, thick, 0.03 - thick * 0.5, STEEL)
		s.post(w * 0.32, -0.6, low + h * 0.9, thick, 0.03 - thick * 0.5, STEEL)
	else:
		s.post(0.0, -0.6, low + h * 0.9, thick, 0.03 - thick * 0.5, STEEL)
	for k in lines.size():
		var y := low + h - pad * 0.6 - line * (k + 0.5)
		var mid := Vector2(-w * 0.5 + pad + arrow * 0.36, y)
		if lines[k][2] and not b["motorway"]:
			s.rect(-w * 0.5 + rim * 2.0, y - line * 0.47, w * 0.5 - rim * 2.0, y + line * 0.47, 0.058, BLUE) # to a motorway
		_arrow(s, mid, float(lines[k][0]), line * 0.34, 0.062, PALE if lines[k][2] else ink)
	var root := Node3D.new()
	root.position = b["at"] + (b["face"] as Vector3).cross(Vector3.UP) * (-w * 0.5 + (0.45 if style == "town" else 0.2)) * float(b["outward"])
	root.basis = Basis.looking_at(-(b["face"] as Vector3), Vector3.UP) # +Z towards the reader
	var mi := MeshInstance3D.new()
	mi.mesh = s.mesh(_paint)
	mi.visibility_range_end = (520.0 if style == "fast" else 260.0) * _far
	mi.cast_shadow = _shade
	root.add_child(mi)
	# Lines that lead to a motorway are pale on blue: a label of their own on a pale board.
	for pale: bool in [true, false]:
		var words := ""
		for l: Array in lines:
			words += ("" if l == lines[0] else "\n") + (str(l[1]) if (bool(l[2]) or style != "town") == pale else " ")
		if words.strip_edges() == "":
			continue
		var label := Label3D.new()
		label.text = words
		label.font = _font
		label.font_size = size
		label.pixel_size = pixel
		label.outline_size = 0
		label.set_meta("pale", pale)
		_light(label)
		label.double_sided = false
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.line_spacing = line / pixel - _font.get_height(size)
		label.position = Vector3(-w * 0.5 + pad + arrow, low + h * 0.5, 0.066)
		label.visibility_range_end = (380.0 if style == "fast" else 170.0) * _far
		root.add_child(label)
	return root


## An arrow that points the way a road leaves: up is straight on.
static func _arrow(s: Sheet, at: Vector2, angle: float, r: float, z: float, colour: Color) -> void:
	var turn := func(list: Array) -> Array:
		return list.map(func(p: Vector2) -> Vector2: return at + (p * r).rotated(-angle))
	s.flat(turn.call([Vector2(0.0, 1.0), Vector2(0.72, 0.18), Vector2(-0.72, 0.18)]), z, colour)
	s.flat(turn.call([Vector2(-0.2, 0.2), Vector2(0.2, 0.2), Vector2(0.2, -1.0), Vector2(-0.2, -1.0)]), z, colour)


## Three white arrowheads on black, that point the way round.
func _chevron() -> Mesh:
	var which := 0 if RoadCursor.side > 0.0 else 1
	if _chevrons[which] == null:
		var s := Sheet.new()
		s.rect(-1.05, 0.42, 1.05, 1.0, 0.03, INK)
		s.rect(-1.05, 0.42, 1.05, 1.0, 0.01, STEEL, true)
		s.post(-0.8, -0.5, 0.95, 0.07, -0.03, STEEL)
		s.post(0.8, -0.5, 0.95, 0.07, -0.03, STEEL)
		for k in 3:
			var x := (k - 1) * 0.66
			for up: float in [1.0, -1.0]:
				var q := [Vector2(-0.24, 0.25 * up), Vector2(0.02, 0.25 * up), Vector2(0.24, 0.0), Vector2(-0.02, 0.0)]
				if (up > 0.0) != (RoadCursor.side > 0.0):
					q.reverse()
				s.flat(q.map(func(p: Vector2) -> Vector2: return Vector2(x + p.x * RoadCursor.side, 0.71 + p.y)), 0.036, PALE)
		_chevrons[which] = s.mesh(_paint)
	return _chevrons[which]


func _on_shift(_delta: Vector3) -> void:
	for id: Vector3i in _built:
		var node: Node3D = _built[id]
		if node != null:
			node.position = Vector3(float(node.get_meta("wx")) - world.origin_x, 0.0, float(node.get_meta("wz")) - world.origin_z)
