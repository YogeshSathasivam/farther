class_name WheelTest
extends UiScreen
## Wheel test screen: shows what the wheel is sending, walks through setting it
## up, tries the force feedback, and saves a report that can be sent back.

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
	["half_turn", "Turn the wheel until it is upside down, exactly half a turn, hold it there and press any button on it"],
	["range", "Press the button you want for the high and low gears of a lorry"],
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


func _backdrop() -> void:
	add_child(UiKit.frost(0.86))


func _build() -> void:
	if UiNav.me != null:
		UiNav.me.wheel_navigates = false # here the wheel is being tested, not steering the menu
	var col := UiKit.vbox(10)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_child(col)
	col.add_child(UiKit.title("WHEEL TEST", 40))
	_device = UiKit.label("", true, 15)
	col.add_child(_device)
	_instruction = UiKit.label("", false, 23)
	_instruction.add_theme_font_override("font", UiKit.font("strong"))
	_instruction.add_theme_color_override("font_color", UiKit.ACCENT_HI)
	col.add_child(_instruction)
	_step_buttons = UiKit.hbox(8)
	col.add_child(_step_buttons)
	_draw_area = Control.new()
	_draw_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_draw_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_area.draw.connect(_draw_live)
	col.add_child(_draw_area)
	_status = UiKit.label("", true, 15)
	col.add_child(_status)
	_buttons_row = UiKit.hbox(8)
	col.add_child(_buttons_row)
	var first := UiKit.button("Guided set-up", func() -> void: _begin_step(0))
	_buttons_row.add_child(first)
	_buttons_row.add_child(UiKit.button("Push right", func() -> void: _pulse(0.4)))
	_buttons_row.add_child(UiKit.button("Push left", func() -> void: _pulse(-0.4)))
	_buttons_row.add_child(UiKit.button("Reverse force", _toggle_invert))
	_buttons_row.add_child(UiKit.button("Pretend wheel", _toggle_sim))
	_buttons_row.add_child(UiKit.button("Save report", _save_report))
	_buttons_row.add_child(UiKit.button("Back", _close))
	hints.show_items([["accept", "SELECT"], ["back", "BACK"]])
	_refresh_device()
	Controls.wheel_changed.connect(_refresh_device)
	_instruction.text = "Check that everything below follows your wheel and pedals, or start the guided set-up."
	first.grab_focus.call_deferred()


func _close() -> void:
	back()


