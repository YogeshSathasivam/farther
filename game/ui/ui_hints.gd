class_name UiHints
extends Control
## The line along the bottom saying which button does what, for the device in use.
## Each hint can be clicked, so the mouse can do everything too.

var items: Array = [] # [[what, text], ...]
var align_right := false
var note := "" # small words at the other end
var note_colour := UiKit.FAINT
var _rects: Array = []
var _hover := -1


func _ready() -> void:
	custom_minimum_size.y = UiKit.px(30)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if UiNav.me != null:
		UiNav.me.device_changed.connect(queue_redraw)


func show_items(list: Array) -> void:
	items = list
	queue_redraw()


func _draw() -> void:
	_rects.clear()
	var g := UiKit.px(23.0)
	var fsize := UiKit.fs(14)
	var mid := size.y * 0.5
	var total := 0.0
	var widths: Array = []
	for it: Array in items:
		var w := UiKit.text_width("bold", it[1], fsize)
		widths.append(w)
		total += w + 35.0
		for part: String in String(it[0]).split(" "):
			total += UiNav.glyph_width(part, g) + 5.0
	var x := size.x - total + 30.0 if align_right else 0.0
	for i in items.size():
		var it: Array = items[i]
		var from := x
		for part: String in String(it[0]).split(" "):
			x += UiNav.draw_glyph(self, x, mid, part, g, Color(UiKit.TEXT, 0.92)) + 5.0
		x += 5.0
		UiKit.write_mid(self, "bold", x, mid, it[1], fsize, UiKit.ACCENT_HI if i == _hover else UiKit.TEXT)
		x += float(widths[i]) + 30.0
		_rects.append(Rect2(from - 6.0, 0.0, x - from - 16.0, size.y))
	if note != "":
		if align_right:
			UiKit.write_mid(self, "body", 0.0, mid, note, UiKit.fs(13), note_colour)
		else:
			UiKit.write_mid(self, "body", 0.0, mid, note, UiKit.fs(13), note_colour, HORIZONTAL_ALIGNMENT_RIGHT, size.x)


func _at(p: Vector2) -> int:
	for i in _rects.size():
		if (_rects[i] as Rect2).has_point(p):
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _at(event.position)
		if h != _hover:
			_hover = h
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover >= 0 else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var i := _at(event.position)
		if i >= 0:
			var what := String(items[i][0]).get_slice(" ", 0)
			if UiNav.ACTIONS.has(what):
				UiNav.press.call_deferred(UiNav.ACTIONS[what])
