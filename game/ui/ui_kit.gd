class_name UiKit
extends RefCounted
## Shared look for menus: one theme and helpers to build rows of controls.

const ACCENT := Color(1.0, 0.72, 0.2)
const TEXT := Color(0.93, 0.94, 0.95)
const DIM := Color(0.93, 0.94, 0.95, 0.62)
const PANEL := Color(0.055, 0.065, 0.075, 0.9)
const GOOD := Color(0.35, 0.85, 0.45)
const BAD := Color(0.95, 0.35, 0.3)

static var _theme: Theme
static var _theme_scale := 0.0


## A text size after the player's text scale.
static func fs(size: int) -> int:
	return int(round(size * float(Settings.v("ui/text_scale"))))


static func _flat(colour: Color, radius: int = 6, margin: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = colour
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin + 6
	sb.content_margin_right = margin + 6
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


static func theme() -> Theme:
	var want := float(Settings.v("ui/text_scale"))
	if _theme != null and is_equal_approx(_theme_scale, want):
		return _theme
	_theme_scale = want
	var t := Theme.new()
	t.default_font_size = fs(18)
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("normal", "Button", _flat(Color(1, 1, 1, 0.07)))
	t.set_stylebox("hover", "Button", _flat(Color(1, 1, 1, 0.16)))
	t.set_stylebox("pressed", "Button", _flat(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.5)))
	t.set_stylebox("disabled", "Button", _flat(Color(1, 1, 1, 0.03)))
	var focus := _flat(Color(1, 1, 1, 0.12))
	focus.border_color = ACCENT
	focus.set_border_width_all(2)
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.3))
	t.set_stylebox("panel", "PanelContainer", _flat(PANEL, 10, 22))
	t.set_stylebox("normal", "OptionButton", _flat(Color(1, 1, 1, 0.07)))
	t.set_stylebox("hover", "OptionButton", _flat(Color(1, 1, 1, 0.16)))
	t.set_stylebox("pressed", "OptionButton", _flat(Color(1, 1, 1, 0.16)))
	t.set_stylebox("focus", "OptionButton", focus)
	t.set_stylebox("panel", "PopupMenu", _flat(Color(0.09, 0.1, 0.115, 0.98), 6, 6))
	t.set_stylebox("hover", "PopupMenu", _flat(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.35), 4, 2))
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.14)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := track.duplicate()
	fill.bg_color = ACCENT
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var tab_on := _flat(Color(1, 1, 1, 0.14), 6, 8)
	var tab_off := _flat(Color(1, 1, 1, 0.0), 6, 8)
	t.set_stylebox("tab_selected", "TabBar", tab_on)
	t.set_stylebox("tab_unselected", "TabBar", tab_off)
	t.set_stylebox("tab_hovered", "TabBar", _flat(Color(1, 1, 1, 0.08), 6, 8))
	t.set_stylebox("tab_focus", "TabBar", focus)
	t.set_color("font_selected_color", "TabBar", Color.WHITE)
	t.set_color("font_unselected_color", "TabBar", DIM)
	_theme = t
	return t


static func title(text: String, size: int = 34) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs(size))
	return l


static func label(text: String, dim: bool = false, size: int = 18) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs(size))
	if dim:
		l.add_theme_color_override("font_color", DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, on_press: Callable, min_width: float = 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	if min_width > 0.0:
		b.custom_minimum_size.x = min_width
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


static func panel(content: Control, min_size: Vector2 = Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	p.add_child(content)
	return p


static func vbox(gap: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func hbox(gap: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h


## A labelled row with a control on the right and an optional hint under the name.
static func row(name: String, control: Control, hint: String = "") -> Control:
	var h := hbox(16)
	var left := vbox(2)
	left.custom_minimum_size.x = 330
	left.add_child(label(name))
	if hint != "":
		left.add_child(label(hint, true, 14))
	h.add_child(left)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(control)
	return h


## A slider bound to a setting, with the value shown beside it.
static func slider(key: String, lo: float, hi: float, step: float, format: String = "%.0f%%", scale: float = 100.0) -> Control:
	return slider_fn(func() -> float: return float(Settings.base(key)), func(v: float) -> void:
		var typed: Variant = int(v) if Settings.DEFAULTS[key] is int else v
		Settings.put_base(key, typed), lo, hi, step, format, scale)


## A slider that reads and writes through the functions given.
static func slider_fn(getter: Callable, setter: Callable, lo: float, hi: float, step: float, format: String = "%.0f%%", scale: float = 100.0) -> Control:
	var h := hbox(12)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(getter.call())
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(240, 24)
	var show := func(v: float) -> String:
		if format == "clock":
			return "%02d:%02d" % [int(v), int(round(fposmod(v, 1.0) * 60.0))]
		return format % (v * scale)
	var value := label(show.call(s.value), true, 16)
	value.custom_minimum_size.x = 84
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	s.value_changed.connect(func(v: float) -> void:
		setter.call(v)
		value.text = show.call(v))
	h.add_child(s)
	h.add_child(value)
	return h


## A drop-down bound to a setting. choices is [[value, label], ...].
static func choice(key: String, choices: Array) -> OptionButton:
	return choice_fn(func() -> Variant: return Settings.base(key), func(v: Variant) -> void: Settings.put_base(key, v), choices)


static func choice_fn(getter: Callable, setter: Callable, choices: Array) -> OptionButton:
	var o := OptionButton.new()
	var current: Variant = getter.call()
	for i in choices.size():
		o.add_item(choices[i][1])
		var same_kind: bool = typeof(choices[i][0]) == typeof(current) or (typeof(choices[i][0]) in [TYPE_INT, TYPE_FLOAT] and typeof(current) in [TYPE_INT, TYPE_FLOAT])
		if same_kind and choices[i][0] == current:
			o.select(i)
	o.item_selected.connect(func(i: int) -> void: setter.call(choices[i][0]))
	return o


## An on/off switch bound to a setting.
static func toggle(key: String) -> OptionButton:
	return choice(key, [[true, "On"], [false, "Off"]])
