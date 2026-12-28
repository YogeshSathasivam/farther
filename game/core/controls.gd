extends Node
## One place for all driver input: keyboard, gamepad, steering wheel and the
## simulated wheel. Other code reads the values here and listens for actions.

signal action(name: String)
signal level_changed(level: int)
signal wheel_changed

enum Level { KEYBOARD, GAMEPAD, WHEEL, WHEEL_SHIFTER }

const LEVEL_NAMES := ["Keyboard", "Gamepad", "Wheel and pedals", "Wheel, pedals and shifter"]

const KEYS := {
	"throttle": [KEY_W, KEY_UP],
	"brake": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT],
	"steer_right": [KEY_D, KEY_RIGHT],
	"handbrake": [KEY_SPACE],
	"shift_up": [KEY_E],
	"shift_down": [KEY_Q],
	"camera": [KEY_C],
	"reset": [KEY_R],
	"lights": [KEY_L],
	"full_beam": [KEY_SEMICOLON],
	"horn": [KEY_H],
	"autodrive": [KEY_F],
	"map": [KEY_M],
	"menu": [KEY_ESCAPE],
	"look_left": [KEY_Z],
	"look_right": [KEY_X],
	"look_back": [KEY_B],
	"low_range": [KEY_G],
	"range": [KEY_SHIFT],
	"photo": [KEY_P],
	"hud": [KEY_F1],
	"next_vehicle": [KEY_V],
	"time_forward": [KEY_T],
	"weather_next": [KEY_Y],
	"music": [KEY_N],
	"music_next": [KEY_PERIOD],
	"activities": [KEY_TAB],
	"autodrive_mode": [KEY_O],
	"indicator_left": [KEY_J],
	"indicator_right": [KEY_K],
	"hazards": [KEY_U],
	"wipers": [KEY_I],
	"use": [KEY_ENTER, KEY_KP_ENTER, KEY_1],
}

const PRESS_ACTIONS := ["shift_up", "shift_down", "camera", "reset", "lights", "full_beam", "autodrive", "map", "menu", "low_range", "range", "photo", "hud", "next_vehicle", "time_forward", "weather_next", "music", "music_next", "activities", "autodrive_mode", "indicator_left", "indicator_right", "hazards", "wipers"]

var level: int = Level.KEYBOARD
var enabled := true

# Raw driver inputs. Steering here is device steering: for a wheel it is the
# rim angle in degrees, for keys and sticks it is a -1..1 request.
var steer_request := 0.0
var wheel_angle_deg := 0.0
var wheel_speed_deg := 0.0
var throttle := 0.0
var brake := 0.0
var clutch := 0.0
var handbrake := 0.0
var horn := false
var use := false # the button for whatever is on offer: a request, doors, a pump
var look := 0.0 # -1 left, 1 right
var look_back := false
var shifter_gear := 0 # H-shifter position: 0 neutral, 1..6, -1 reverse
var shifter_seen := false

var script_input: Dictionary = {}

var wheel: Object = null # WheelDevice or SimWheel
var wheel_is_simulated := false
var wheel_name := ""
var wheel_info: Dictionary = {}
var sim_wheel: SimWheel = null
var gamepad := -1

var _native: WheelDevice = null
var _scan_timer := 0.0
var _axis_seen := PackedByteArray()
var _prev_buttons := PackedByteArray()
var _prev_pad := {}
var _prev_angle := 0.0
var _last_pad_use := -100.0
var _last_key_use := 0.0
var _time := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -100
	bind_keys()
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("keys/"):
			bind_keys()
		elif key == "wheel/has_shifter" or key == "controls/level":
			shifter_seen = shifter_seen or Settings.v("wheel/has_shifter") == "yes"
			_update_level())
	if ClassDB.class_exists("WheelDevice"):
		_native = WheelDevice.new()
	_scan_devices()


