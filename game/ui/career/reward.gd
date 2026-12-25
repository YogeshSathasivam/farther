class_name Reward
extends Control
## A short moment for something reached: a licence, a vehicle, a level. It goes by itself after a few seconds, or
## with any button, which then does what it always does. Only accept, back and a click are used up by it.

const STAYS := 3.6 # seconds

var over := ""
var title := ""
var line := ""
var vehicle := ""
var _age := 0.0
var _left := false
var _sun := UiHorizon.new()


static func give(on: Control, small: String, big: String, words: String, id: String = "") -> Reward:
	var r := Reward.new()
	r.over = small
	r.title = big
	r.line = words
	r.vehicle = id
	on.add_child(r)
	UiKit.sound("start")
	return r


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("vehicle_pictures")
	add_child(_sun)
	resized.connect(_place)
	_place()


func _place() -> void:
	_sun.size = Vector2(size.x, 40.0)
	_sun.position = Vector2(0.0, size.y * 0.72 - 20.0)
	_sun.go(size.x * 0.1, true)


func _process(dt: float) -> void:
	_age += dt
	if _age > STAYS:
		leave()
	modulate.a = move_toward(modulate.a, 0.0, dt * 5.0) if _left else clampf(_age / 0.18, 0.0, 1.0)
	if _left and modulate.a <= 0.0:
		queue_free()
	_sun.go(lerpf(size.x * 0.1, size.x * 0.5, 1.0 - pow(1.0 - clampf(_age / 0.9, 0.0, 1.0), 3.0)), true)
	queue_redraw()


func leave() -> void:
	_left = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## A button was pressed while it is there. True if that was all the button was for.
func press(event: InputEvent) -> bool:
	if _left or not event.is_pressed() or event.is_echo() or event is InputEventMouseMotion:
		return false
	leave()
	return event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		accept_event()
		leave()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiKit.INK, 0.965))
	var y := size.y * 0.72
	var e := 1.0 - pow(1.0 - clampf(_age / 0.5, 0.0, 1.0), 3.0)
	if vehicle != "":
		var t := UiPictures.portrait(vehicle)
		if t != null:
			var s := t.get_size()
			var k := minf(size.x * 0.7 / s.x, y * 0.84 / s.y)
			draw_texture_rect(t, Rect2(Vector2(size.x * 0.5 - s.x * k * 0.5 + (1.0 - e) * 60.0, y - s.y * k + 6.0), s * k), false, Color(1, 1, 1, e))
	var from := y + UiKit.px(26.0) if vehicle != "" else size.y * 0.42
	UiKit.write_mid(self, "bold", 0.0, from, over, UiKit.fs(18), Color(UiKit.ACCENT_HI, e), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	UiKit.write_mid(self, "wide", 0.0, from + UiKit.px(44.0), title, CareerStage._fit("wide", title, 52, size.x * 0.9), Color(UiKit.TEXT, e), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	UiKit.write_mid(self, "body", 0.0, from + UiKit.px(88.0), line, CareerStage._fit("body", line, 18, size.x * 0.9), Color(UiKit.TEXT, 0.9 * e), HORIZONTAL_ALIGNMENT_CENTER, size.x)
