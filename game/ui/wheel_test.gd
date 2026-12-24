class_name WheelTest
extends Control
## Wheel test screen: shows what the wheel is sending, walks through setting it
## up, tries the force feedback, and saves a report that can be sent back.

signal closed

const STEPS := [
	["steer", "Turn the wheel all the way left, then all the way right"],
	["throttle", "Press the accelerator all the way down, then let go"],
	["brake", "Press the brake all the way down, then let go"],
	["clutch", "Press the clutch all the way down, then let go"],
	["shift_up", "Pull the right paddle (shift up)"],
	["shift_down", "Pull the left paddle (shift down)"],
	["shifter", "Move the gear lever into 1st, then into reverse"],
	["force_right", "Hold the wheel lightly. It will push one way for a moment."],
	["force_feel", "The wheel will now shake gently, then spring to the centre."],
]

var step := -1
var results: Dictionary = {}
var log_lines: PackedStringArray = []

var _status: Label
var _instruction: Label
var _device: Label
var _draw_area: Control
var _buttons_row: HBoxContainer
var _step_buttons: HBoxContainer
var _baseline := PackedFloat32Array()
var _axis_min := PackedFloat32Array()
var _axis_max := PackedFloat32Array()
var _prev_buttons := PackedByteArray()
var _seen_buttons: Dictionary = {}
var _force_time := 0.0
var _force_value := 0.0
var _feel_time := 0.0
var _gear1 := -1
var _settle := 0.0


func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.04, 0.96)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	add_child(margin)
	var col := UiKit.vbox(12)
	margin.add_child(col)
	col.add_child(UiKit.title("Wheel test"))
	_device = UiKit.label("", true)
	col.add_child(_device)
	_instruction = UiKit.label("", false, 24)
	_instruction.add_theme_color_override("font_color", UiKit.ACCENT)
	col.add_child(_instruction)
	_step_buttons = UiKit.hbox(10)
	col.add_child(_step_buttons)
	_draw_area = Control.new()
	_draw_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_draw_area.draw.connect(_draw_live)
	col.add_child(_draw_area)
	_status = UiKit.label("", true, 15)
	col.add_child(_status)
	_buttons_row = UiKit.hbox(10)
	col.add_child(_buttons_row)
	_buttons_row.add_child(UiKit.button("Start guided setup", func() -> void: _begin_step(0)))
	_buttons_row.add_child(UiKit.button("Push right", func() -> void: _pulse(0.4)))
	_buttons_row.add_child(UiKit.button("Push left", func() -> void: _pulse(-0.4)))
	_buttons_row.add_child(UiKit.button("Reverse force direction", _toggle_invert))
	_buttons_row.add_child(UiKit.button("Use simulated wheel", _toggle_sim))
	_buttons_row.add_child(UiKit.button("Save report", _save_report))
	_buttons_row.add_child(UiKit.button("Back", _close))
	_refresh_device()
	Controls.wheel_changed.connect(_refresh_device)
	_instruction.text = "Check that the bars below follow your wheel and pedals, or start the guided setup."


func _close() -> void:
	Controls.stop_force()
	Settings.save()
	closed.emit()
	queue_free()


func _toggle_sim() -> void:
	var on := not Controls.wheel_is_simulated
	Settings.put("controls/simulated_wheel", on)
	Controls.use_simulated_wheel(on)


func _toggle_invert() -> void:
	Settings.put("wheel/ffb_invert", not Settings.v("wheel/ffb_invert"))
	_note("Force direction is now %s" % ("reversed" if Settings.v("wheel/ffb_invert") else "normal"))


func _note(text: String) -> void:
	log_lines.append(text)
	_status.text = text


func _refresh_device() -> void:
	if not Controls.has_wheel():
		_device.text = "No steering wheel found. Plug one in (on Windows, with Logitech G HUB running), or use the simulated wheel to try this screen."
		return
	var info := Controls.wheel_info
	var feats: PackedStringArray = []
	for f in ["constant", "damper", "friction", "spring", "gain"]:
		if info.get("ffb_" + f, false):
			feats.append(f)
	_device.text = "%s   (id %04x:%04x)   %d axes, %d buttons   Force feedback: %s" % [
		info.get("name", "?"), int(info.get("vendor", 0)), int(info.get("product", 0)), int(info.get("axes", 0)),
		int(info.get("buttons", 0)), ", ".join(feats) if info.get("ffb", false) else "not available",
	]
	var err := ""
	if Controls.wheel.has_method("get_error"):
		err = Controls.wheel.get_error()
	if err != "":
		_note(err)


func _pulse(value: float) -> void:
	_force_value = value
	_force_time = 0.8


