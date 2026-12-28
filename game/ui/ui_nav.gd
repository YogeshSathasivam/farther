class_name UiNav
extends Node
## Finding your way round the menus with whatever is at hand. Adds the gamepad, W A S D and
## the steering wheel to the usual menu actions, remembers which was used last so the
## hints show the right buttons, and draws those buttons.

signal device_changed

## Menu actions beyond Godot's own: turning pages, and two extra buttons.
const EXTRA := {
	"menu_page_left": [[KEY_Q, KEY_PAGEUP], [JOY_BUTTON_LEFT_SHOULDER]],
	"menu_page_right": [[KEY_E, KEY_PAGEDOWN], [JOY_BUTTON_RIGHT_SHOULDER]],
	"menu_x": [[KEY_R, KEY_DELETE], [JOY_BUTTON_X]],
	"menu_y": [[KEY_F], [JOY_BUTTON_Y]],
}
const LABELS := {
	"keys": {"accept": "ENTER", "back": "ESC", "x": "R", "y": "F", "page_left": "Q", "page_right": "E"},
	"pad": {"accept": "A", "back": "B", "x": "X", "y": "Y", "page_left": "LB", "page_right": "RB"},
	"wheel": {"accept": "×", "back": "O", "x": "□", "y": "△", "page_left": "L", "page_right": "R"},
}
const ACTIONS := {"accept": "ui_accept", "back": "ui_cancel", "x": "menu_x", "y": "menu_y", "page_left": "menu_page_left", "page_right": "menu_page_right"}

static var device := "keys" # keys, pad or wheel
static var me: UiNav
static var _bound := false

## True while the mouse is what the player is using. A mouse lying still under a new screen chooses nothing.
static func mouse_leads() -> bool:
	return not Pointer.put_away


## Off while a screen reads the wheel for itself.
var wheel_navigates := true
var _hat := 0
var _nudge := 0.0
var _nudged := 0
var _buttons := PackedByteArray()
var _hold := 0.0


static func bind() -> void:
	if _bound:
		return
	_bound = true
	for name: String in EXTRA:
		if not InputMap.has_action(name):
			InputMap.add_action(name, 0.5)
		for code: int in EXTRA[name][0]:
			_key(name, code)
		for b: int in EXTRA[name][1]:
			_pad(name, b)
	_pad("ui_accept", JOY_BUTTON_A)
	_pad("ui_cancel", JOY_BUTTON_B)
	for pair: Array in [["ui_up", KEY_W], ["ui_down", KEY_S], ["ui_left", KEY_A], ["ui_right", KEY_D]]:
		_key(pair[0], pair[1])


static func _key(name: String, code: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code as Key
	InputMap.action_add_event(name, ev)


static func _pad(name: String, button: int) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button as JoyButton
	ev.device = -1
	if not InputMap.action_has_event(name, ev):
		InputMap.action_add_event(name, ev)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	me = self
	bind()
	device = "wheel" if Controls.has_wheel() else "keys"
	if Args.has("device"):
		device = Args.text("device")


func _set_device(d: String) -> void:
	Pointer.put_away = true
	_nudge = 0.0
	if d == device or Args.has("device"):
		return
	device = d
	device_changed.emit()


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		_set_device("pad")
	elif event is InputEventKey:
		if event.pressed:
			_set_device("keys")
	elif event is InputEventMouseButton:
		Pointer.put_away = false
		if device != "keys" and not Args.has("device"):
			device = "keys"
			device_changed.emit()
	elif event is InputEventMouseMotion:
		# A nudge of the table is not somebody taking the mouse.
		var now := Time.get_ticks_msec()
		_nudge = event.screen_relative.length() + (_nudge if now - _nudged < 250 else 0.0)
		_nudged = now
		if _nudge > 6.0:
			Pointer.put_away = false


var _pad_way := ""
var _pad_hold := 0.0


## Holding a direction on a gamepad repeats it, as holding a key does.
func _repeat_pad(dt: float) -> void:
	var id := Controls.gamepad
	var way := ""
	if id >= 0 and not Controls.enabled:
		var x := Input.get_joy_axis(id, JOY_AXIS_LEFT_X)
		var y := Input.get_joy_axis(id, JOY_AXIS_LEFT_Y)
		if x < -0.6 or Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_LEFT): way = "ui_left"
		elif x > 0.6 or Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_RIGHT): way = "ui_right"
		elif y < -0.6 or Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_UP): way = "ui_up"
		elif y > 0.6 or Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_DOWN): way = "ui_down"
	_pad_hold = _pad_hold + dt if way == _pad_way and way != "" else 0.0
	_pad_way = way
	if _pad_hold > 0.45:
		_pad_hold -= 0.09
		press(way)