## Sets up every action with its usual keys, or the key the player chose.
func bind_keys() -> void:
	for name: String in KEYS:
		if not InputMap.has_action(name):
			InputMap.add_action(name, 0.2)
		InputMap.action_erase_events(name)
		var custom := int(Settings.v("keys/" + name)) if Settings.DEFAULTS.has("keys/" + name) else 0
		var codes: Array = [custom] if custom > 0 else KEYS[name]
		for code: int in codes:
			var ev := InputEventKey.new()
			ev.physical_keycode = code as Key
			InputMap.action_add_event(name, ev)


## The key or keys for an action, as text for menus.
func key_text(name: String) -> String:
	var parts: PackedStringArray = []
	for ev in InputMap.action_get_events(name):
		if ev is InputEventKey:
			var key := OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(ev.physical_keycode)) if DisplayServer.get_name() != "headless" else OS.get_keycode_string(ev.physical_keycode)
			parts.append(";" if key == "Semicolon" else key)
	return " or ".join(parts)


func _exit_tree() -> void:
	SoundBank.finish()
	stop_force()
	if _native != null:
		_native.close()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop_force()


func stop_force() -> void:
	if wheel != null:
		wheel.ffb_stop()


## Turns the simulated wheel on or off. Used by tests and by the settings menu.
func use_simulated_wheel(on: bool) -> void:
	if on:
		if sim_wheel == null:
			sim_wheel = SimWheel.new()
		_attach(sim_wheel, true)
	else:
		sim_wheel = null
		if wheel_is_simulated:
			_detach()
		_scan_devices()


func _attach(device: Object, simulated: bool) -> void:
	wheel = device
	wheel_is_simulated = simulated
	wheel_info = device.get_info()
	wheel_name = wheel_info.get("name", "Wheel")
	_axis_seen = PackedByteArray()
	_axis_seen.resize(int(wheel_info.get("axes", 0)))
	_prev_buttons = PackedByteArray()
	shifter_seen = Settings.v("wheel/has_shifter") == "yes"
	_update_level()
	wheel_changed.emit()


func _detach() -> void:
	wheel = null
	wheel_is_simulated = false
	wheel_name = ""
	wheel_info = {}
	shifter_gear = 0
	_update_level()
	wheel_changed.emit()


func _scan_devices() -> void:
	if Settings.v("controls/simulated_wheel") and wheel == null:
		use_simulated_wheel(true)
		return
	if wheel == null and _native != null and Settings.v("controls/level") in ["auto", "wheel"]:
		for d: Dictionary in _native.list_devices():
			if d["is_wheel"] and _native.open(d["id"]):
				_attach(_native, false)
				break
	gamepad = -1
	for id in Input.get_connected_joypads():
		var n := Input.get_joy_name(id).to_lower()
		if n.contains("wheel") or n.contains("g29") or n.contains("g920") or n.contains("g923") or n.contains("racing"):
			continue
		gamepad = id
		break
	_update_level()


func _update_level() -> void:
	var wanted: String = Settings.v("controls/level")
	var new_level := Level.KEYBOARD
	if wheel != null and wanted in ["auto", "wheel"]:
		new_level = Level.WHEEL_SHIFTER if shifter_seen and Settings.v("wheel/has_shifter") != "no" else Level.WHEEL
	elif wanted == "gamepad" and gamepad >= 0:
		new_level = Level.GAMEPAD
	elif wanted == "auto" and gamepad >= 0 and _last_pad_use > _last_key_use:
		new_level = Level.GAMEPAD
	if script_input.has("stick"):
		new_level = Level.GAMEPAD # a scripted run that steers as a thumb does
	if new_level != level:
		level = new_level
		level_changed.emit(level)


func level_name() -> String:
	return LEVEL_NAMES[level]


func has_wheel() -> bool:
	return wheel != null


## Degrees the player's wheel turns from stop to stop just now: as the wheel says, or else as the player says.
func wheel_range() -> float:
	var told: float = wheel.get_range() if wheel != null else 0.0
	return told if told > 0.0 else float(Settings.v("wheel/range"))


