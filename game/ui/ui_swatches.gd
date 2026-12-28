class_name UiSwatches
extends Control
## Colours to choose from, as squares of paint. Every one can be seen before it is chosen.

signal changed
signal focused

const PER_LINE := 9

var title := ""
var choices: Array = [] # [[value, name, Color], ...]; a colour with r < 0 means as built
var getter: Callable
var setter: Callable
var _glow := 0.0
var _hover := -1


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resized.connect(_fit)
	_fit()
	focus_entered.connect(func() -> void:
		UiKit.sound("move")
		focused.emit()
		set_process(true))
	focus_exited.connect(func() -> void: set_process(true))
	mouse_exited.connect(func() -> void:
		_hover = -1
		queue_redraw())


func _head() -> float:
	return UiKit.px(40.0)


func _cell() -> float:
	return (size.x - 32.0) / PER_LINE


func _fit() -> void:
	custom_minimum_size.y = _head() + ceilf(choices.size() / float(PER_LINE)) * _cell() + 14.0


func index() -> int:
	for i in choices.size():
		if choices[i][0] == getter.call():
			return i
	return 0


func pick(i: int) -> void:
	if i < 0 or i >= choices.size() or i == index():
		return
	setter.call(choices[i][0])
	UiKit.sound("move")
	queue_redraw()
	changed.emit()


func _process(dt: float) -> void:
	var want := 1.0 if has_focus() else 0.0
	_glow = move_toward(_glow, want, dt * 10.0)
	queue_redraw()
	if _glow == want:
		set_process(false)


func _at(p: Vector2) -> int:
	var c := Vector2i(((p - Vector2(16.0, _head())) / _cell()).floor())
	if c.x < 0 or c.x >= PER_LINE or c.y < 0:
		return -1
	var i := c.y * PER_LINE + c.x
	return i if i < choices.size() else -1


func _gui_input(event: InputEvent) -> void:
	var i := index()
	if event is InputEventMouseMotion:
		_hover = _at(event.position)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover >= 0 else Control.CURSOR_ARROW
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		grab_focus()
		pick(_at(event.position))
	elif UiNav.hit(event, "ui_left"):
		accept_event()
		pick(posmod(i - 1, choices.size()))
	elif UiNav.hit(event, "ui_right"):
		accept_event()
		pick(posmod(i + 1, choices.size()))
	elif UiNav.hit(event, "ui_down") and i + PER_LINE < choices.size():
		accept_event()
		pick(i + PER_LINE)
	elif UiNav.hit(event, "ui_up") and i >= PER_LINE:
		accept_event()
		pick(i - PER_LINE)
	elif event.is_action_pressed("menu_x"):
		accept_event()
		pick(0)


func _draw() -> void:
	var ink := UiKit.TEXT.lerp(UiKit.INK, _glow)
	draw_rect(Rect2(0, 0, size.x, size.y - 2.0), Color(0.5, 0.52, 0.55, 0.10).lerp(UiKit.PLATE, _glow))
	draw_rect(Rect2(0, 0, 4.0, size.y - 2.0), Color(UiKit.ACCENT, _glow))
	var i := index()
	var fsize := UiKit.fs(16)
	UiKit.write_mid(self, "strong", 20.0, _head() * 0.5 + 1.0, title, fsize, ink)
	UiKit.write_mid(self, "bold", 20.0, _head() * 0.5 + 1.0, String(choices[_hover if _hover >= 0 else i][1]), fsize, Color(ink, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 40.0)
	var cell := _cell()
	for k in choices.size():
		var box := Rect2(16.0 + (k % PER_LINE) * cell + 3.0, _head() + (k / PER_LINE) * cell + 3.0, cell - 6.0, cell - 6.0)
		var c: Color = choices[k][2]
		if c.r < 0.0:
			draw_rect(box, Color(0.3, 0.31, 0.33))
			draw_line(box.position + Vector2(3, box.size.y - 3), box.position + Vector2(box.size.x - 3, 3), UiKit.TEXT, 2.0, true)
		else:
			# Paints are stored as light, screens want them brighter; the slant is a sheen.
			var on := c.linear_to_srgb()
			draw_rect(box, on)
			draw_colored_polygon(PackedVector2Array([box.position, box.position + Vector2(box.size.x, 0), box.position + Vector2(0, box.size.y)]), Color(1, 1, 1, 0.13))
		draw_rect(box, Color(ink, 0.3), false, 1.0)
		if k == i:
			draw_rect(box.grow(2.0), ink if _glow > 0.5 else UiKit.PLATE, false, 3.0)
			draw_rect(Rect2(box.position.x, box.end.y + 1.0, box.size.x, 4.0), UiKit.ACCENT)
		elif k == _hover:
			draw_rect(box.grow(1.0), Color(ink, 0.7), false, 2.0)