## A steering wheel's direction pad and first buttons work the menus too.
func _process(dt: float) -> void:
	_repeat_pad(dt)
	if not Controls.has_wheel() or Controls.wheel_is_simulated or not wheel_navigates or Controls.enabled:
		return
	var hat: int = Controls.wheel.get_hat(0)
	_hold = _hold + dt if hat == _hat and hat != 0 else 0.0
	if hat != _hat or _hold > 0.45:
		if _hold > 0.45:
			_hold = 0.33
		for pair: Array in [[1, "ui_up"], [2, "ui_right"], [4, "ui_down"], [8, "ui_left"]]:
			if hat & int(pair[0]):
				_set_device("wheel")
				press(pair[1])
	_hat = hat
	var now: PackedByteArray = Controls.wheel.get_buttons()
	if _buttons.size() == now.size():
		for pair: Array in [[0, "ui_accept"], [2, "ui_cancel"], [1, "menu_x"], [3, "menu_y"], [5, "menu_page_left"], [4, "menu_page_right"]]:
			var i: int = pair[0]
			if i < now.size() and now[i] == 1 and _buttons[i] == 0:
				_set_device("wheel")
				press(pair[1])
	_buttons = now


## True when an event is a fresh press of a menu action. Held keys repeat; a stick counts once per push.
static func hit(event: InputEvent, action: String) -> bool:
	if event is InputEventJoypadMotion:
		return event.is_action(action) and Input.is_action_just_pressed(action)
	return event.is_action_pressed(action, true)


## Sends a menu action as if its button had been pressed and let go.
static func press(action: String) -> void:
	for down: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = down
		ev.strength = 1.0 if down else 0.0
		Input.parse_input_event(ev)


# --- Pictures of buttons ---

## Draws the button for a menu action ("accept", "back", "x", "y", "page_left", "page_right", "arrows",
## "sides") or, on a keyboard, a named key such as "key:W". Returns how wide it was.
static func draw_glyph(ci: CanvasItem, x: float, mid_y: float, what: String, size: float, light: Color = UiKit.TEXT) -> float:
	if what in ["arrows", "sides"]:
		return _draw_arrows(ci, x, mid_y, size, light, what == "sides")
	var text := ""
	var is_key := device == "keys"
	if what.begins_with("key:"):
		text = what.substr(4).to_upper()
		is_key = true
	else:
		text = LABELS[device].get(what, what)
	if is_key or text.length() > 1:
		var fsize := int(size * 0.56)
		var w := maxf(UiKit.text_width("bold", text, fsize) + size * 0.5, size)
		var r := Rect2(x, mid_y - size * 0.5, w, size)
		ci.draw_rect(r, light)
		ci.draw_rect(Rect2(x, r.end.y - 2.0, w, 2.0), Color(0, 0, 0, 0.35))
		UiKit.write_mid(ci, "bold", x, mid_y - 0.5, text, fsize, UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER, w)
		return w
	var c := Vector2(x + size * 0.5, mid_y)
	ci.draw_circle(c, size * 0.5, light, true, -1.0, true)
	if device == "wheel" and what in ["accept", "back", "x", "y"]:
		var u := size * 0.2
		match what:
			"accept":
				ci.draw_line(c - Vector2(u, u), c + Vector2(u, u), UiKit.INK, 2.4, true)
				ci.draw_line(c + Vector2(-u, u), c + Vector2(u, -u), UiKit.INK, 2.4, true)
			"back":
				ci.draw_arc(c, u * 1.15, 0.0, TAU, 24, UiKit.INK, 2.2, true)
			"x":
				ci.draw_rect(Rect2(c - Vector2(u, u), Vector2(u, u) * 2.0), UiKit.INK, false, 2.2)
			_:
				ci.draw_polyline(PackedVector2Array([c + Vector2(0, -u * 1.2), c + Vector2(u * 1.15, u * 0.8), c + Vector2(-u * 1.15, u * 0.8), c + Vector2(0, -u * 1.2)]), UiKit.INK, 2.2, true)
		return size
	UiKit.write_mid(ci, "bold", x, mid_y, text, int(size * 0.62), UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER, size)
	return size


## How wide draw_glyph will make it.
static func glyph_width(what: String, size: float) -> float:
	if what in ["arrows", "sides"]:
		return size
	var is_key := device == "keys" or what.begins_with("key:")
	var text: String = what.substr(4).to_upper() if what.begins_with("key:") else String(LABELS[device].get(what, what))
	return maxf(UiKit.text_width("bold", text, int(size * 0.56)) + size * 0.5, size) if is_key or text.length() > 1 else size


## A direction cross, or just its left and right arms.
static func _draw_arrows(ci: CanvasItem, x: float, mid_y: float, size: float, light: Color, sides: bool) -> float:
	var c := Vector2(x + size * 0.5, mid_y)
	var u := size * 0.5
	for a: float in ([0.0, PI] if sides else [0.0, PI * 0.5, PI, PI * 1.5]):
		var d := Vector2(cos(a), sin(a))
		var n := Vector2(-d.y, d.x)
		ci.draw_colored_polygon(PackedVector2Array([c + d * u, c + d * u * 0.36 + n * u * 0.5, c + d * u * 0.36 - n * u * 0.5]), light)
	return size
