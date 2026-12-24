class_name Hud
extends Control
## Driving display: speed, gear, revs, assists, messages.

var vehicle: Vehicle
var driver: PlayerDriver
var show_inputs := false
var show_fps := false
var info_lines: PackedStringArray = []

var _message := ""
var _message_time := 0.0
var _font: Font
var _smooth_rpm := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	show_inputs = Settings.v("ui/input_display")


func say(text: String, seconds: float = 3.5) -> void:
	_message = text
	_message_time = seconds


func _process(dt: float) -> void:
	_message_time = maxf(0.0, _message_time - dt)
	if vehicle != null:
		_smooth_rpm = lerpf(_smooth_rpm, vehicle.rpm, clampf(dt * 14.0, 0.0, 1.0))
	queue_redraw()


func _text(pos: Vector2, text: String, size: int, colour: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(_font, pos + Vector2(1, 1), text, align, width, size, Color(0, 0, 0, 0.55 * colour.a))
	draw_string(_font, pos, text, align, width, size, colour)


func _draw() -> void:
	var s := size
	var scale_f := clampf(s.y / 900.0, 0.7, 2.0)
	if _message_time > 0.0:
		var a := clampf(_message_time, 0.0, 1.0)
		var w := _font.get_string_size(_message, HORIZONTAL_ALIGNMENT_LEFT, -1, int(22 * scale_f)).x
		var rect := Rect2(Vector2((s.x - w) * 0.5 - 18, 60 * scale_f), Vector2(w + 36, 40 * scale_f))
		draw_rect(rect, Color(0.04, 0.05, 0.06, 0.72 * a))
		_text(Vector2(rect.position.x + 18, rect.position.y + 28 * scale_f), _message, int(22 * scale_f), Color(1, 1, 1, a))
	if show_fps:
		_text(Vector2(16, 26), "%d fps" % Engine.get_frames_per_second(), 16, Color(1, 1, 1, 0.85))
	for i in info_lines.size():
		_text(Vector2(16, 50 + i * 20), info_lines[i], 15, Color(1, 1, 1, 0.85))
	if vehicle == null or not Settings.v("ui/hud"):
		return

	# Speed and gear, bottom right.
	var origin := Vector2(s.x - 300 * scale_f, s.y - 150 * scale_f)
	var mph: bool = Settings.v("drive/units") == "mph"
	var speed := vehicle.speed_kmh() * (0.621371 if mph else 1.0)
	_text(origin + Vector2(0, 70 * scale_f), "%d" % int(round(speed)), int(84 * scale_f), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 190 * scale_f)
	_text(origin + Vector2(198 * scale_f, 70 * scale_f), "mph" if mph else "km/h", int(18 * scale_f), Color(1, 1, 1, 0.7))
	var gear := driver.gear_label() if driver != null else str(vehicle.gear)
	_text(origin + Vector2(198 * scale_f, 40 * scale_f), gear, int(34 * scale_f), Color(1.0, 0.82, 0.3))

	# Rev bar.
	var redline: float = vehicle.spec["redline_rpm"]
	var bar := Rect2(origin + Vector2(0, 86 * scale_f), Vector2(270 * scale_f, 9 * scale_f))
	draw_rect(bar, Color(0, 0, 0, 0.45))
	var frac := clampf(_smooth_rpm / redline, 0.0, 1.0)
	var colour := Color(0.95, 0.95, 0.95)
	if frac > 0.93:
		colour = Color(1.0, 0.2, 0.15)
	elif frac > 0.82:
		colour = Color(1.0, 0.75, 0.2)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), colour)
	draw_rect(Rect2(bar.position + Vector2(bar.size.x * 0.93, -2), Vector2(2, bar.size.y + 4)), Color(1, 0.3, 0.2, 0.9))
	if not vehicle.spec.get("electric", false):
		_text(bar.position + Vector2(0, 28 * scale_f), "%d rpm" % (int(_smooth_rpm / 50.0) * 50), int(14 * scale_f), Color(1, 1, 1, 0.6))

	# Assist lamps.
	var lamps := [["ABS", vehicle.out[Vehicle.O_ABS] > 0.5], ["TC", vehicle.out[Vehicle.O_TC] > 0.5], ["ESC", vehicle.out[Vehicle.O_ESC] > 0.5]]
	if driver != null and driver.low_range:
		lamps.append(["LOW", true])
	if driver != null and driver.autodrive_on:
		lamps.append(["AUTO", true])
	var x := bar.position.x + 110 * scale_f
	for lamp: Array in lamps:
		var on: bool = lamp[1]
		_text(Vector2(x, bar.position.y + 28 * scale_f), lamp[0], int(14 * scale_f), Color(1.0, 0.75, 0.2, 1.0) if on else Color(1, 1, 1, 0.22))
		x += 44 * scale_f

	# Input and force display.
	if show_inputs:
		var base := Vector2(24, s.y - 130 * scale_f)
		var names := ["Throttle", "Brake", "Clutch"]
		var values := [vehicle.in_throttle, vehicle.in_brake, vehicle.in_clutch]
		var colours := [Color(0.3, 0.9, 0.4), Color(0.95, 0.3, 0.25), Color(0.4, 0.6, 1.0)]
		for i in 3:
			var r := Rect2(base + Vector2(i * 26 * scale_f, 0), Vector2(18 * scale_f, 80 * scale_f))
			draw_rect(r, Color(0, 0, 0, 0.45))
			var h: float = r.size.y * values[i]
			draw_rect(Rect2(r.position + Vector2(0, r.size.y - h), Vector2(r.size.x, h)), colours[i])
			_text(r.position + Vector2(0, r.size.y + 16 * scale_f), names[i].substr(0, 1), int(13 * scale_f), Color(1, 1, 1, 0.6))
		var sr := Rect2(base + Vector2(90 * scale_f, 30 * scale_f), Vector2(180 * scale_f, 10 * scale_f))
		draw_rect(sr, Color(0, 0, 0, 0.45))
		draw_rect(Rect2(sr.position + Vector2(sr.size.x * (0.5 + vehicle.in_steer * 0.5) - 3, -3), Vector2(6, sr.size.y + 6)), Color.WHITE)
		_text(sr.position + Vector2(0, -8 * scale_f), "Steering", int(13 * scale_f), Color(1, 1, 1, 0.6))
		if driver != null and Controls.has_wheel():
			var fr := Rect2(base + Vector2(90 * scale_f, 66 * scale_f), Vector2(180 * scale_f, 10 * scale_f))
			draw_rect(fr, Color(0, 0, 0, 0.45))
			var f := driver.ffb.force
			var fc := Color(1.0, 0.3, 0.2) if driver.ffb.clipping > 0.3 else Color(1.0, 0.8, 0.3)
			draw_rect(Rect2(fr.position + Vector2(fr.size.x * 0.5, 0), Vector2(fr.size.x * 0.5 * f, fr.size.y)).abs(), fc)
			_text(fr.position + Vector2(0, -8 * scale_f), "Wheel force", int(13 * scale_f), Color(1, 1, 1, 0.6))
		_text(base + Vector2(0, -14 * scale_f), Controls.level_name(), int(13 * scale_f), Color(1, 1, 1, 0.6))