func _begin_step(i: int) -> void:
	step = i
	for c in _step_buttons.get_children():
		c.queue_free()
	if i >= STEPS.size():
		step = -1
		Settings.put("wheel/tested", true)
		Settings.save()
		_instruction.text = "Setup finished. Save the report, then go back and drive."
		_note("Guided setup finished")
		return
	_instruction.text = "Step %d of %d: %s" % [i + 1, STEPS.size(), STEPS[i][1]]
	_settle = 0.4
	if Controls.has_wheel():
		_baseline = Controls.wheel.get_axes()
		_axis_min = _baseline.duplicate()
		_axis_max = _baseline.duplicate()
	var key: String = STEPS[i][0]
	if key in ["clutch", "shift_up", "shift_down", "shifter"]:
		_step_buttons.add_child(UiKit.button("I don't have this: skip", func() -> void:
			results[key] = "skipped"
			if key == "shifter":
				Settings.put("wheel/has_shifter", "no")
			_begin_step(step + 1)))
	if key == "force_right":
		_step_buttons.add_child(UiKit.button("Push now", func() -> void: _pulse(0.4)))
		_step_buttons.add_child(UiKit.button("It turned right (clockwise)", func() -> void: _force_answer("right")))
		_step_buttons.add_child(UiKit.button("It turned left", func() -> void: _force_answer("left")))
		_step_buttons.add_child(UiKit.button("It did not move", func() -> void: _force_answer("none")))
		_pulse(0.4)
	if key == "force_feel":
		_feel_time = 5.0
		_step_buttons.add_child(UiKit.button("I felt both", func() -> void: _feel_answer("both")))
		_step_buttons.add_child(UiKit.button("Only the shake", func() -> void: _feel_answer("shake only")))
		_step_buttons.add_child(UiKit.button("Only the centring", func() -> void: _feel_answer("centring only")))
		_step_buttons.add_child(UiKit.button("Nothing", func() -> void: _feel_answer("nothing")))
		_step_buttons.add_child(UiKit.button("Again", func() -> void: _feel_time = 5.0))


func _force_answer(answer: String) -> void:
	results["force_right"] = answer
	if answer == "left":
		Settings.put("wheel/ffb_invert", not Settings.v("wheel/ffb_invert"))
		_note("The force was backwards, so it has been reversed. Trying again.")
		_pulse(0.4)
		results["force_was_inverted"] = "yes"
		return
	if answer == "none":
		_note("No force. On Windows check that Logitech G HUB is running and the wheel's power supply is plugged in.")
	_begin_step(step + 1)


func _feel_answer(answer: String) -> void:
	results["force_feel"] = answer
	_begin_step(step + 1)


func _process(dt: float) -> void:
	_draw_area.queue_redraw()
	if not Controls.has_wheel():
		return
	var wheel := Controls.wheel
	var axes: PackedFloat32Array = wheel.get_axes()
	var buttons: PackedByteArray = wheel.get_buttons()

	# Force tests.
	if _force_time > 0.0:
		_force_time -= dt
		var f := _force_value if _force_time > 0.0 else 0.0
		wheel.ffb_set_spring(0.0, 0.0)
		wheel.ffb_set_force(-f if Settings.v("wheel/ffb_invert") else f)
	elif _feel_time > 0.0:
		_feel_time -= dt
		if _feel_time > 2.5:
			wheel.ffb_set_spring(0.0, 0.0)
			wheel.ffb_set_force(sin(_feel_time * 90.0) * 0.18)
		elif _feel_time > 0.0:
			wheel.ffb_set_force(0.0)
			wheel.ffb_set_spring(0.6, 0.0)
		else:
			wheel.ffb_set_force(0.0)
			wheel.ffb_set_spring(0.18, 0.0)
	elif step < 0 or STEPS[step][0] not in ["force_right", "force_feel"]:
		wheel.ffb_set_force(0.0)
		wheel.ffb_set_spring(0.18, 0.0)
		wheel.ffb_set_damper(0.2)

	for i in buttons.size():
		if buttons[i] == 1 and (i >= _prev_buttons.size() or _prev_buttons[i] == 0):
			_seen_buttons[i] = true
			_on_button(i)
	_prev_buttons = buttons

	if step < 0 or axes.size() != _axis_min.size():
		return
	_settle -= dt
	if _settle > 0.0:
		_baseline = axes
		_axis_min = axes.duplicate()
		_axis_max = axes.duplicate()
		return
	for i in axes.size():
		_axis_min[i] = minf(_axis_min[i], axes[i])
		_axis_max[i] = maxf(_axis_max[i], axes[i])
	var key: String = STEPS[step][0]
	if key == "steer":
		var a: int = Settings.v("wheel/steer_axis")
		# Find the axis that swept both ways.
		for i in axes.size():
			if _axis_min[i] < -0.85 and _axis_max[i] > 0.85:
				a = i
				Settings.put("wheel/steer_axis", i)
				results["steer"] = "axis %d, full travel seen" % i
				_note("Steering is axis %d" % i)
				_begin_step(step + 1)
				return
	elif key in ["throttle", "brake", "clutch"]:
		# The pedal is the axis that moved furthest and has come back to rest.
		var best := -1
		var best_move := 0.0
		for i in axes.size():
			if i == int(Settings.v("wheel/steer_axis")):
				continue
			var move := maxf(_axis_max[i] - _baseline[i], _baseline[i] - _axis_min[i])
			if move > best_move:
				best_move = move
				best = i
		if best >= 0 and best_move > 1.2 and absf(axes[best] - _baseline[best]) < 0.15:
			var invert := _baseline[best] > 0.0
			Settings.put("wheel/%s_axis" % key, best)
			Settings.put("wheel/%s_invert" % key, invert)
			results[key] = "axis %d, rests at %+.2f, travel %.2f" % [best, _baseline[best], best_move]
			_note("%s is axis %d" % [key.capitalize(), best])
			_begin_step(step + 1)


