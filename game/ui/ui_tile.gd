class_name UiTile
extends Control
## A big choice with a picture or an icon. It lifts and lights up when chosen.

signal pressed

var title := ""
var line := "" # smaller words under the title
var picture: Texture2D
var place := "" # instead of a picture: the name of a photograph, see UiPictures.named
var icon := ""
var vehicle := "" # shows this vehicle's side view
var on_draw: Callable # extra drawing, called with (tile, box, glow)
var slim := false # a low tile: a small icon with the name beside it
var lift := 0.0
var _down := false


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	add_to_group("vehicle_pictures")
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func() -> void:
		if UiNav.mouse_leads() and focus_mode != Control.FOCUS_NONE:
			grab_focus())
	focus_entered.connect(func() -> void:
		UiKit.sound("move")
		set_process(true))
	focus_exited.connect(func() -> void: set_process(true))
	set_process(false)


func _process(dt: float) -> void:
	var want := 1.0 if has_focus() else 0.0
	lift = lerpf(lift, want, 1.0 - exp(-dt * 16.0))
	if absf(lift - want) < 0.004:
		lift = want
		set_process(false)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var go := event.is_action_pressed("ui_accept")
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_down = true
			accept_event()
		elif _down:
			_down = false
			go = Rect2(Vector2.ZERO, size).has_point(event.position)
	if go:
		accept_event()
		pressed.emit()


## A slim tile: icon left, name right, lighting up as one.
## The size at which the small line fits, or 0 when it would be too small to read.
func _line_size(room: float) -> int:
	var fs := UiKit.fs(13)
	while fs >= 11 and UiKit.text_width("strong", line, fs) > room:
		fs -= 1
	return fs if fs >= 11 else 0


func _draw_slim(e: float) -> void:
	var box := Rect2(Vector2(0, -4.0 * e), size)
	draw_rect(box, Color(UiKit.INK, 0.86).lerp(UiKit.PLATE, e))
	draw_rect(Rect2(box.position, Vector2(4.0, size.y)), Color(UiKit.ACCENT, e))
	var ink := UiKit.TEXT.lerp(UiKit.INK, e)
	var mid := box.get_center().y
	var s := minf(size.y * 0.42, UiKit.px(34.0))
	UiIcons.draw(self, icon, Vector2(22.0 + s * 0.5, mid), s, ink)
	var x := 22.0 + s + 14.0
	var fs := UiKit.fs(17)
	while fs > 10 and UiKit.text_width("wide", title, fs) > size.x - x - 10.0:
		fs -= 1
	var small := _line_size(size.x - x - 10.0)
	if line != "" and small > 0:
		UiKit.write_mid(self, "wide", x, mid - UiKit.px(9.0), title, fs, ink)
		UiKit.write_mid(self, "strong", x, mid + UiKit.px(12.0), line, small, Color(ink, 0.75))
	else:
		UiKit.write_mid(self, "wide", x, mid + 1.0, title, fs, ink)


func _draw() -> void:
	var e := lift * lift * (3.0 - 2.0 * lift)
	if slim:
		_draw_slim(e)
		return
	var box := Rect2(Vector2(0, -12.0 * e), size)
	var foot := UiKit.px(64.0 if line != "" else 46.0)
	var top := Rect2(box.position, Vector2(size.x, size.y - foot))
	if e > 0.0:
		draw_rect(box.grow(5.0), Color(0, 0, 0, 0.35 * e))
	draw_rect(box, Color(UiKit.INK, 0.86))
	if picture != null or place != "":
		UiPictures.cover(self, picture if picture != null else UiPictures.named(place), top, Color(0.72, 0.72, 0.74).lerp(Color.WHITE, e), 1.0 + 0.06 * e)
	else:
		draw_rect(top, Color(0.5, 0.52, 0.55, 0.12 + 0.05 * e))
	if vehicle != "":
		var t := UiPictures.vehicle(vehicle)
		if t != null:
			var s := t.get_size()
			var k := minf(top.size.x * 0.94 / s.x, (top.size.y - 8.0) / s.y)
			draw_texture_rect(t, Rect2(top.get_center() - s * k * 0.5 + Vector2(0, 2), s * k), false)
	elif icon != "":
		UiIcons.draw(self, icon, top.get_center(), minf(top.size.y * 0.52, 58.0), UiKit.TEXT.lerp(UiKit.ACCENT_HI, e))
	if on_draw.is_valid():
		on_draw.call(self, top, e)
	var base := Rect2(Vector2(box.position.x, top.end.y), Vector2(size.x, foot))
	draw_rect(base, Color(UiKit.INK, 0.0).lerp(UiKit.PLATE, e))
	draw_rect(Rect2(base.position, Vector2(size.x * e, 4.0)), UiKit.ACCENT)
	var ink := UiKit.TEXT.lerp(UiKit.INK, e)
	var fs := UiKit.fs(20)
	while fs > 10 and UiKit.text_width("wide", title, fs) > size.x - 30.0:
		fs -= 1
	if line != "":
		UiKit.write_mid(self, "wide", 16.0, base.position.y + foot * 0.36, title, fs, ink)
		UiKit.write_mid(self, "strong", 16.0, base.position.y + foot * 0.73, line, maxi(_line_size(size.x - 26.0), 10), Color(ink, 0.75), HORIZONTAL_ALIGNMENT_LEFT, size.x - 24.0)
	else:
		UiKit.write_mid(self, "wide", 16.0, base.get_center().y + 1.0, title, fs, ink)
	if e > 0.0:
		draw_rect(box.grow(1.5), Color(UiKit.PLATE, e), false, 3.0)
