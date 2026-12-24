class_name UiDay
extends Control
## The time of day as a strip of sky from midnight to midnight, with the sun on it.

signal changed

const SKY := [
	[0.0, Color(0.02, 0.03, 0.08)], [4.5, Color(0.04, 0.06, 0.15)], [6.0, Color(0.55, 0.28, 0.22)], [7.2, Color(0.93, 0.62, 0.36)], [9.0, Color(0.45, 0.66, 0.85)],
	[13.0, Color(0.32, 0.6, 0.9)], [17.0, Color(0.5, 0.66, 0.82)], [18.6, Color(0.97, 0.58, 0.27)], [19.8, Color(0.5, 0.2, 0.26)], [21.0, Color(0.06, 0.07, 0.17)], [24.0, Color(0.02, 0.03, 0.08)]]

var title := "TIME"
var tall := 52.0
var _glow := 0.0
var _drag := false


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size.y = UiKit.px(tall)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_entered.connect(func() -> void:
		UiKit.sound("move")
		set_process(true))
	focus_exited.connect(func() -> void: set_process(true))


static func sky_at(hours: float) -> Color:
	for i in range(1, SKY.size()):
		if hours <= float(SKY[i][0]):
			var a: Array = SKY[i - 1]
			return (a[1] as Color).lerp(SKY[i][1], (hours - float(a[0])) / (float(SKY[i][0]) - float(a[0])))
	return SKY[0][1]


func hours() -> float:
	return float(Settings.base("world/time"))


func _set_hours(h: float) -> void:
	h = snappedf(h, 0.25)
	h = fposmod(h, 24.0)
	if is_equal_approx(h, hours()):
		return
	Settings.put_base("world/time", h)
	queue_redraw()
	changed.emit()


func _process(dt: float) -> void:
	var want := 1.0 if has_focus() else 0.0
	_glow = move_toward(_glow, want, dt * 8.0)
	queue_redraw()
	if _glow == want:
		set_process(false)


func _strip() -> Rect2:
	var x := UiKit.px(132.0)
	return Rect2(x, 0, size.x - x, size.y)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_drag = event.pressed
		if event.pressed:
			grab_focus()
	if _drag and event is InputEventMouse:
		var r := _strip()
		_set_hours(clampf((event.position.x - r.position.x) / r.size.x, 0.0, 0.9896) * 24.0)
	if UiNav.hit(event, "ui_left") or UiNav.hit(event, "ui_right"):
		accept_event()
		UiKit.sound("move")
		_set_hours(hours() + (0.5 if event.is_action("ui_right") else -0.5))


func _draw() -> void:
	var r := _strip()
	var mid := size.y * 0.5
	draw_rect(Rect2(0, 4, 3.0, size.y - 8.0), Color(UiKit.ACCENT, _glow))
	UiKit.write_mid(self, "bold", 14.0, mid, title, UiKit.fs(14), UiKit.TEXT if _glow > 0.5 else UiKit.DIM)
	for i in range(1, SKY.size()):
		var a: Color = SKY[i - 1][1]
		var b: Color = SKY[i][1]
		var x0 := r.position.x + r.size.x * float(SKY[i - 1][0]) / 24.0
		var x1 := r.position.x + r.size.x * float(SKY[i][0]) / 24.0
		draw_polygon(PackedVector2Array([Vector2(x0, 0), Vector2(x1, 0), Vector2(x1, size.y), Vector2(x0, size.y)]), PackedColorArray([a.darkened(0.2), b.darkened(0.2), b, a]))
	for h in range(3, 24, 3):
		var x := r.position.x + r.size.x * h / 24.0
		draw_rect(Rect2(x, size.y - 9.0, 1.0, 9.0), Color(1, 1, 1, 0.45))
		UiKit.write_mid(self, "bold", x + 5.0, size.y - 9.0, str(h), UiKit.fs(11), Color(1, 1, 1, 0.6))
	var at := r.position.x + r.size.x * hours() / 24.0
	var text := UiKit.clock_text(hours())
	var fsize := UiKit.fs(17)
	var w := UiKit.text_width("bold", text, fsize) + 26.0
	var bx := clampf(at - w * 0.5, r.position.x, r.end.x - w)
	var box := Rect2(bx, 7.0, w, size.y - 14.0)
	draw_rect(Rect2(at - 1.5, 0, 3.0, size.y), UiKit.PLATE)
	draw_rect(box, UiKit.INK.lerp(UiKit.PLATE, _glow))
	draw_rect(Rect2(box.position.x, box.end.y - 3.0, w, 3.0), UiKit.ACCENT)
	UiKit.write_mid(self, "bold", box.position.x, mid, text, fsize, UiKit.TEXT.lerp(UiKit.INK, _glow), HORIZONTAL_ALIGNMENT_CENTER, w)
	draw_rect(r, Color(1, 1, 1, 0.18).lerp(UiKit.PLATE, _glow), false, 1.0 + 2.0 * _glow)