## The most it can turn, whatever it has been set to for one vehicle.
func most_range() -> float:
	var most := float(Settings.v("wheel/range"))
	return minf(most, 900.0) if sets_range() else most


## Whether the game can set the wheel's rotation itself.
func sets_range() -> bool:
	return wheel != null and bool(wheel_info.get("sets_range", false))


## Has the wheel stop where a vehicle's steering does, if it is one whose rotation can be set. A little is left over,
## so that the last of the lock is still felt as the vehicle's own.
func match_range(lock: float) -> void:
	if sets_range():
		wheel.set_range(minf(lock + 20.0, most_range()) if Settings.v("wheel/range_by_game") else most_range())


const RANGES := [180.0, 270.0, 360.0, 450.0, 540.0, 720.0, 900.0, 1080.0, 1440.0, 1800.0, 2160.0, 2520.0]


## Works out a wheel's rotation while it is held exactly half a turn from the middle. 0 if it was not turned, or if it
## stops before that.
func range_at_half_turn() -> float:
	var axes: PackedFloat32Array = wheel.get_axes() if wheel != null else PackedFloat32Array()
	var i := int(Settings.v("wheel/steer_axis"))
	var share := absf(axes[i]) if i < axes.size() else 0.0
	if share < 0.12 or share > 0.985:
		return 0.0
	var degrees := 360.0 / share
	for r: float in RANGES:
		if absf(degrees / r - 1.0) < 0.05: # nobody stops at exactly half a turn
			return r
	return roundf(degrees / 10.0) * 10.0


func _axis_index(key: String, win_default: int, other_default: int) -> int:
	var idx: int = Settings.v(key)
	if idx >= 0:
		return idx
	if wheel_is_simulated or OS.get_name() == "Windows":
		return win_default
	return other_default


func _pedal(axes: PackedFloat32Array, idx: int, invert: bool) -> float:
	if idx < 0 or idx >= axes.size():
		return 0.0
	var raw := axes[idx]
	# Until a pedal has moved the system reports exactly zero, which would read as half pressed.
	if _axis_seen[idx] == 0:
		if raw == 0.0:
			return 0.0
		_axis_seen[idx] = 1
	var value := (1.0 - raw) * 0.5 if invert else (1.0 + raw) * 0.5
	return clampf((value - 0.03) / 0.94, 0.0, 1.0)


func _physics_process(dt: float) -> void:
	_time += dt
	_scan_timer -= dt
	if _scan_timer <= 0.0:
		_scan_timer = 2.0
		if wheel == null or gamepad < 0:
			_scan_devices()

	_read_use()
	if wheel != null:
		_read_wheel(dt)
	if level == Level.WHEEL or level == Level.WHEEL_SHIFTER:
		horn = horn or Input.is_action_pressed("horn")
		_read_look_keys()
		return
	_read_gamepad()
	_read_keyboard()


func _read_use() -> void:
	use = Input.is_action_pressed("use") or bool(script_input.get("use", false)) or (gamepad >= 0 and Input.is_joy_button_pressed(gamepad, JOY_BUTTON_DPAD_LEFT)) or (wheel != null and _btn(_prev_buttons, "wheel/btn_use"))


func _read_look_keys() -> void:
	var l := Input.get_action_strength("look_right") - Input.get_action_strength("look_left")
	if l != 0.0:
		look = l
	look_back = look_back or Input.is_action_pressed("look_back")


func _read_keyboard() -> void:
	var t := Input.get_action_strength("throttle")
	var b := Input.get_action_strength("brake")
	var s := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var hb := Input.get_action_strength("handbrake")
	if t > 0.0 or b > 0.0 or s != 0.0 or hb > 0.0:
		_last_key_use = _time
		_update_level()
	if not script_input.is_empty():
		# Scripted runs (tests, benchmarks, screenshots) drive through the keyboard path.
		t = script_input.get("throttle", 0.0)
		b = script_input.get("brake", 0.0)
		s = script_input.get("steer", 0.0)
		hb = script_input.get("handbrake", 0.0)
	if level == Level.KEYBOARD or (level == Level.GAMEPAD and script_input.has("stick")):
		throttle = t
		brake = b
		steer_request = s
		handbrake = hb
		clutch = 0.0
		horn = Input.is_action_pressed("horn")
		look = Input.get_action_strength("look_right") - Input.get_action_strength("look_left")
		look_back = Input.is_action_pressed("look_back")


