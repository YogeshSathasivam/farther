class_name UiStrip
extends Control
## A line of choices that are all in view at once: small chips with icons, or pictures.
## Left and right move along it, and what is under the light is what is chosen.

signal changed

var title := ""
var choices: Array = [] # [[value, name, icon or Texture2D], ...]
var getter: Callable
var setter: Callable
var photos := false
var tall := 52.0
var _glow := 0.0
var _hover := -1
var _at := -1.0 # where the light is, sliding between choices


static func make(name: String, list: Array, get_it: Callable, set_it: Callable) -> UiStrip:
	var s := UiStrip.new()
	s.title = name
	s.choices = list
	s.getter = get_it
	s.setter = set_it
	return s


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size.y = UiKit.px(tall)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_entered.connect(func() -> void:
		UiKit.sound("move")
		set_process(true))
	focus_exited.connect(func() -> void: set_process(true))
	mouse_exited.connect(func() -> void:
		_hover = -1
		queue_redraw())
	_at = float(index())


func index() -> int:
	var now: Variant = getter.call()
	for i in choices.size():
		if choices[i][0] == now:
			return i
	return 0


func pick(i: int) -> void:
	i = clampi(i, 0, choices.size() - 1)
	if i == index():
		return
	setter.call(choices[i][0])
	UiKit.sound("move")
	set_process(true)
	changed.emit()


func _process(dt: float) -> void:
	var want := 1.0 if has_focus() else 0.0
	var i := float(index())
	_glow = move_toward(_glow, want, dt * 8.0)
	_at = lerpf(_at, i, 1.0 - exp(-dt * 20.0))
	if absf(_at - i) < 0.004:
		_at = i
	queue_redraw()
	if _glow == want and _at == i:
		set_process(false)


func _left() -> float:
	return 0.0 if title == "" else UiKit.px(132.0)


func _cell() -> float:
	return (size.x - _left()) / maxf(choices.size(), 1.0)


func _index_at(p: Vector2) -> int:
	if p.x < _left():
		return -1
	return clampi(int((p.x - _left()) / _cell()), 0, choices.size() - 1)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _index_at(event.position)
		if h != _hover:
			_hover = h
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover >= 0 else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		grab_focus()
		if _index_at(event.position) >= 0:
			pick(_index_at(event.position))
	elif UiNav.hit(event, "ui_left"):
		accept_event()
		pick(index() - 1)
	elif UiNav.hit(event, "ui_right"):
		accept_event()
		pick(index() + 1)


func _draw() -> void:
	var x0 := _left()
	var cell := _cell()
	var mid := size.y * 0.5
	var fsize := UiKit.fs(15)
	if title != "":
		draw_rect(Rect2(0, 4, 3.0, size.y - 8.0), Color(UiKit.ACCENT, _glow))
		UiKit.write_mid(self, "bold", 14.0, mid, title, UiKit.fs(14), UiKit.TEXT if _glow > 0.5 else UiKit.DIM)
	if photos:
		_draw_photos(cell)
		return
	draw_rect(Rect2(x0, 0, size.x - x0, size.y), Color(UiKit.INK, 0.62))
	var lit := Rect2(x0 + _at * cell, 0, cell, size.y)
	draw_rect(lit, Color(1, 1, 1, 0.2).lerp(UiKit.PLATE, _glow))
	draw_rect(Rect2(lit.position.x, size.y - 4.0, cell, 4.0), UiKit.ACCENT)
	for i in choices.size():
		var near := clampf(1.0 - absf(_at - i), 0.0, 1.0)
		var ink := Color(UiKit.TEXT, 0.95 if i == _hover else 0.78).lerp(UiKit.TEXT.lerp(UiKit.INK, _glow), near)
		var name: String = choices[i][1]
		var icon: String = choices[i][2] if choices[i].size() > 2 else ""
		var g := UiKit.px(24.0) if icon != "" else 0.0
		var fs := fsize
		while fs > 9 and UiKit.text_width("strong", name, fs) + g + 18.0 > cell:
			fs -= 1
		var w := UiKit.text_width("strong", name, fs)
		var x := x0 + i * cell + (cell - w - g - (8.0 if g > 0.0 else 0.0)) * 0.5
		if g > 0.0:
			UiIcons.draw(self, icon, Vector2(x + g * 0.5, mid - 1.0), g, ink)
			x += g + 8.0
		UiKit.write_mid(self, "strong", x, mid - 1.0, name, fs, ink)


func _draw_photos(cell: float) -> void:
	var foot := UiKit.px(28.0)
	for i in choices.size():
		var near := clampf(1.0 - absf(_at - i), 0.0, 1.0)
		var e := near * near * (3.0 - 2.0 * near)
		var box := Rect2(i * cell + 4.0, 10.0 * (1.0 - e), cell - 8.0, size.y - 10.0)
		draw_rect(box, UiKit.INK)
		var top := Rect2(box.position, Vector2(box.size.x, box.size.y - foot))
		UiPictures.cover(self, UiPictures.small(choices[i][2]), top, Color(0.6, 0.6, 0.62).lerp(Color.WHITE, maxf(e, 0.55 if i == _hover else 0.0)), 1.0 + 0.08 * e)
		var base := Rect2(Vector2(box.position.x, top.end.y), Vector2(box.size.x, foot))
		draw_rect(base, Color(UiKit.INK, 1.0).lerp(UiKit.PLATE, e * lerpf(0.0, 1.0, _glow)))
		var name: String = choices[i][1]
		var fs := UiKit.fs(13)
		while fs > 8 and UiKit.text_width("bold", name, fs) > box.size.x - 12.0:
			fs -= 1
		UiKit.write_mid(self, "bold", box.position.x, base.get_center().y, name, fs, UiKit.TEXT.lerp(UiKit.INK, e * _glow), HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
		if e > 0.0:
			draw_rect(box.grow(1.0), Color(UiKit.PLATE if _glow > 0.5 else UiKit.ACCENT, e), false, 3.0)
