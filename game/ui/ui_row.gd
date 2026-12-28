class_name UiRow
extends Control
## One line of a menu: a name on the left and its value on the right, changed with left
## and right. Kinds: "choice", "range", "action", "key" (a control to rebind) and "text".

signal changed
signal focused(row: UiRow)

var kind := "choice"
var title := ""
var about := ""
var getter: Callable
var setter: Callable
var resetter: Callable # puts the value back as it was made
var choices: Array = [] # [[value, name], ...]
var swatches: Array = [] # a Color for each choice, when the choice is a colour
var lo := 0.0
var hi := 1.0
var step := 0.05
var show: Callable # value -> text, for ranges
var action_text := "" # words on the right of an action
var max_length := 8
var numbers_only := false
var tag: Callable # returns a small word beside the value, such as "shared"
var value_from := 0.52 # where the value column starts, as a share of the width
var tall := 46.0
var big := "" # the main thing of a page: large letters, and these words under them
var plain := false # the words of an action in ordinary letters, for distances and the like

var editing := false
var _text := ""
var _glow := 0.0
var _hover_way := 0
var _dragging := false
var _nudge := 0.0


static func choice(name: String, about_text: String, get_it: Callable, set_it: Callable, list: Array) -> UiRow:
	var r := UiRow.new()
	r.title = name
	r.about = about_text
	r.getter = get_it
	r.setter = set_it
	r.choices = list
	return r


## A choice bound to a setting.
static func setting(name: String, key: String, list: Array, about_text: String = "") -> UiRow:
	var r := choice(name, about_text, func() -> Variant: return Settings.base(key), func(v: Variant) -> void: Settings.put_base(key, v), list)
	r.resetter = func() -> void: Settings.put_base(key, Settings.DEFAULTS[key])
	return r


static func toggle(name: String, key: String, about_text: String = "") -> UiRow:
	return setting(name, key, [[false, "Off"], [true, "On"]], about_text)


static func span(name: String, about_text: String, get_it: Callable, set_it: Callable, from: float, to: float, by: float, text_of: Callable) -> UiRow:
	var r := UiRow.new()
	r.kind = "range"
	r.title = name
	r.about = about_text
	r.getter = get_it
	r.setter = set_it
	r.lo = from
	r.hi = to
	r.step = by
	r.show = text_of
	return r


## A slider bound to a setting. format is for printf, after multiplying by factor.
static func slider(name: String, key: String, from: float, to: float, by: float, about_text: String = "", format: String = "%.0f%%", factor: float = 100.0) -> UiRow:
	var r := span(name, about_text, func() -> Variant: return float(Settings.base(key)), func(v: float) -> void:
		Settings.put_base(key, int(round(v)) if Settings.DEFAULTS[key] is int else v), from, to, by, func(v: float) -> String: return format % (v * factor))
	r.resetter = func() -> void: Settings.put_base(key, Settings.DEFAULTS[key])
	return r


static func action(name: String, about_text: String, words: String, on_press: Callable) -> UiRow:
	var r := UiRow.new()
	r.kind = "action"
	r.title = name
	r.about = about_text
	r.action_text = words
	r.setter = on_press
	return r


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size.y = UiKit.px(tall)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = false
	mouse_entered.connect(func() -> void:
		if not editing and UiNav.mouse_leads():
			grab_focus())
	mouse_exited.connect(func() -> void:
		_hover_way = 0
		queue_redraw())
	focus_entered.connect(func() -> void:
		UiKit.sound("move")
		focused.emit(self)
		set_process(true))
	focus_exited.connect(func() -> void:
		if editing:
			_finish(true)
		set_process(true))
	set_process(false)


func _process(dt: float) -> void:
	var want := 1.0 if has_focus() else 0.0
	_glow = move_toward(_glow, want, dt * 10.0)
	_nudge = move_toward(_nudge, 0.0, dt * 5.0)
	queue_redraw()
	if _glow == want and _nudge == 0.0 and not editing:
		set_process(false)


func index() -> int:
	var now: Variant = getter.call()
	for i in choices.size():
		var v: Variant = choices[i][0]
		if typeof(v) == typeof(now) or (typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(now) in [TYPE_INT, TYPE_FLOAT]):
			if v == now or (v is float and is_equal_approx(v, now)):
				return i
	return -1


func value_text() -> String:
	match kind:
		"choice":
			var i := index()
			return String(choices[i][1]) if i >= 0 else str(getter.call())
		"range":
			return show.call(float(getter.call()))
		"text":
			return _text if editing else str(getter.call())
		"key":
			return "Press a key" if editing else String(getter.call())
	return action_text


