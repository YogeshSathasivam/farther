class_name MapScreen
extends UiScreen
## The map: land, roads and places around the player. Point at a place to be guided there.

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
var _sites: Array = [] # airfields, quarries and circuits
const SITE_ICONS := {1: "airfield", 2: "quarry", 3: "track"}
var _aiming := false # moving about with keys or a stick: the middle of the view is the pointer


func _build() -> void:
	_slide = Vector2.ZERO
	content.visible = false
	_font = UiKit.font("strong")
	centre = Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
	nav.places_found.connect(_on_places)
	nav.find_places(9)
	nav.landmarks_found.connect(_on_landmarks)
	nav.find_landmarks(6)
	nav.route_changed.connect(queue_redraw)
	hints.show_items([["accept", "GO THERE"], ["arrows", "MOVE"], ["page_left page_right", "ZOOM"], ["y", "WHERE I AM"], ["x", "CLEAR ROUTE"], ["back", "DRIVE ON"]])
	focus_mode = Control.FOCUS_ALL
	grab_focus.call_deferred()
	if UiNav.me != null:
		UiNav.me.device_changed.connect(queue_redraw)
	_ask()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _on_landmarks(list: Array) -> void:
	_sites = list
	queue_redraw()


## The place, junction or landmark nearest a point of the screen, if any is close enough to mean.
func _under(at: Vector2, reach: float) -> Dictionary:
	var best := {}
	var best_d := reach
	for s: Dictionary in _sites:
		var d := _to_screen(s["x"], s["z"]).distance_to(at)
		if d < best_d:
			best_d = d
			best = s
	var w := _to_world(at)
	var node := nav.nearest_node(w.x, w.y)
	if not node.is_empty() and _to_screen(node["x"], node["z"]).distance_to(at) < best_d:
		best = node
	return best


func _on_places(list: Array) -> void:
	_places = list
	queue_redraw()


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


func _process(dt: float) -> void:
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
	if pan.length() > 0.1 and not leaving:
		centre += pan * _mpp() * 840.0 * minf(dt, 0.05)
		_aiming = true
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
		_aiming = false
		if _dragging:
			_moved += event.relative.length()
			centre -= event.relative * _mpp()
		_hover = _under(event.position, 40.0)
		queue_redraw()


func _pick(at: Vector2) -> void:
	var node := _under(at, 60.0)
	if node.is_empty():
		return
	_route_points.clear()
	if node.has("key"):
		nav.go_to_landmark(node)
		queue_redraw()
		return
	nav.go_to(node["cell"], node["name"] if Navigator.is_place(int(node["type"])) else "the junction", int(node["type"]))
	queue_redraw()


func _button(event: InputEvent) -> bool:
	if event.is_action_pressed("menu_page_left") or (event is InputEventKey and event.pressed and event.physical_keycode in [KEY_MINUS, KEY_KP_SUBTRACT]):
		_set_zoom(zoom + 1, size * 0.5)
	elif event.is_action_pressed("menu_page_right") or (event is InputEventKey and event.pressed and event.physical_keycode in [KEY_EQUAL, KEY_KP_ADD]):
		_set_zoom(zoom - 1, size * 0.5)
	elif event.is_action_pressed("menu_x") or (event is InputEventKey and event.pressed and event.physical_keycode == KEY_BACKSPACE):
		nav.clear_route()
		if acts != null and acts.current == "delivery":
			acts.cancel()
	elif event.is_action_pressed("menu_y") or (event is InputEventKey and event.pressed and event.physical_keycode == KEY_HOME):
		centre = Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
	elif event.is_action_pressed("ui_accept"):
		UiKit.sound("select")
		_pick(size * 0.5)
	elif event is InputEventKey and event.pressed and not event.echo and event.is_action("map"):
		back()
	elif event.is_action("ui_left") or event.is_action("ui_right") or event.is_action("ui_up") or event.is_action("ui_down"):
		pass # read every frame in _process
	else:
		return false
	queue_redraw()
	return true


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
		draw_texture_rect(_tex, Rect2(top_left, Vector2(side, side)), false, Color(0.62, 0.66, 0.7))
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
				draw_polyline(line, Color(UiKit.INK, 0.8), 9.0, true)
				draw_polyline(line, UiKit.ACCENT, 5.0, true)
		var d := _to_screen(nav.dest_x, nav.dest_z)
		UiIcons.draw(self, "pin", d + Vector2(0, -19), 44.0, UiKit.INK)
		UiIcons.draw(self, "pin", d + Vector2(0, -18), 40.0, UiKit.ACCENT_HI)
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
	# Airfields, quarries and circuits, each with its sign.
	for s: Dictionary in _sites:
		var at := _to_screen(s["x"], s["z"])
		if at.x < -50 or at.y < -20 or at.x > size.x + 50 or at.y > size.y + 20:
			continue
		var known: bool = acts != null and acts.discovered_site(s["key"])
		draw_circle(at, 15.0, Color(UiKit.INK, 0.9))
		draw_arc(at, 15.0, 0.0, TAU, 32, UiKit.ACCENT_HI if known else Color(0.75, 0.75, 0.75), 2.0, true)
		UiIcons.draw(self, SITE_ICONS[int(s["kind"])], at, 19.0, UiKit.ACCENT_HI if known else Color(0.85, 0.85, 0.85))
		if zoom <= 2:
			_label(at + Vector2(22.0, 5.0), String(s["name"]) + ("" if known else "  (not yet visited)"), ts, Color.WHITE if known else Color(0.85, 0.85, 0.85))
	if _aiming:
		_hover = _under(size * 0.5, 60.0)
		for a: float in [0.0, PI * 0.5, PI, PI * 1.5]:
			var v := Vector2(cos(a), sin(a))
			draw_line(size * 0.5 + v * 8.0, size * 0.5 + v * 22.0, UiKit.PLATE, 2.5)
	if not _hover.is_empty():
		var at := _to_screen(_hover["x"], _hover["z"])
		draw_arc(at, 16.0, 0.0, TAU, 32, UiKit.ACCENT, 3.0, true)
		_label(at + Vector2(22, -14), "Go to %s" % (_hover["name"] if _hover.has("key") or Navigator.is_place(int(_hover["type"])) else "this junction"), ts, UiKit.ACCENT)
	# The player.
	var me := _to_screen(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
	var f := -vehicle.global_transform.basis.z
	var dir := Vector2(f.x, f.z).normalized() if Vector2(f.x, f.z).length() > 0.01 else Vector2(0, -1)
	var side_v := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([me + dir * 15.0, me - dir * 9.0 + side_v * 9.0, me - dir * 4.0, me - dir * 9.0 - side_v * 9.0]), UiKit.ACCENT)
	draw_polyline(PackedVector2Array([me + dir * 15.0, me - dir * 9.0 + side_v * 9.0, me - dir * 4.0, me - dir * 9.0 - side_v * 9.0, me + dir * 15.0]), Color.WHITE, 2.0, true)
	_draw_frame()


