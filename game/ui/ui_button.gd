class_name UiButton
extends Button
## A button that turns into a light plate with dark words when it is chosen, and is
## chosen by pointing at it as well as with keys or a gamepad.

var _glow := 0.0
var _plate := StyleBoxFlat.new()


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_plate.content_margin_left = 20
	_plate.content_margin_right = 20
	_plate.content_margin_top = 10
	_plate.content_margin_bottom = 10
	_plate.border_width_left = 4
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		add_theme_stylebox_override(state, _plate)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_paint()
	set_process(false)
	mouse_entered.connect(func() -> void:
		if not disabled and UiNav.mouse_leads() and focus_mode != Control.FOCUS_NONE:
			grab_focus())
	focus_entered.connect(func() -> void:
		UiKit.sound("move")
		set_process(true))
	focus_exited.connect(func() -> void: set_process(true))


func _paint() -> void:
	_plate.bg_color = Color(0.5, 0.52, 0.55, 0.16).lerp(UiKit.PLATE, _glow)
	_plate.border_color = Color(1, 1, 1, 0.12).lerp(UiKit.ACCENT, _glow)
	var c := UiKit.TEXT.lerp(UiKit.INK, _glow)
	for n: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		add_theme_color_override(n, c)


func _process(dt: float) -> void:
	var want := 1.0 if has_focus() else 0.0
	_glow = move_toward(_glow, want, dt * 9.0)
	_paint()
	if _glow == want:
		set_process(false)