func change(by: int) -> void:
	match kind:
		"choice":
			if choices.is_empty():
				return
			var i := index()
			var next := posmod(i + by, choices.size()) if choices.size() == 2 else clampi(i + by, 0, choices.size() - 1)
			if next == i:
				return
			setter.call(choices[next][0])
		"range":
			var was := float(getter.call())
			var now := clampf(snappedf(was + by * step, step), lo, hi)
			if is_equal_approx(was, now):
				return
			setter.call(now)
		_:
			return
	_after_change()


func _after_change() -> void:
	_nudge = 1.0
	UiKit.sound("move")
	set_process(true)
	queue_redraw()
	changed.emit()


func reset() -> void:
	if resetter.is_valid():
		resetter.call()
		_after_change()


func _press() -> void:
	match kind:
		"choice":
			var i := index()
			setter.call(choices[posmod(i + 1, choices.size())][0])
			_after_change()
		"action":
			UiKit.sound("select")
			setter.call()
		"key":
			editing = true
			UiKit.sound("select")
			set_process(true)
		"text":
			editing = true
			_text = str(getter.call())
			UiKit.sound("select")
			set_process(true)


func _finish(keep: bool) -> void:
	editing = false
	if kind == "text" and keep:
		setter.call(_text.strip_edges())
		changed.emit()
	set_process(true)


## Typing and key capture come before anything else on the screen.
func _input(event: InputEvent) -> void:
	if not editing:
		return
	if kind == "key":
		if event is InputEventKey and event.pressed and not event.echo:
			get_viewport().set_input_as_handled()
			editing = false
			if event.physical_keycode != KEY_ESCAPE:
				setter.call(int(event.physical_keycode))
				UiKit.sound("select")
			changed.emit()
			set_process(true)
		elif event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_finish(false)
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
		match event.keycode:
			KEY_ENTER, KEY_KP_ENTER, KEY_TAB:
				_finish(true)
			KEY_ESCAPE:
				_finish(false)
			KEY_BACKSPACE:
				_text = _text.left(-1)
			_:
				if event.unicode >= 32 and _text.length() < max_length:
					var c := char(event.unicode).to_upper()
					if "0123456789".contains(c) or (not numbers_only and "ABCDEFGHIJKLMNOPQRSTUVWXYZ -".contains(c)):
						_text += c
		UiKit.sound("move")
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventAction:
		# On a gamepad: up and down change the last letter, right adds one, left takes one away.
		var set_of := "0123456789" if numbers_only else "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -"
		get_viewport().set_input_as_handled()
		if UiNav.hit(event, "ui_accept"):
			_finish(true)
		elif UiNav.hit(event, "ui_cancel"):
			_finish(false)
		elif UiNav.hit(event, "ui_right") and _text.length() < max_length:
			_text += set_of[0]
		elif UiNav.hit(event, "ui_left"):
			_text = _text.left(-1)
		elif (UiNav.hit(event, "ui_up") or UiNav.hit(event, "ui_down")) and _text != "":
			var at := set_of.find(_text.right(1))
			_text = _text.left(-1) + set_of[posmod(at + (1 if event.is_action("ui_up") else -1), set_of.length())]


func _gui_input(event: InputEvent) -> void:
	if editing:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			accept_event()
			if kind == "range" and _bar().grow(14.0).has_point(event.position):
				_dragging = true
				_drag_to(event.position.x)
			elif _way_at(event.position) != 0:
				change(_way_at(event.position))
			else:
				_press()
		else:
			_dragging = false
	elif event is InputEventMouseMotion:
		if _dragging:
			_drag_to(event.position.x)
		var w := _way_at(event.position)
		if w != _hover_way:
			_hover_way = w
			queue_redraw()
	elif UiNav.hit(event, "ui_left") and kind in ["choice", "range"]:
		accept_event()
		change(-1)
	elif UiNav.hit(event, "ui_right") and kind in ["choice", "range"]:
		accept_event()
		change(1)
	elif event.is_action_pressed("ui_accept"):
		accept_event()
		_press()
	elif event.is_action_pressed("menu_x") and resetter.is_valid():
		accept_event()
		reset()


func _drag_to(x: float) -> void:
	var b := _bar()
	var v := clampf(snappedf(lerpf(lo, hi, clampf((x - b.position.x) / b.size.x, 0.0, 1.0)), step), lo, hi)
	if not is_equal_approx(v, float(getter.call())):
		setter.call(v)
		set_process(true)
		queue_redraw()
		changed.emit()


func _value_box() -> Rect2:
	var x := size.x * value_from
	return Rect2(x, 0.0, size.x - x - 18.0, size.y)


func _bar() -> Rect2:
	var v := _value_box()
	var words := UiKit.px(92.0)
	return Rect2(v.position.x + 6.0, size.y * 0.5 - 3.0, maxf(v.size.x - words - 6.0, 30.0), 6.0)


func _way_at(p: Vector2) -> int:
	if kind != "choice":
		return 0
	var v := _value_box()
	if p.x > v.position.x - 10.0 and p.x < v.position.x + 44.0:
		return -1
	if p.x > v.end.x - 44.0:
		return 1
	return 0


