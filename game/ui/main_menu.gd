class_name MainMenu
extends Control
## Title screen.

signal drive(opts: Dictionary)
signal wheel_test
signal settings
signal setup
signal quit

var _col: VBoxContainer


func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Dark on the left where the words are, clear on the right where the vehicle stands.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.025, 0.03, 0.82))
	grad.set_color(1, Color(0.02, 0.025, 0.03, 0.0))
	grad.set_offset(1, 0.62)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 256
	gt.height = 4
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	margin.add_theme_constant_override("margin_left", 80)
	margin.add_theme_constant_override("margin_top", 90)
	margin.add_theme_constant_override("margin_bottom", 60)
	add_child(margin)
	_col = UiKit.vbox(10)
	_col.custom_minimum_size.x = 360
	margin.add_child(_col)
	var t := UiKit.title("FARTHER", 72)
	_col.add_child(t)
	_col.add_child(UiKit.label("An endless road, yours to drive.", true, 20))
	var gap := Control.new()
	gap.custom_minimum_size.y = 28
	_col.add_child(gap)
	var first := UiKit.button("Drive", func() -> void: setup.emit(), 360)
	_col.add_child(first)
	_col.add_child(UiKit.button("Proving ground", func() -> void: drive.emit({"scene": "track"}), 360))
	_col.add_child(UiKit.button("Settings", func() -> void: settings.emit(), 360))
	_col.add_child(UiKit.button("Wheel test", func() -> void: wheel_test.emit(), 360))
	_col.add_child(UiKit.button("Quit", func() -> void: quit.emit(), 360))
	var foot := UiKit.label("", true, 14)
	foot.name = "Foot"
	_col.add_child(foot)
	first.grab_focus.call_deferred()


func _process(_dt: float) -> void:
	var foot: Label = _col.get_node("Foot")
	var text := "Controls: %s" % Controls.level_name()
	if Controls.has_wheel():
		text += "  (%s)" % Controls.wheel_name
	foot.text = text + "     v%s" % ProjectSettings.get_setting("application/config/version")