func _read_gamepad() -> void:
	if gamepad < 0:
		return
	var sx := Input.get_joy_axis(gamepad, JOY_AXIS_LEFT_X)
	var rt := Input.get_joy_axis(gamepad, JOY_AXIS_TRIGGER_RIGHT)
	var lt := Input.get_joy_axis(gamepad, JOY_AXIS_TRIGGER_LEFT)
	if absf(sx) < 0.08:
		sx = 0.0
	else:
		sx = signf(sx) * (absf(sx) - 0.08) / 0.92
	if absf(sx) > 0.2 or rt > 0.2 or lt > 0.2:
		_last_pad_use = _time
		_update_level()
	var buttons := {
		"shift_up": JOY_BUTTON_B, "shift_down": JOY_BUTTON_X, "camera": JOY_BUTTON_Y, "menu": JOY_BUTTON_START,
		"reset": JOY_BUTTON_BACK, "lights": JOY_BUTTON_DPAD_UP, "autodrive": JOY_BUTTON_DPAD_DOWN,
		"map": JOY_BUTTON_DPAD_RIGHT, # D-pad left is "use", which also changes range when nothing else is on offer
		"indicator_left": JOY_BUTTON_LEFT_SHOULDER, "indicator_right": JOY_BUTTON_RIGHT_SHOULDER,
	}
	for name: String in buttons:
		var down := Input.is_joy_button_pressed(gamepad, buttons[name])
		if down and not _prev_pad.get(name, false) and enabled_for(name):
			action.emit(name)
		_prev_pad[name] = down
	if level != Level.GAMEPAD:
		return
	# A gentle curve makes small stick movements finer.
	steer_request = signf(sx) * pow(absf(sx), 1.6)
	throttle = clampf(rt, 0.0, 1.0)
	brake = clampf(lt, 0.0, 1.0)
	handbrake = 1.0 if Input.is_joy_button_pressed(gamepad, JOY_BUTTON_A) else 0.0
	clutch = 0.0
	horn = Input.is_joy_button_pressed(gamepad, JOY_BUTTON_LEFT_STICK)
	var rx := Input.get_joy_axis(gamepad, JOY_AXIS_RIGHT_X)
	look = rx if absf(rx) > 0.25 else 0.0
	look_back = Input.is_joy_button_pressed(gamepad, JOY_BUTTON_RIGHT_STICK)