func _draw() -> void:
	var ink := UiKit.TEXT.lerp(UiKit.INK, _glow)
	var soft := Color(ink, 0.7)
	var mid := size.y * 0.5
	draw_rect(Rect2(0, 0, size.x, size.y - 2.0), Color(0.5, 0.52, 0.55, 0.10).lerp(UiKit.PLATE, _glow))
	draw_rect(Rect2(0, 0, 4.0, size.y - 2.0), Color(UiKit.ACCENT, _glow))
	var fsize := UiKit.fs(16)
	mid -= 1.0
	if big != "":
		var s := UiKit.fs(25)
		while s > 12 and UiKit.text_width("wide", title, s) > size.x * 0.7:
			s -= 1
		UiKit.write_mid(self, "wide", 20.0, size.y * 0.36, title, s, ink)
		UiKit.write_mid(self, "body", 20.0, size.y * 0.70, big, UiKit.fs(15), Color(ink, 0.8), HORIZONTAL_ALIGNMENT_LEFT, size.x - 40.0)
		UiKit.write_mid(self, "bold", 20.0, size.y * 0.36, value_text(), UiKit.fs(18), ink, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 40.0)
		return
	UiKit.write_mid(self, "strong", 20.0, mid, UiKit.fitted("strong", title, fsize, size.x * value_from - 34.0), fsize, ink)
	var v := _value_box()
	if kind == "range":
		var b := _bar()
		var f := clampf((float(getter.call()) - lo) / maxf(hi - lo, 0.0001), 0.0, 1.0)
		draw_rect(b, Color(ink, 0.2))
		if lo < 0.0 and hi > 0.0:
			var zero := -lo / (hi - lo)
			draw_rect(Rect2(b.position.x + b.size.x * minf(f, zero), b.position.y, b.size.x * absf(f - zero), b.size.y), UiKit.ACCENT)
		else:
			draw_rect(Rect2(b.position, Vector2(b.size.x * f, b.size.y)), UiKit.ACCENT)
		draw_rect(Rect2(b.position.x + b.size.x * f - 3.0, b.position.y - 6.0, 6.0, b.size.y + 12.0), ink)
		UiKit.write_mid(self, "strong", b.end.x, mid, value_text(), fsize, ink, HORIZONTAL_ALIGNMENT_RIGHT, v.end.x - b.end.x)
	elif kind == "choice":
		var i := index()
		var left := Color(ink, 0.25 if i <= 0 and choices.size() > 2 else (1.0 if _hover_way < 0 else 0.75))
		var right := Color(ink, 0.25 if i >= choices.size() - 1 and choices.size() > 2 else (1.0 if _hover_way > 0 else 0.75))
		if choices.size() > 1:
			UiKit.draw_chevron(self, Vector2(v.position.x + 14.0 - (_nudge * 3.0 if _hover_way < 0 else 0.0), mid), -1.0, 11.0, left)
			UiKit.draw_chevron(self, Vector2(v.end.x - 8.0, mid), 1.0, 11.0, right)
		if not swatches.is_empty() and i >= 0:
			var c: Color = swatches[i]
			draw_rect(Rect2(v.position.x + 40.0, mid - 9.0, 34.0, 18.0), c)
			draw_rect(Rect2(v.position.x + 40.0, mid - 9.0, 34.0, 18.0), Color(ink, 0.5), false, 1.0)
		UiKit.write_mid(self, "bold", v.position.x + 34.0, mid, value_text(), fsize, ink, HORIZONTAL_ALIGNMENT_CENTER, v.size.x - 60.0)
		# One small mark for each choice, so it is plain how many there are.
		var n := choices.size()
		if n > 2 and n <= 12 and _glow > 0.01:
			var w := 12.0
			var x0 := v.position.x + v.size.x * 0.5 - n * w * 0.5
			for k in n:
				draw_rect(Rect2(x0 + k * w, size.y - 7.0, w - 3.0, 2.0), Color(UiKit.ACCENT if k == i else UiKit.INK, _glow * (1.0 if k == i else 0.25)))
	else:
		var words := value_text()
		if kind == "text" and editing:
			words += "|" if fmod(Time.get_ticks_msec() / 1000.0, 0.9) < 0.5 else " "
		var col := UiKit.ACCENT.darkened(0.2) if editing else ink
		UiKit.write_mid(self, "strong" if plain else "bold", v.position.x, mid, words, fsize, col, HORIZONTAL_ALIGNMENT_RIGHT, v.size.x)
	if tag.is_valid():
		var t: String = tag.call()
		if t != "":
			UiKit.write_mid(self, "body", v.position.x - 170.0, mid, t, UiKit.fs(13), soft, HORIZONTAL_ALIGNMENT_RIGHT, 150.0)