func close() -> void:
	Controls.stop_force()
	if UiNav.me != null:
		UiNav.me.wheel_navigates = true
	super.close()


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
		_device.text = "No steering wheel found. Plug one in (on Windows, with Logitech G HUB running), or choose Pretend wheel to try this screen."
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
	if i < STEPS.size() and STEPS[i][0] == "half_turn" and Controls.sets_range():
		results["half_turn"] = "not needed, the wheel says %.0f degrees" % Controls.wheel_range()
		i += 1
	step = i
	for c in _step_buttons.get_children():
		c.queue_free()
	if i >= STEPS.size():
		step = -1
		Settings.put("wheel/tested", true)
		Settings.save()
		_instruction.text = "Set-up finished. Save the report, then go back and drive."
		_note("Guided set-up finished")
		return
	_instruction.text = "Step %d of %d: %s" % [i + 1, STEPS.size(), STEPS[i][1]]
	_settle = 0.4
	if Controls.has_wheel():
		_baseline = Controls.wheel.get_axes()
		_axis_min = _baseline.duplicate()
		_axis_max = _baseline.duplicate()
	var key: String = STEPS[i][0]
	if key in ["clutch", "shift_up", "shift_down", "shifter", "half_turn", "range"]:
		_step_buttons.add_child(UiKit.button("Leave it as it is" if key in ["half_turn", "range"] else "I don't have this: skip", func() -> void:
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
	if leaving:
		return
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
	elif step >= 0 and STEPS[step][0] == "half_turn":
		wheel.ffb_set_force(0.0)
		wheel.ffb_set_spring(0.0, 0.0) # nothing pulls it away while it is held upside down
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
	elif key == "half_turn":
		var found := Controls.range_at_half_turn()
		if found > 0.0:
			Settings.put("wheel/range", int(found))
			results[key] = "%.0f degrees from stop to stop" % found
			_note("Your wheel turns %.0f° from stop to stop" % found)
			_begin_step(step + 1)
		else:
			_note("That did not work. Turn it exactly half a turn from the middle, or leave it and set the figure in Settings, Wheel.")
	elif key == "range":
		Settings.put("wheel/btn_range", i)
		results[key] = "button %d" % i
		_note("High and low gears are on button %d" % i)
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


## The wheel, the pedals, the gear lever, the raw axes and the buttons, as the game reads them.
func _draw_live() -> void:
	var c := _draw_area
	if not Controls.has_wheel():
		UiIcons.draw(c, "wheel", Vector2(c.size.x * 0.5, c.size.y * 0.5), minf(180.0, c.size.y * 0.7), Color(1, 1, 1, 0.12))
		return
	var axes: PackedFloat32Array = Controls.wheel.get_axes()
	var buttons: PackedByteArray = Controls.wheel.get_buttons()
	var h := c.size.y
	var r := clampf(h * 0.36, 60.0, 150.0)
	var mid := Vector2(r + 10.0, h * 0.44)
	# The wheel itself, turned as the real one is.
	var turn := deg_to_rad(Controls.wheel_angle_deg)
	c.draw_arc(mid, r, 0.0, TAU, 96, Color(1, 1, 1, 0.14), 16.0, true)
	c.draw_arc(mid, r, turn - PI * 0.5 - 0.12, turn - PI * 0.5 + 0.12, 12, UiKit.ACCENT, 16.0, true)
	for a: float in [0.0, PI * 0.5, PI]:
		var v := Vector2(cos(a + turn), sin(a + turn))
		c.draw_line(mid + v * 22.0, mid + v * (r - 8.0), Color(1, 1, 1, 0.5), 9.0, true)
	c.draw_circle(mid, 25.0, Color(0.5, 0.52, 0.55, 0.5), true, -1.0, true)
	UiKit.write_mid(c, "num", mid.x - r, mid.y + r + 34.0, "%+.0f°" % Controls.wheel_angle_deg, UiKit.fs(24), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	# Pedals, standing up like the real ones.
	var names := ["Clutch", "Brake", "Accelerator"]
	var values := [Controls.clutch, Controls.brake, Controls.throttle]
	var safe: bool = Settings.v("ui/colour_safe")
	var colours := [Color(0.8, 0.8, 0.85), Color(1.0, 0.6, 0.1) if safe else UiKit.BAD, Color(0.35, 0.65, 1.0) if safe else UiKit.GOOD]
	var px := mid.x + r + 60.0
	var ph := h * 0.66
	for i in 3:
		var box := Rect2(px + i * 96.0, 10.0, 54.0, ph)
		c.draw_rect(box, Color(1, 1, 1, 0.08))
		var part := ph * float(values[i])
		c.draw_rect(Rect2(box.position.x, box.end.y - part, box.size.x, part), colours[i])
		UiKit.write_mid(c, "num", box.position.x - 20.0, box.end.y + 20.0, "%d%%" % int(float(values[i]) * 100.0), UiKit.fs(17), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 94.0)
		UiKit.write_mid(c, "body", box.position.x - 20.0, box.end.y + 44.0, names[i], UiKit.fs(13), UiKit.DIM, HORIZONTAL_ALIGNMENT_CENTER, 94.0)
	# Raw axes, so a wrong assignment is easy to spot.
	var x0 := px + 330.0
	UiKit.write_mid(c, "bold", x0, 10.0, "RAW AXES", UiKit.fs(13), UiKit.ACCENT_HI)
	for i in axes.size():
		var y := 30.0 + i * 25.0
		UiKit.write_mid(c, "strong", x0, y + 8.0, str(i), UiKit.fs(13), UiKit.DIM)
		c.draw_rect(Rect2(x0 + 24, y, 200, 14), Color(1, 1, 1, 0.08))
		c.draw_rect(Rect2(x0 + 124, y, 100 * axes[i], 14).abs(), Color(UiKit.TEXT, 0.75))
		UiKit.write_mid(c, "strong", x0 + 236, y + 8.0, "%+.2f" % axes[i], UiKit.fs(13), UiKit.DIM)
	var gear := "Neutral"
	if Controls.shifter_gear > 0:
		gear = str(Controls.shifter_gear)
	elif Controls.shifter_gear < 0:
		gear = "Reverse"
	var fy := 52.0 + axes.size() * 25.0
	for l: Array in [["Gear lever", gear], ["Driving with", Controls.level_name()], ["Force direction", "Reversed" if Settings.v("wheel/ffb_invert") else "Normal"]]:
		UiKit.write_mid(c, "body", x0, fy, l[0], UiKit.fs(14), UiKit.DIM)
		UiKit.write_mid(c, "strong", x0 + 130.0, fy, l[1], UiKit.fs(14), UiKit.TEXT)
		fy += 25.0
	# Buttons: lit while held, marked once seen.
	var bx := x0 + 330.0
	var per := maxi(4, int((c.size.x - bx) / 46.0))
	UiKit.write_mid(c, "bold", bx, 10.0, "BUTTONS", UiKit.fs(13), UiKit.ACCENT_HI)
	for i in buttons.size():
		var b := Rect2(bx + (i % per) * 46.0, 30.0 + (i / per) * 46.0, 40.0, 40.0)
		c.draw_rect(b, UiKit.PLATE if buttons[i] == 1 else Color(1, 1, 1, 0.08))
		if _seen_buttons.has(i):
			c.draw_rect(Rect2(b.position.x, b.end.y - 4.0, 40.0, 4.0), UiKit.ACCENT)
		UiKit.write_mid(c, "bold", b.position.x, b.get_center().y, str(i), UiKit.fs(14), UiKit.INK if buttons[i] == 1 else UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 40.0)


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
