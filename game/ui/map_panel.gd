class_name MapPanel
extends Control
## The list beside the map: kinds of place along the top, a line to type a name in, and what was found,
## nearest first. Works with the mouse, keys, a gamepad and a wheel.

signal picked(item: Dictionary)
signal kind_changed
signal typed
signal pushed(points: Vector2) # two fingers moved over it; whoever has it says whether that is meant for it

const KINDS := [ # name, icon, words over the list
	["places", "pin", "TOWNS AND VILLAGES"], ["jobs", "box", "WORK"], ["fuel", "fuel", "FUEL AND CHARGING"], ["parking", "parking", "PARKING"],
	["depot", "truck", "DEPOTS"], ["station", "train", "STATIONS AND STOPS"], ["landmark", "star", "SIGHTS AND TRACKS"], ["find", "search", "STILL TO FIND"]]

var kind := 0
var items: Array[Dictionary] = []
var chosen := 0
var active := false: # the keys and the stick move in the list and not over the map
	set(value):
		active = value
		queue_redraw()
var note := "" # what to say when there is nothing in it
var field := LineEdit.new()
var _scroll := 0.0
var _to := 0.0
var _pointer := Vector2.INF
var _hover := -1
var _hover_kind := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	field.placeholder_text = "Find a place or a street"
	field.focus_mode = Control.FOCUS_CLICK
	field.clear_button_enabled = true
	field.add_theme_font_override("font", UiKit.font("body"))
	field.add_theme_font_size_override("font_size", UiKit.fs(16))
	field.text_changed.connect(func(_t: String) -> void: typed.emit())
	add_child(field)
	resized.connect(_place)
	mouse_exited.connect(func() -> void:
		_pointer = Vector2.INF
		_hover = -1
		_hover_kind = -1
		queue_redraw())
	_place()


func typing() -> bool:
	return field.has_focus()


func _chip() -> float:
	return size.x / KINDS.size()


func _row() -> float:
	return UiKit.px(50.0)


func _top() -> float:
	return _chip() + UiKit.px(96.0)


func _place() -> void:
	field.position = Vector2(14.0, _chip() + 12.0)
	field.size = Vector2(size.x - 28.0, UiKit.px(38.0))


func show_items(list: Array[Dictionary], keep: bool = false) -> void:
	var was: Dictionary = items[chosen] if keep and chosen < items.size() else {}
	items = list
	if keep and not was.is_empty() and (active or chosen > 0):
		# More may have come in before it; the choice stays on what was chosen.
		for i in items.size():
			if items[i]["name"] == was["name"] and items[i]["x"] == was["x"] and items[i]["z"] == was["z"]:
				_to = maxf(_to + (i - chosen) * _row(), 0.0)
				_scroll = maxf(_scroll + (i - chosen) * _row(), 0.0)
				chosen = i
				break
	if not keep:
		chosen = 0
		_to = 0.0
		_scroll = 0.0
	chosen = clampi(chosen, 0, maxi(items.size() - 1, 0))
	queue_redraw()


func choose_kind(i: int) -> void:
	kind = posmod(i, KINDS.size())
	field.text = ""
	UiKit.sound("move")
	kind_changed.emit()


func move(by: int) -> void:
	if items.is_empty():
		return
	chosen = clampi(chosen + by, 0, items.size() - 1)
	UiKit.sound("move")
	var room := size.y - _top() - 8.0
	_to = clampf(_to, (chosen + 1) * _row() - room, chosen * _row())
	queue_redraw()


func pick() -> void:
	if chosen < items.size():
		UiKit.sound("select")
		picked.emit(items[chosen])


## Two fingers moved it: it goes just as far, at once.
func push(points: float) -> void:
	_scroll = clampf(_scroll + points, 0.0, _end())
	_to = _scroll
	_point_at()
	queue_redraw()


## How far the list can be scrolled.
func _end() -> float:
	return maxf(items.size() * _row() - (size.y - _top() - 8.0), 0.0)


