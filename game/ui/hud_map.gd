class_name HudMap
extends Control
## The small round map, turning with the car. The roads are drawn once into a layer that is
## then only moved and turned; it is drawn again when the car has gone some way, the route
## changes or new roads arrive.

var hud: Hud
var radius := 108.0
var unit := 1.0
var _range := 280.0
var _roads := Control.new()
var _marks := Control.new()
var _anchor := Vector2.ZERO
var _baked_range := 0.0
var _signature := 0
var _check := 0.0
var _fader := ShaderMaterial.new()
var _k := 1.0
var _right := Vector2.RIGHT
var _fwd := Vector2.UP
var _me := Vector2.ZERO

static var _dot: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fader.shader = load("res://game/ui/shaders/hud_map.gdshader")
	for c: Control in [_roads, _marks]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
	_roads.material = _fader
	_roads.draw.connect(_draw_roads)
	_marks.draw.connect(_draw_marks)
	if _dot == null:
		var img := Image.new()
		img.load_svg_from_string("<svg xmlns='http://www.w3.org/2000/svg' width='32' height='32'><circle cx='16' cy='16' r='14' fill='#fff'/></svg>")
		_dot = ImageTexture.create_from_image(img)


## Puts the map with its middle at a point on the screen.
func lay_out(middle: Vector2, r: float, u: float) -> void:
	position = middle
	radius = r
	unit = u
	_fader.set_shader_parameter("middle", get_global_transform_with_canvas().origin if is_inside_tree() else middle)
	_fader.set_shader_parameter("radius", r)
	_baked_range = 0.0
	queue_redraw()


func step(dt: float) -> void:
	var w: World = hud.world
	var v := hud.vehicle
	_range = lerpf(_range, 230.0 + absf(v.speed) * 5.0, clampf(dt * 1.5, 0.0, 1.0))
	var xf := v.get_global_transform_interpolated()
	_fwd = Vector2(-xf.basis.z.x, -xf.basis.z.z)
	_fwd = _fwd.normalized() if _fwd.length() > 0.01 else Vector2(0, -1)
	_right = Vector2(-_fwd.y, _fwd.x)
	_me = Vector2(xf.origin.x + w.origin_x, xf.origin.z + w.origin_z)
	_k = radius / _range
	_check -= dt
	if _check <= 0.0:
		_check = 0.4
		var sig := w.roads.roads.size() * 31 + hud.nav.route.size() * 7 + (1 if hud.nav.has_route else 0)
		sig = hash([sig, hud.nav.dest_cell, hud.nav.cursor.key if hud.nav.on_road else Vector3i.ZERO])
		if sig != _signature or _me.distance_to(_anchor) > 90.0 or absf(_range / maxf(_baked_range, 1.0) - 1.0) > 0.12:
			_signature = sig
			_anchor = _me
			_baked_range = _range
			_roads.queue_redraw()
	# World metres to the screen: turn so that ahead is up, and shrink.
	var x_axis := Vector2(_right.x, -_fwd.x) * _k
	var y_axis := Vector2(_right.y, -_fwd.y) * _k
	var rel := _anchor - _me
	var t := Transform2D(x_axis, y_axis, x_axis * rel.x + y_axis * rel.y)
	RenderingServer.canvas_item_set_transform(_roads.get_canvas_item(), t)
	_marks.queue_redraw()


func _to_map(wx: float, wz: float) -> Vector2:
	var rel := Vector2(wx - _me.x, wz - _me.y)
	return Vector2(rel.dot(_right), -rel.dot(_fwd)) * _k


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius + 2.0 * unit, Color(UiKit.INK, 0.6), true, -1.0, true)
	draw_arc(Vector2.ZERO, radius + 1.0 * unit, 0.0, TAU, 96, Color(1, 1, 1, 0.3), 1.5 * unit, true)