func _read_wheel(dt: float) -> void:
	if wheel_is_simulated:
		sim_wheel.simulate(dt)
	if not wheel.poll():
		_detach()
		return
	var axes: PackedFloat32Array = wheel.get_axes()
	var buttons: PackedByteArray = wheel.get_buttons()
	if axes.size() != _axis_seen.size():
		_axis_seen.resize(axes.size())
	var steer_axis: int = Settings.v("wheel/steer_axis")
	if wheel_is_simulated and not sim_wheel.sets_range:
		# It is whatever wheel the player says they have, unless a test says otherwise.
		sim_wheel.range_deg = sim_wheel.really if sim_wheel.really > 0.0 else float(Settings.v("wheel/range"))
	var range_deg := wheel_range()
	var s := axes[steer_axis] if steer_axis < axes.size() else 0.0
	var dz: float = Settings.v("wheel/steer_deadzone")
	if dz > 0.0:
		s = 0.0 if absf(s) < dz else signf(s) * (absf(s) - dz) / (1.0 - dz)
	wheel_angle_deg = s * range_deg * 0.5
	wheel_speed_deg = lerpf(wheel_speed_deg, (wheel_angle_deg - _prev_angle) / dt, 0.35)
	_prev_angle = wheel_angle_deg

	var t := _pedal(axes, _axis_index("wheel/throttle_axis", 1, 2), Settings.v("wheel/throttle_invert"))
	var b := _pedal(axes, _axis_index("wheel/brake_axis", 2, 3), Settings.v("wheel/brake_invert"))
	var c := _pedal(axes, _axis_index("wheel/clutch_axis", 3, 1), Settings.v("wheel/clutch_invert"))
	b = pow(b, float(Settings.v("wheel/brake_gamma")))

	# Edges on buttons become actions.
	var map := {
		"shift_up": "wheel/btn_shift_up", "shift_down": "wheel/btn_shift_down", "camera": "wheel/btn_camera",
		"lights": "wheel/btn_lights", "reset": "wheel/btn_reset", "menu": "wheel/btn_menu",
		"autodrive": "wheel/btn_autodrive", "low_range": "wheel/btn_low_range", "range": "wheel/btn_range",
		"indicator_left": "wheel/btn_indicator_left", "indicator_right": "wheel/btn_indicator_right", "wipers": "wheel/btn_wipers",
	}
	var is_wheel_level := level == Level.WHEEL or level == Level.WHEEL_SHIFTER
	if _prev_buttons.size() == buttons.size():
		for name: String in map:
			var i: int = Settings.v(map[name])
			if name == "low_range" and i == int(Settings.v("wheel/btn_use")):
				continue # one button for both: see Duty.use()
			if i >= 0 and i < buttons.size() and buttons[i] == 1 and _prev_buttons[i] == 0 and is_wheel_level and enabled_for(name):
				action.emit(name)
	_prev_buttons = buttons

	# H-shifter: one button per gate, held while the lever is in it.
	var g1: int = Settings.v("wheel/btn_gear_1")
	var rev: int = Settings.v("wheel/btn_reverse")
	var pos := 0
	for g in 6:
		if g1 + g < buttons.size() and buttons[g1 + g] == 1:
			pos = g + 1
	if rev >= 0 and rev < buttons.size() and buttons[rev] == 1:
		pos = -1
	if pos != 0 and not shifter_seen and Settings.v("wheel/has_shifter") != "no":
		shifter_seen = true
		_update_level()
	shifter_gear = pos

	if not is_wheel_level:
		return
	throttle = t
	brake = b
	clutch = c
	steer_request = clampf(wheel_angle_deg / (range_deg * 0.5), -1.0, 1.0)
	handbrake = 1.0 if _btn(buttons, "wheel/btn_handbrake") else Input.get_action_strength("handbrake")
	horn = _btn(buttons, "wheel/btn_horn")
	look = 0.0
	if _btn(buttons, "wheel/btn_look_left"):
		look = -1.0
	if _btn(buttons, "wheel/btn_look_right"):
		look = 1.0
	look_back = _btn(buttons, "wheel/btn_look_left") and _btn(buttons, "wheel/btn_look_right")
	if look_back:
		look = 0.0
	# The D-pad looks around too.
	var hat: int = wheel.get_hat(0)
	if hat & 8:
		look = -1.0
	elif hat & 2:
		look = 1.0
	elif hat & 4:
		look_back = true


func _btn(buttons: PackedByteArray, key: String) -> bool:
	var i: int = Settings.v(key)
	return i >= 0 and i < buttons.size() and buttons[i] == 1


func enabled_for(name: String) -> bool:
	return enabled or name == "menu"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.meta_pressed or event.ctrl_pressed and not event.keycode == KEY_CTRL:
			return # a shortcut of the system, such as a screenshot, is not meant for the car
		for name: String in PRESS_ACTIONS:
			if event.is_action(name) and enabled_for(name):
				# Sequential shifting from the keyboard is for when there is no H-shifter in charge.
				action.emit(name)
				get_viewport().set_input_as_handled()
				return
