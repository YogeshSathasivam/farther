class_name UiTabs
extends Control
## A line of page names over the horizon; the sun sits under the open page.

signal picked(i: int)

var names: Array = []
var current := 0
var _rects: Array = []
var _hover := -1
var _line := UiHorizon.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = UiKit.px(58)
	add_child(_line)
	resized.connect(_measure)
	if UiNav.me != null:
		UiNav.me.device_changed.connect(queue_redraw)
	_measure()


func pick(i: int, quiet: bool = false) -> void:
	i = posmod(i, names.size())
	if i == current and not quiet:
		return
	current = i
	if not quiet:
		UiKit.sound("select")
		picked.emit(i)
	_measure()


## Lays the names out over the width there is, closer together when there are many.
func _measure() -> void:
	_rects.clear()
	var fsize := _font_size()
	var total := 0.0
	for n: String in names:
		total += UiKit.text_width("bold", n, fsize)
	var room := size.x - 2.0 * UiKit.px(44.0)
	var gap := clampf((room - total) / maxf(names.size() - 1, 1), 12.0, 46.0)
	var x := UiKit.px(44.0)
	for n: String in names:
		var w := UiKit.text_width("bold", n, fsize)
		_rects.append(Rect2(x, 0.0, w, size.y - 20.0))
		x += w + gap
	_line.position = Vector2(-2000.0, size.y - 30.0)
	_line.size = Vector2(size.x + 4000.0, 40.0)
	if current < _rects.size():
		_line.go((_rects[current] as Rect2).get_center().x + 2000.0, false)
	queue_redraw()


func _font_size() -> int:
	var s := UiKit.fs(16)
	var total := 0.0
	for n: String in names:
		total += UiKit.text_width("bold", n, s)
	var room := size.x - 2.0 * UiKit.px(44.0) - 12.0 * names.size()
	return int(s * clampf(room / maxf(total, 1.0), 0.6, 1.0))


func _draw() -> void:
	var fsize := _font_size()
	var mid := (size.y - 20.0) * 0.5
	for i in _rects.size():
		var r: Rect2 = _rects[i]
		var c := Color.WHITE if i == current else (UiKit.ACCENT_HI if i == _hover else Color(UiKit.TEXT, 0.6))
		UiKit.write_mid(self, "bold", r.position.x, mid, names[i], fsize, c)
	if _rects.is_empty():
		return
	var g := UiKit.px(24.0)
	UiNav.draw_glyph(self, 0.0, mid, "page_left", g, Color(UiKit.TEXT, 0.85))
	UiNav.draw_glyph(self, (_rects[-1] as Rect2).end.x + 18.0, mid, "page_right", g, Color(UiKit.TEXT, 0.85))


func _gui_input(event: InputEvent) -> void:
	var at := -1
	if event is InputEventMouse:
		for i in _rects.size():
			if (_rects[i] as Rect2).grow_individual(10, 0, 10, 10).has_point(event.position):
				at = i
	if event is InputEventMouseMotion and at != _hover:
		_hover = at
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover >= 0 else Control.CURSOR_ARROW
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and at >= 0:
		pick(at)