func _draw_roads() -> void:
	var w: World = hud.world
	var nav := hud.nav
	var k := radius / maxf(_baked_range, 1.0)
	var reach := _baked_range * 1.15 + 260.0
	var on_route := {}
	if nav.has_route:
		for l: Dictionary in nav.route:
			on_route[l["key"]] = true
	var zone: Array = hud.acts.zone_of(nav.cursor.key) if hud.acts != null and nav.on_road else []
	var lines: Array = [] # drawn in order: casing, small roads, main roads, the route, drift zones
	for key: Vector3i in w.roads.roads:
		var rec: Dictionary = w.roads.roads[key]
		var mids: PackedFloat64Array = rec["mids"]
		var d: Dictionary = rec["data"]
		var pts: PackedFloat64Array = d["points"]
		var n: int = rec["n"]
		var cls := int(d["cls"])
		var line := PackedVector2Array()
		for sec in mids.size() / 2:
			if absf(mids[sec * 2] - _anchor.x) > reach or absf(mids[sec * 2 + 1] - _anchor.y) > reach:
				if line.size() >= 2:
					lines.append([line, cls, on_route.has(key)])
				line = PackedVector2Array()
				continue
			var i0 := sec * RoadStreamer.SECTION
			var i1 := mini(i0 + RoadStreamer.SECTION, n - 1)
			for i in range(i0, i1 + 1, 3):
				line.append(Vector2(pts[i * 2] - _anchor.x, pts[i * 2 + 1] - _anchor.y))
			line.append(Vector2(pts[i1 * 2] - _anchor.x, pts[i1 * 2 + 1] - _anchor.y))
		if line.size() >= 2:
			lines.append([line, cls, on_route.has(key)])
	var width := func(cls: int) -> float: return ([4.6, 3.6, 2.4][clampi(cls, 0, 2)]) * unit / k
	for l: Array in lines:
		_roads.draw_polyline(l[0], Color(0, 0, 0, 0.55), float(width.call(l[1])) + 2.4 * unit / k)
	for l: Array in lines:
		_roads.draw_polyline(l[0], Color(0.9, 0.9, 0.88, 0.95) if int(l[1]) < 2 else Color(0.72, 0.64, 0.5, 0.95), width.call(l[1]))
	for l: Array in lines:
		if l[2]:
			_roads.draw_polyline(l[0], UiKit.ACCENT, 5.6 * unit / k)
	if not zone.is_empty() and w.roads.roads.has(nav.cursor.key):
		var pts: PackedFloat64Array = w.roads.roads[nav.cursor.key]["data"]["points"]
		var line := PackedVector2Array()
		for j in range(int(zone[0]), mini(int(zone[1]), pts.size() / 2 - 1) + 1, 3):
			line.append(Vector2(pts[j * 2] - _anchor.x, pts[j * 2 + 1] - _anchor.y))
		if line.size() >= 2:
			_roads.draw_polyline(line, Color(0.78, 0.45, 1.0), 5.0 * unit / k)


func _spot(at: Vector2, r: float, colour: Color) -> void:
	_marks.draw_texture_rect(_dot, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, colour)


func _draw_marks() -> void:
	var w: World = hud.world
	if w == null or hud.vehicle == null:
		return
	if w.traffic != null:
		for car: Node3D in w.traffic.cars:
			var p := _to_map(car.global_position.x + w.origin_x, car.global_position.z + w.origin_z)
			if p.length() < radius * 0.9:
				_spot(p, 2.6 * unit, Color(0.55, 0.8, 1.0, 0.95))
	for cell: Vector2i in w.roads.nodes:
		var node: Dictionary = w.roads.nodes[cell]
		if not node.get("exists", false) or not Navigator.is_place(int(node["type"])):
			continue
		var p := _to_map(float(node["x"]), float(node["z"]))
		if p.length() < radius - 8.0 * unit:
			_spot(p, (3.0 + int(node["type"])) * unit, UiKit.TEXT)
			var name := PlaceNames.name_for(int(w.gen.get_seed()), cell)
			_marks.draw_string_outline(UiKit.font("strong"), p + Vector2(9, 4) * unit, name, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * unit), 4, Color(UiKit.INK, 0.85))
			_marks.draw_string(UiKit.font("strong"), p + Vector2(9, 4) * unit, name, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * unit), UiKit.TEXT)
	if w.landmarks != null:
		for s: Dictionary in w.landmarks.near(_me.x, _me.y):
			var p := _to_map(float(s["x"]), float(s["z"]))
			if p.length() < radius - 10.0 * unit:
				_spot(p, 8.5 * unit, UiKit.INK)
				UiIcons.draw(_marks, {1: "airfield", 2: "quarry", 3: "track"}[int(s["kind"])], p, 12.0 * unit, UiKit.TEXT)
	if hud.nav.has_route:
		var p := _to_map(hud.nav.dest_x, hud.nav.dest_z)
		p = p.limit_length(radius - 4.0 * unit)
		_spot(p, 8.0 * unit, UiKit.INK)
		_spot(p, 6.0 * unit, UiKit.ACCENT_HI)
		_spot(p, 2.4 * unit, UiKit.INK)
	var north := Vector2(-_right.y, _fwd.y) * (radius + 1.0 * unit)
	_spot(north, 9.0 * unit, UiKit.INK)
	UiKit.write_mid(_marks, "bold", north.x - 10.0 * unit, north.y, "N", int(12 * unit), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 20.0 * unit)
	var u := unit
	_marks.draw_colored_polygon(PackedVector2Array([Vector2(0, -13) * u, Vector2(9.5, 10) * u, Vector2(0, 5) * u, Vector2(-9.5, 10) * u]), UiKit.INK)
	_marks.draw_colored_polygon(PackedVector2Array([Vector2(0, -10) * u, Vector2(7, 7.5) * u, Vector2(0, 3) * u, Vector2(-7, 7.5) * u]), UiKit.PLATE)
