class_name PauseMenu
extends UiScreen
## Shown over a drive when the game is paused: what to do next, how the trip is going,
## and the buttons for driving.

signal resume
signal wheel_test
signal settings
signal photo
signal map
signal to_menu
signal quit

const CONTROLS := [["throttle", "Accelerate"], ["brake", "Brake, reverse"], ["steer_left", "Steer left"], ["steer_right", "Steer right"], ["handbrake", "Handbrake"], ["camera", "Change view"], ["reset", "Back on the road"], ["lights", "Headlights"], ["full_beam", "Full beam"],
	["horn", "Horn"], ["autodrive", "Autodrive"], ["autodrive_mode", "Autodrive mode"], ["use", "Job, accept"], ["map", "Map"], ["activities", "Things to do"], ["photo", "Photo mode"], ["next_vehicle", "Next vehicle"], ["music", "Music"],
	["indicator_left", "Indicate left"], ["indicator_right", "Indicate right"], ["wipers", "Wipers"]]

var trip_lines: PackedStringArray = []
var trip: Dictionary = {} # distance, time, top speed as text
var place := ""
var _list: VBoxContainer
var _side := Control.new()
var _last := 0


func _backdrop() -> void:
	add_child(UiKit.frost(0.58))
	add_child(UiKit.shade(Color(UiKit.INK, 0.75), Color(UiKit.INK, 0.0), Vector2(0, 0), Vector2(0.55, 0)))


func _build() -> void:
	_slide = Vector2(-26, 0)
	var t := UiKit.title("PAUSED", 56)
	t.position = Vector2(-3, 20)
	content.add_child(t)
	var sub := UiKit.caps(place, 15, UiKit.ACCENT_HI)
	sub.position = Vector2(0, 0)
	content.add_child(sub)
	_list = UiKit.vbox(4)
	content.add_child(_list)
	var first: UiButton
	for it: Array in [["Resume", func() -> void: resume.emit()], ["Map", func() -> void: map.emit()], ["Photo mode", func() -> void: photo.emit()], ["Settings", func() -> void: settings.emit()], ["Wheel test", func() -> void: wheel_test.emit()], ["Main menu", func() -> void: to_menu.emit()], ["Quit", func() -> void: quit.emit()]]:
		if it[0] in ["Map", "Photo mode"] and trip.is_empty():
			continue
		var b := UiKit.button(it[0], it[1], 380)
		b.add_theme_font_size_override("font_size", UiKit.fs(21))
		_list.add_child(b)
		b.focus_entered.connect(func() -> void: _last = b.get_index())
		if first == null:
			first = b
	_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side.draw.connect(_draw_side)
	content.add_child(_side)
	if UiNav.me != null:
		UiNav.me.device_changed.connect(_side.queue_redraw)
	hints.show_items([["accept", "SELECT"], ["back", "RESUME"]])
	first.grab_focus.call_deferred()


func _place() -> void:
	if _list == null:
		return
	_list.position = Vector2(0, 20.0 + UiKit.px(110.0))
	var x := maxf(content.size.x * 0.44, 470.0)
	_side.position = Vector2(x, 0)
	_side.size = Vector2(content.size.x - x, content.size.y)


func _draw_side() -> void:
	var w := _side.size.x
	var y := 24.0
	if not trip.is_empty():
		UiKit.write(_side, "bold", Vector2(0, y), "THIS DRIVE", UiKit.fs(14), UiKit.ACCENT_HI)
		y += UiKit.px(30.0)
		var cell := w / 4.0
		var i := 0
		for name: String in trip:
			var x := i * cell
			_side.draw_rect(Rect2(x, y, cell - 10.0, UiKit.px(86.0)), Color(UiKit.INK, 0.62))
			_side.draw_rect(Rect2(x, y, cell - 10.0, 2.0), Color(1, 1, 1, 0.25))
			UiKit.write_units(_side, x + 14.0, y + UiKit.px(34.0), trip[name], UiKit.fs(26), UiKit.TEXT)
			UiKit.write_mid(_side, "body", x + 14.0, y + UiKit.px(66.0), name, UiKit.fs(13), UiKit.DIM)
			i += 1
		y += UiKit.px(86.0) + 26.0
		for k in range(3, trip_lines.size()):
			UiKit.write(_side, "body", Vector2(0, y), trip_lines[k], UiKit.fs(15), UiKit.DIM)
			y += UiKit.px(24.0)
		y += 20.0
	UiKit.write(_side, "bold", Vector2(0, y), "CONTROLS", UiKit.fs(14), UiKit.ACCENT_HI)
	y += UiKit.px(32.0)
	var list: Array = []
	if UiNav.device == "pad":
		list = [["RT", "Accelerate"], ["LT", "Brake, reverse"], ["L", "Steer"], ["A", "Handbrake"], ["B", "Gear up"], ["X", "Gear down"], ["Y", "Change view"], ["R", "Look round"], ["↑", "Headlights"], ["↓", "Autodrive"], ["→", "Map"], ["←", "Job, low range"], ["BACK", "Back on the road"], ["START", "Pause"]]
	else:
		for c: Array in CONTROLS:
			if Controls.KEYS.has(c[0]):
				list.append([Controls.key_text(c[0]).get_slice(" or ", 0), c[1]])
	var cols := 2 if w < 760.0 else 3
	var rows := int(ceil(list.size() / float(cols)))
	for i in list.size():
		var x := (i / rows) * w / cols
		var at := y + (i % rows) * UiKit.px(33.0) + 12.0
		var g := UiNav.draw_glyph(_side, x, at, "key:" + String(list[i][0]), UiKit.px(24.0), Color(UiKit.TEXT, 0.9))
		UiKit.write_mid(_side, "body", x + maxf(g, UiKit.px(46.0)) + 12.0, at, list[i][1], UiKit.fs(15), UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, w / cols - maxf(g, 46.0) - 20.0)


## Called when a screen opened from here has closed.
func come_back() -> void:
	if _list != null and not leaving:
		var at := clampi(_last, 0, _list.get_child_count() - 1)
		(_list.get_child(at) as Control).grab_focus.call_deferred()


func back() -> void:
	UiKit.sound("back")
	resume.emit()


func close() -> void:
	vanish()