## The title, the scale and north, over dark edges so they can be read on any land.
func _draw_frame() -> void:
	var clear := Color(UiKit.INK, 0.0)
	var dark := Color(UiKit.INK, 0.92)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, 190), Vector2(0, 190)]), PackedColorArray([dark, dark, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2(0, size.y - 150), Vector2(size.x, size.y - 150), size, Vector2(0, size.y)]), PackedColorArray([clear, clear, dark, dark]))
	var x := edge()
	var top := "MAP"
	var line := "Pick a place, a landmark or a junction to be guided there."
	if nav.planning:
		line = "Working out the way"
	elif nav.has_route:
		top = String(nav.dest_name).to_upper()
		line = "%s to go. The route is marked." % Activities.distance_text(nav.remaining)
	elif nav.failed != "":
		line = nav.failed
	UiKit.write(self, "wide", Vector2(x - 2.0, 36.0), top, UiKit.fs(40), UiKit.TEXT)
	UiKit.write(self, "body", Vector2(x, 40.0 + UiKit.px(50.0)), line, UiKit.fs(16), Color(UiKit.TEXT, 0.85))
	var metres := 100.0
	for step: float in [100.0, 250.0, 500.0, 1000.0, 2500.0, 5000.0, 10000.0, 25000.0]:
		metres = step
		if step / _mpp() > 90.0:
			break
	var mph: bool = Settings.v("drive/units") == "mph"
	var bar_len := metres / _mpp()
	var bar_at := Vector2(x, size.y - 40.0)
	draw_line(bar_at, bar_at + Vector2(bar_len, 0), UiKit.TEXT, 3.0)
	draw_line(bar_at + Vector2(1, -7), bar_at + Vector2(1, 0), UiKit.TEXT, 2.0)
	draw_line(bar_at + Vector2(bar_len - 1, -7), bar_at + Vector2(bar_len - 1, 0), UiKit.TEXT, 2.0)
	var text := ("%.2f mi" % (metres / 1609.344)) if mph else (("%s km" % str(snappedf(metres / 1000.0, 0.1))) if metres >= 1000.0 else "%d m" % int(metres))
	UiKit.write_mid(self, "strong", bar_at.x + bar_len + 12.0, bar_at.y - 3.0, text, UiKit.fs(14), UiKit.TEXT)
	var c := Vector2(size.x - x - 14.0, 58.0)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -20), c + Vector2(10, 8), c + Vector2(0, 2), c + Vector2(-10, 8)]), UiKit.ACCENT)
	UiKit.write_mid(self, "wide", c.x - 20.0, c.y + 24.0, "N", UiKit.fs(17), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	if _tex == null:
		UiKit.write_mid(self, "bold", 0.0, size.y * 0.5 + 60.0, "DRAWING THE MAP", UiKit.fs(16), UiKit.DIM, HORIZONTAL_ALIGNMENT_CENTER, size.x)