func _on_button(i: int) -> void:
	if step < 0:
		return
	var key: String = STEPS[step][0]
	if key == "shift_up" or key == "shift_down":
		Settings.put("wheel/btn_" + key, i)
		results[key] = "button %d" % i
		_note("%s is button %d" % ["Shift up" if key == "shift_up" else "Shift down", i])
		_begin_step(step + 1)
	elif key == "shifter":
		if _gear1 < 0:
			_gear1 = i
			_note("1st gear is button %d. Now move the lever into reverse." % i)
		elif i != _gear1:
			Settings.put("wheel/btn_gear_1", _gear1)
			Settings.put("wheel/btn_reverse", i)
			Settings.put("wheel/has_shifter", "yes")
			results["shifter"] = "1st = button %d, reverse = button %d" % [_gear1, i]
			_note("Shifter found: 1st is button %d, reverse is button %d" % [_gear1, i])
			_gear1 = -1
			_begin_step(step + 1)


func _draw_live() -> void:
	var c := _draw_area
	var font := ThemeDB.fallback_font
	var w := c.size.x
	if not Controls.has_wheel():
		return
	var axes: PackedFloat32Array = Controls.wheel.get_axes()
	var buttons: PackedByteArray = Controls.wheel.get_buttons()
	# Steering bar with the angle.
	var bar := Rect2(0, 30, w, 26)
	c.draw_rect(bar, Color(1, 1, 1, 0.08))
	var s := clampf(Controls.wheel_angle_deg / (float(Settings.v("wheel/range")) * 0.5), -1.0, 1.0)
	if Controls.wheel_is_simulated:
		s = clampf(Controls.wheel_angle_deg / 450.0, -1.0, 1.0)
	c.draw_rect(Rect2(w * 0.5, 30, w * 0.5 * s, 26).abs(), UiKit.ACCENT)
	c.draw_rect(Rect2(w * 0.5 - 1, 24, 2, 38), Color.WHITE)
	c.draw_string(font, Vector2(0, 20), "Steering  %+.0f degrees" % Controls.wheel_angle_deg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.TEXT)
	# Pedals as the game reads them.
	var names := ["Accelerator", "Brake", "Clutch"]
	var values := [Controls.throttle, Controls.brake, Controls.clutch]
	var colours := [Color(0.3, 0.9, 0.4), Color(0.95, 0.3, 0.25), Color(0.4, 0.6, 1.0)]
	for i in 3:
		var y := 84.0 + i * 34.0
		c.draw_string(font, Vector2(0, y + 16), names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.TEXT)
		c.draw_rect(Rect2(130, y, w * 0.4, 20), Color(1, 1, 1, 0.08))
		c.draw_rect(Rect2(130, y, w * 0.4 * values[i], 20), colours[i])
		c.draw_string(font, Vector2(140 + w * 0.4, y + 16), "%d%%" % int(values[i] * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.DIM)
	# Raw axes, so a wrong assignment is easy to spot.
	var x0 := w * 0.4 + 240.0
	c.draw_string(font, Vector2(x0, 100), "Raw axes", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.DIM)
	for i in axes.size():
		var y := 110.0 + i * 24.0
		c.draw_string(font, Vector2(x0, y + 14), "%d" % i, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.DIM)
		c.draw_rect(Rect2(x0 + 24, y, 220, 14), Color(1, 1, 1, 0.08))
		c.draw_rect(Rect2(x0 + 24 + 110, y, 110 * axes[i], 14).abs(), Color(1, 1, 1, 0.6))
		c.draw_string(font, Vector2(x0 + 254, y + 13), "%+.2f" % axes[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.DIM)
	# Buttons.
	var by := 210.0
	c.draw_string(font, Vector2(0, by), "Buttons (lit while held, outlined once seen)", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.DIM)
	for i in buttons.size():
		var r := Rect2(Vector2((i % 16) * 46.0, by + 12 + (i / 16) * 46.0), Vector2(40, 40))
		c.draw_rect(r, UiKit.ACCENT if buttons[i] == 1 else Color(1, 1, 1, 0.08))
		if _seen_buttons.has(i):
			c.draw_rect(r, UiKit.GOOD, false, 2.0)
		c.draw_string(font, r.position + Vector2(0, 26), str(i), HORIZONTAL_ALIGNMENT_CENTER, 40, 15, Color.BLACK if buttons[i] == 1 else UiKit.TEXT)
	var gy := by + 12 + ((buttons.size() - 1) / 16 + 1) * 46.0 + 26.0
	var gear := "neutral"
	if Controls.shifter_gear > 0:
		gear = str(Controls.shifter_gear)
	elif Controls.shifter_gear < 0:
		gear = "reverse"
	c.draw_string(font, Vector2(0, gy), "Gear lever: %s      Control level: %s      Force direction: %s" % [
		gear, Controls.level_name(), "reversed" if Settings.v("wheel/ffb_invert") else "normal"], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.TEXT)


func report_text() -> String:
	var lines: PackedStringArray = []
	lines.append("Farther wheel report")
	lines.append("Game version: %s" % ProjectSettings.get_setting("application/config/version"))
	lines.append("System: %s %s" % [OS.get_name(), OS.get_version()])
	lines.append("Graphics: %s" % RenderingServer.get_video_adapter_name())
	if Controls.has_wheel():
		var info := Controls.wheel_info
		lines.append("Wheel: %s" % info.get("name", "?"))
		lines.append("Id: %04x:%04x" % [int(info.get("vendor", 0)), int(info.get("product", 0))])
		lines.append("Axes: %d  Buttons: %d  Hats: %d" % [int(info.get("axes", 0)), int(info.get("buttons", 0)), int(info.get("hats", 0))])
		for f in ["ffb", "ffb_constant", "ffb_damper", "ffb_friction", "ffb_spring", "ffb_gain"]:
			lines.append("%s: %s" % [f, "yes" if info.get(f, false) else "no"])
		if Controls.wheel.has_method("get_error") and Controls.wheel.get_error() != "":
			lines.append("Last error: %s" % Controls.wheel.get_error())
		var axes: PackedFloat32Array = Controls.wheel.get_axes()
		var parts: PackedStringArray = []
		for a in axes:
			parts.append("%+.2f" % a)
		lines.append("Axes at rest now: %s" % ", ".join(parts))
		lines.append("Force commands sent: %d" % Controls.wheel.get_ffb_writes())
	else:
		lines.append("Wheel: none found")
	var seen: PackedStringArray = []
	var ids := _seen_buttons.keys()
	ids.sort()
	for i: int in ids:
		seen.append(str(i))
	lines.append("Buttons seen pressed: %s" % ", ".join(seen))
	lines.append("")
	lines.append("Guided setup results:")
	for s: Array in STEPS:
		lines.append("  %s: %s" % [s[0], results.get(s[0], "not done")])
	if results.has("force_was_inverted"):
		lines.append("  force direction had to be reversed: yes")
	lines.append("")
	lines.append("Settings in use:")
	for key: String in Settings.DEFAULTS:
		if key.begins_with("wheel/"):
			lines.append("  %s = %s" % [key, str(Settings.v(key))])
	lines.append("")
	lines.append("Notes:")
	for l in log_lines:
		lines.append("  " + l)
	return "\n".join(lines) + "\n"


func _save_report() -> void:
	var text := report_text()
	var paths: PackedStringArray = []
	var docs := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	var targets := ["user://wheel_report.txt"]
	if docs != "":
		targets.append(docs.path_join("Farther-wheel-report.txt"))
	for t: String in targets:
		var f := FileAccess.open(t, FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
			paths.append(ProjectSettings.globalize_path(t))
	DisplayServer.clipboard_set(text)
	if paths.is_empty():
		_note("Could not write the report file, but it has been copied: paste it anywhere.")
	else:
		_note("Report saved to %s and copied, ready to paste." % paths[paths.size() - 1])
