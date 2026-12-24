class_name MapScreen
extends Control
## The map: land, roads and places around the player. Click a place to be guided there.

signal closed

const ZOOMS := [8.0, 20.0, 50.0, 120.0] # metres per picture point
const SIZE := 448

var world: World
var nav: Navigator
var acts: Activities
var vehicle: Vehicle
var centre := Vector2.ZERO # world x, z in the middle of the view
var zoom := 1
var _tex: ImageTexture
var _tex_centre := Vector2.ZERO
var _tex_mpp := 1.0
var _task := -1
var _bytes := PackedByteArray()
var _asked_centre := Vector2.ZERO
var _asked_mpp := 0.0
var _places: Array = []
var _dragging := false
var _moved := 0.0
var _font: Font
var _route_points: Dictionary = {} # road key -> PackedFloat64Array
var _hover: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = ThemeDB.fallback_font
	centre = Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
	nav.places_found.connect(_on_places)
	nav.find_places(9)
	nav.route_changed.connect(queue_redraw)
	_ask()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _on_places(list: Array) -> void:
	_places = list
	queue_redraw()


func close() -> void:
	closed.emit()
	queue_free()


## Metres per screen point at the present zoom.
func _mpp() -> float:
	return ZOOMS[zoom] * SIZE / minf(size.x, size.y)


func _ask() -> void:
	if _task >= 0:
		return
	_asked_centre = centre
	_asked_mpp = ZOOMS[zoom]
	var gen := world.gen
	var c := centre
	var mpp := _asked_mpp
	# Wider than tall screens need more than a square, so draw a square that covers the width.
	var span := maxf(size.x, size.y) / maxf(minf(size.x, size.y), 1.0)
	var mpp_wide := mpp * span
	_task = WorkerThreadPool.add_task(func() -> void: _bytes = gen.build_map(c.x, c.y, mpp_wide, SIZE, true))
	_asked_mpp = mpp_wide


func _process(_dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _bytes.size() == SIZE * SIZE * 3:
			var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGB8, _bytes)
			_tex = ImageTexture.create_from_image(img)
			_tex_centre = _asked_centre
			_tex_mpp = _asked_mpp
		queue_redraw()
	var span := maxf(size.x, size.y) / maxf(minf(size.x, size.y), 1.0)
	if _task < 0 and (_tex == null or _tex_centre.distance_to(centre) > _mpp() * 12.0 or absf(_tex_mpp - ZOOMS[zoom] * span) > 0.01):
		_ask()
	var pan := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	if pan.length() > 0.1:
		centre += pan * _mpp() * 14.0
		queue_redraw()


func _to_screen(wx: float, wz: float) -> Vector2:
	return size * 0.5 + (Vector2(wx, wz) - centre) / _mpp()


func _to_world(p: Vector2) -> Vector2:
	return centre + (p - size * 0.5) * _mpp()