## What is under the pointer, which changes too when the list moves below it.
func _point_at() -> void:
	if _pointer == Vector2.INF:
		return
	_hover_kind = int(_pointer.x / _chip()) if _pointer.y < _chip() else -1
	_hover = int((_pointer.y - _top() + _scroll) / _row()) if _pointer.y > _top() else -1


func _process(dt: float) -> void:
	_to = clampf(_to, 0.0, _end())
	if absf(_to - _scroll) > 0.3:
		_scroll = lerpf(_scroll, _to, 1.0 - exp(-dt * 16.0))
		_point_at()
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_pointer = event.position
		_point_at()
		queue_redraw()
	elif event is InputEventPanGesture:
		if not MapMotion.is_echo(event):
			pushed.emit(MapMotion.points_of(event, get_viewport().get_final_transform().get_scale().x))
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_to -= _row() * 1.5 * MapMotion.clicks_of(event)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_to += _row() * 1.5 * MapMotion.clicks_of(event)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if _hover_kind >= 0:
				choose_kind(mini(_hover_kind, KINDS.size() - 1))
			elif _hover >= 0 and _hover < items.size():
				chosen = _hover
				pick()
	accept_event()


func _draw() -> void:
	draw_style_box(NavFace.plate(Color(UiKit.INK, 0.9), 12.0), Rect2(Vector2.ZERO, size))
	var chip := _chip()
	for i in KINDS.size():
		var c := Vector2(chip * (i + 0.5), chip * 0.5)
		var on := i == kind and field.text == ""
		if on or i == _hover_kind:
			draw_style_box(NavFace.plate(UiKit.PLATE if on else Color(1, 1, 1, 0.12), 8.0), Rect2(c - Vector2.ONE * (chip * 0.5 - 4.0), Vector2.ONE * (chip - 8.0)))
		UiIcons.draw(self, KINDS[i][1], c, chip * 0.44, UiKit.INK if on else UiKit.TEXT)
	var top := _top()
	var head := "FOUND" if field.text != "" else String(KINDS[kind][2])
	UiKit.write_mid(self, "bold", 18.0, top - UiKit.px(18.0), head, UiKit.fs(14), UiKit.ACCENT_HI)
	if items.is_empty():
		draw_multiline_string(UiKit.font("body"), Vector2(18.0, top + UiKit.px(24.0)), note, HORIZONTAL_ALIGNMENT_LEFT, size.x - 36.0, UiKit.fs(15), 5, UiKit.DIM)
		return
	var row := _row()
	for i in range(maxi(int(_scroll / row), 0), items.size()):
		var y := top + i * row - _scroll
		if y > size.y:
			break
		_draw_row(i, y, row)


func _draw_row(i: int, y: float, row: float) -> void:
	var top := _top()
	var fade := clampf((y + row * 0.35 - top) / (row * 0.35), 0.0, 1.0)
	if fade <= 0.0:
		return
	var it := items[i]
	var on := active and i == chosen
	if on or i == _hover:
		draw_style_box(NavFace.plate(Color(UiKit.PLATE, fade) if on else Color(1, 1, 1, 0.1 * fade), 8.0), Rect2(8.0, y + 2.0, size.x - 16.0, row - 4.0))
	var ink := Color(UiKit.INK if on else UiKit.TEXT, fade)
	var mid := y + row * 0.5
	MapLabels.draw_sign(self, Vector2(32.0, mid), row * 0.27, it["icon"], it["colour"], fade)
	var far := Activities.distance_text(float(it["dist"]))
	var w := UiKit.text_width("strong", far, UiKit.fs(14))
	var room := size.x - 58.0 - w - 32.0
	UiKit.write_mid(self, "strong", 56.0, mid - row * 0.16, it["name"], UiKit.fs(16), ink, HORIZONTAL_ALIGNMENT_LEFT, room)
	UiKit.write_mid(self, "body", 56.0, mid + row * 0.22, it["line"], UiKit.fs(13), Color(ink, ink.a * 0.68), HORIZONTAL_ALIGNMENT_LEFT, room)
	UiKit.write_mid(self, "strong", size.x - w - 20.0, mid, far, UiKit.fs(14), ink)