func _set_zoom(z: int, about: Vector2) -> void:
	z = clampi(z, 0, ZOOMS.size() - 1)
	if z == zoom:
		return
	var keep := _to_world(about)
	zoom = z
	centre = keep - (about - size * 0.5) * _mpp()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_set_zoom(zoom - 1, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_set_zoom(zoom + 1, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_moved = 0.0
			else:
				_dragging = false
				if _moved < 6.0:
					_pick(event.position)
	elif event is InputEventMouseMotion:
		if _dragging:
			_moved += event.relative.length()
			centre -= event.relative * _mpp()
		var w := _to_world(event.position)
		_hover = nav.nearest_node(w.x, w.y)
		if not _hover.is_empty() and _to_screen(_hover["x"], _hover["z"]).distance_to(event.position) > 40.0:
			_hover = {}
		queue_redraw()


func _pick(at: Vector2) -> void:
	var w := _to_world(at)
	var node := nav.nearest_node(w.x, w.y)
	if node.is_empty() or _to_screen(node["x"], node["z"]).distance_to(at) > 60.0:
		return
	_route_points.clear()
	nav.go_to(node["cell"], node["name"] if Navigator.is_place(int(node["type"])) else "the junction", int(node["type"]))
	queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var handled := true
		if event.is_action("ui_cancel") or event.is_action("map"):
			close()
		elif event.physical_keycode == KEY_EQUAL or event.physical_keycode == KEY_KP_ADD:
			_set_zoom(zoom - 1, size * 0.5)
		elif event.physical_keycode == KEY_MINUS or event.physical_keycode == KEY_KP_SUBTRACT:
			_set_zoom(zoom + 1, size * 0.5)
		elif event.physical_keycode == KEY_BACKSPACE or event.physical_keycode == KEY_DELETE:
			nav.clear_route()
			if acts != null and acts.current == "delivery":
				acts.cancel()
		elif event.physical_keycode == KEY_HOME:
			centre = Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
		elif event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_KP_ENTER:
			_pick(size * 0.5)
		else:
			handled = false
		if handled:
			get_viewport().set_input_as_handled()
			queue_redraw()


func _points_of(key: Vector3i) -> PackedFloat64Array:
	if world.roads.roads.has(key):
		return world.roads.roads[key]["data"]["points"]
	if not _route_points.has(key):
		var r := world.gen.get_road(key.x, key.y, key.z)
		_route_points[key] = r["points"] if r.get("exists", false) else PackedFloat64Array()
	return _route_points[key]


func _label(pos: Vector2, text: String, text_size: int, colour: Color) -> void:
	draw_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, 4, Color(0, 0, 0, 0.7))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, colour)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.09, 0.1))
	if _tex != null:
		var side := SIZE * _tex_mpp / _mpp()
		var top_left := _to_screen(_tex_centre.x, _tex_centre.y) - Vector2(side, side) * 0.5
		draw_texture_rect(_tex, Rect2(top_left, Vector2(side, side)), false)
	var ts := UiKit.fs(15)
	# The route.
	if nav.has_route:
		for l: Dictionary in nav.route:
			var pts := _points_of(l["key"])
			var line := PackedVector2Array()
			var stride := maxi(1, int(_mpp() / 6.0))
			for i in range(0, pts.size() / 2, stride):
				line.append(_to_screen(pts[i * 2], pts[i * 2 + 1]))
			if pts.size() >= 2:
				line.append(_to_screen(pts[pts.size() - 2], pts[pts.size() - 1]))
			if line.size() >= 2:
				draw_polyline(line, Color(0.05, 0.05, 0.05, 0.8), 8.0, true)
				draw_polyline(line, UiKit.ACCENT, 5.0, true)
		var d := _to_screen(nav.dest_x, nav.dest_z)
		draw_circle(d, 10.0, UiKit.ACCENT)
		draw_circle(d, 4.5, Color(0.08, 0.08, 0.08))
	# Places.
	for p: Dictionary in _places:
		var at := _to_screen(p["x"], p["z"])
		if at.x < -50 or at.y < -20 or at.x > size.x + 50 or at.y > size.y + 20:
			continue
		var known: bool = acts != null and acts.discovered(p["cell"])
		var rad := 4.0 + 2.0 * int(p["type"])
		draw_circle(at, rad + 2.0, Color(0, 0, 0, 0.7))
		draw_circle(at, rad, Color.WHITE if known else Color(0.75, 0.75, 0.75))
		if zoom <= 2 or int(p["type"]) >= 2:
			_label(at + Vector2(rad + 6.0, 5.0), String(p["name"]) + ("" if known else "  (not yet visited)"), ts + int(p["type"]), Color.WHITE if known else Color(0.85, 0.85, 0.85))
	if not _hover.is_empty():
		var at := _to_screen(_hover["x"], _hover["z"])
		draw_arc(at, 16.0, 0.0, TAU, 32, UiKit.ACCENT, 3.0, true)
		_label(at + Vector2(22, -14), "Click to be guided to %s" % (_hover["name"] if Navigator.is_place(int(_hover["type"])) else "this junction"), ts, UiKit.ACCENT)
	# The player.
	var me := _to_screen(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
	var f := -vehicle.global_transform.basis.z
	var dir := Vector2(f.x, f.z).normalized() if Vector2(f.x, f.z).length() > 0.01 else Vector2(0, -1)
	var side_v := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([me + dir * 15.0, me - dir * 9.0 + side_v * 9.0, me - dir * 4.0, me - dir * 9.0 - side_v * 9.0]), Color(0.1, 0.45, 1.0))
	draw_polyline(PackedVector2Array([me + dir * 15.0, me - dir * 9.0 + side_v * 9.0, me - dir * 4.0, me - dir * 9.0 - side_v * 9.0, me + dir * 15.0]), Color.WHITE, 2.0, true)
	# Scale bar, compass and help.
	var metres := 100.0
	for step: float in [100.0, 250.0, 500.0, 1000.0, 2500.0, 5000.0, 10000.0, 25000.0]:
		metres = step
		if step / _mpp() > 90.0:
			break
	var mph: bool = Settings.v("drive/units") == "mph"
	var bar_len := metres / _mpp()
	var bar_at := Vector2(size.x - bar_len - 40.0, size.y - 76.0)
	draw_line(bar_at, bar_at + Vector2(bar_len, 0), Color.WHITE, 3.0)
	_label(bar_at + Vector2(0, -8), ("%.2f mi" % (metres / 1609.344)) if mph else (("%d km" % int(metres / 1000.0)) if metres >= 1000.0 else "%d m" % int(metres)), ts, Color.WHITE)
	_label(Vector2(size.x - 50.0, 50.0), "N", UiKit.fs(22), Color.WHITE)
	draw_colored_polygon(PackedVector2Array([Vector2(size.x - 43.0, 4.0), Vector2(size.x - 50.0, 24.0), Vector2(size.x - 36.0, 24.0)]), Color.WHITE)
	draw_rect(Rect2(0, size.y - 50.0, size.x, 50.0), Color(0.04, 0.05, 0.06, 0.85))
	var help := "Click a place to be guided there.   Drag or arrow keys to move, wheel or + and - to zoom, Home for where you are.   Backspace clears the route.   %s or Escape to go back." % Controls.key_text("map")
	draw_string(_font, Vector2(20, size.y - 18.0), help, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, Color(1, 1, 1, 0.85))
	var top := "Map"
	if nav.planning:
		top = "Working out the way…"
	elif nav.has_route:
		top = "Route to %s: %s" % [nav.dest_name, Activities.distance_text(nav.remaining)]
	elif nav.failed != "":
		top = nav.failed
	draw_rect(Rect2(0, 0, _font.get_string_size(top, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.fs(24)).x + 44.0, 52.0), Color(0.04, 0.05, 0.06, 0.85))
	draw_string(_font, Vector2(20, 35), top, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.fs(24), Color.WHITE)
	if _tex == null:
		draw_string(_font, size * 0.5 + Vector2(-80, 60), "Drawing the map…", HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.fs(20), Color(1, 1, 1, 0.8))
