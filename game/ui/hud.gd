class_name Hud
extends Control
## The driving display. Each part is its own layer, drawn again only when what it shows
## has changed: the dial, the sat-nav, directions, messages, the activity or job going on,
## the name of the country being entered and the tips of a first drive. Where each part stands is worked
## out in one place, places(), so that nothing ever lies over anything else.

const TIPS := [
	[["key:throttle", "key:brake"], ["key:RT", "key:LT"], "Accelerate and brake"],
	[["key:steer_left", "key:steer_right"], ["key:L"], "Steer"],
	[["key:handbrake"], ["key:A"], "Handbrake"],
	[["key:camera"], ["key:Y"], "Change the view"],
	[["key:autodrive"], ["key:↓"], "Let the car drive itself"],
	[["key:map"], ["key:→"], "Map: choose somewhere to go"],
	[["key:menu"], ["key:START"], "Pause, settings and photo mode"],
]
const TIP_TIME := 7.0

var vehicle: Vehicle
var driver: PlayerDriver
var world: Node3D
var nav: Navigator
var acts: Activities
var show_inputs := false
var show_fps := false
var info_lines: PackedStringArray = []
var nav_in_car := false # the car's own screen shows the way, and the driver can see it
var hidden_for_photo := false: # at once, because the display does not run while the game is paused
	set(value):
		hidden_for_photo = value
		visible = not value

var _message := ""
var _message_time := 0.0
var _message_age := 0.0
var _calm := 0.0
var _fade := 1.0
var _last_speed := 0.0
var _last_gear := ""
var _smooth_rpm := 0.0
var _smooth_power := 0.0
var _u := 1.0 # size of everything, from the text scale
var _set := {} # the settings the display follows, read when one changes
var _known: Vehicle # the vehicle the dial was made for
var _marks: PackedStringArray = [] # numbers round the dial
var _top_rpm := 7000.0
var _electric := false

var _dial := ColorRect.new()
var _dial_mat := ShaderMaterial.new()
var _numbers := Control.new()
var _speed := Control.new()
var _lamps := Control.new()
var _limit := Control.new()
var _map: NavFace
var _nav_turn := 0 # what stands round the sat-nav now: see places()
var _nav_beside := 0
var _at := {} # where each part stands: name -> Rect2
var _status := Control.new()
var _backing := Control.new() # the plate behind the words beside the map
var _route := Control.new()
var _toast := Control.new()
var _activity := Control.new()
var _place := Control.new()
var _inputs := Control.new()
var _tip := Control.new()
var _corner := Control.new()

var _shown_speed := -1
var _shown_gear := ""
var _lamp_state := ""
var _limit_state := -1
var _status_text := ""
var _status_wait := 0.0
var _route_text := ""
var _toast_drawn := false
var _act_drawn := false
var _cards := 0
var _seated := false
var _job := {}
var _job_text := ""
var _job_age := 0.0
var _place_name := ""
var _place_next := ""
var _place_hold := 0.0
var _place_age := 99.0
var _place_line := ""
var _tip_at := -1
var _tip_age := 0.0
var _corner_text := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dial_mat.shader = load("res://game/ui/shaders/hud_dial.gdshader")
	_dial.material = _dial_mat
	var parts := [[_backing, _draw_backing], [_dial, Callable()], [_numbers, _draw_numbers], [_speed, _draw_speed], [_lamps, _draw_lamps], [_limit, _draw_limit], [_status, _draw_status],
		[_route, _draw_route], [_toast, _draw_toast], [_activity, _draw_activity], [_place, _draw_place], [_inputs, _draw_inputs], [_tip, _draw_tip], [_corner, _draw_corner]]
	for p: Array in parts:
		var c: Control = p[0]
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
		if (p[1] as Callable).is_valid():
			c.draw.connect(p[1])
	_read_settings()
	show_inputs = bool(_set["input_display"])
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("ui/") or key == "drive/units":
			_read_settings()
			_lay_out())
	resized.connect(_lay_out)
	if (bool(Settings.v("ui/first_run")) and not Settings.sandbox) or Args.has("hints"):
		_tip_at = 0
	_lay_out()


func _read_settings() -> void:
	for key: String in ["hud", "minimap", "input_display", "hud_auto_hide", "speed_limit", "clock", "route_hints", "colour_safe", "nav_size", "nav_inside"]:
		_set[key] = Settings.v("ui/" + key)
	_set["mph"] = Settings.v("drive/units") == "mph"
	_u = 0.3 + 0.7 * float(Settings.v("ui/text_scale"))
	_shown_speed = -1


func say(text: String, seconds: float = 3.5) -> void:
	if text != _message or _message_time <= 0.0:
		_message_age = 0.0
	_message = text
	_message_time = seconds
	_calm = 0.0


## Where every part goes, for a display of this size. unit is the size of words and signs, nav_size that of the
## sat-nav; with says which parts are there: nav, turn (1 the card over the sat-nav, 2 with lanes on it), beside (lines
## next to it: the arrival, the job), banner, cards (how many). The sides come in on very wide screens.
static func places(room: Vector2, unit: float, nav_size: float, with: Dictionary) -> Dictionary:
	var out := {}
	var side := maxf(36.0, (room.x - 2300.0) * 0.5)
	var foot := room.y - 34.0
	# In the driver's seat the car has dials of its own, and its sat-nav has to be seen past this one.
	var d := (296.0 if not with.get("seat", false) else 186.0) * unit
	out["dial"] = Rect2(room.x - side - d + 8.0, room.y - d * 0.93 - 14.0, d, d)
	var left := side
	if with.get("nav", false):
		var k := unit * nav_size
		var across := minf(NavFace.ROUND * k, room.y * 0.46)
		out["nav"] = Rect2(side, foot - across, across, across)
		left += across + 20.0 * unit
		var turn := int(with.get("turn", 0))
		if turn > 0:
			k = minf(k, unit * 1.2) # a large map does not need larger words
			var card := Vector2(NavFace.CARD.x, NavFace.CARD.y + (NavFace.LANES if turn > 1 else 0.0)) * k
			out["turn"] = Rect2(side, foot - across - 12.0 * k - card.y, card.x, card.y)
	elif not with.get("seat", false):
		out["limit"] = Rect2((out["dial"] as Rect2).position + Vector2(-67.0, d / unit * 0.73 - 33.0) * unit, Vector2(66.0, 66.0) * unit)
	var right: float = (out["limit"] as Rect2).position.x if out.has("limit") else (out["dial"] as Rect2).position.x
	out["status"] = Rect2(left, foot - 45.0 * unit, 190.0 * unit, 50.0 * unit)
	var stack := 45.0 * unit
	if out.has("nav") and int(with.get("beside", 0)) > 0:
		stack += NavFace.BESIDE * unit * int(with["beside"]) + 6.0 * unit
		out["beside"] = Rect2(left, foot - stack, 190.0 * unit, stack - 51.0 * unit)
	# The pedals stand in the middle when there is room, otherwise between the clock and the dial, or over the clock.
	var pedals := Vector2(400.0, 92.0) * unit
	var gap := 18.0 * unit
	var after := left + 190.0 * unit + gap
	var x := clampf(room.x * 0.5 - pedals.x * 0.5, after, maxf(after, right - gap - pedals.x))
	var y := foot - pedals.y
	if x + pedals.x > right - gap:
		var most := right - gap - left
		pedals *= minf(1.0, most / pedals.x)
		x = clampf(room.x * 0.5 - pedals.x * 0.5, left, right - gap - pedals.x)
		y = foot - stack - gap - pedals.y
	elif out.has("beside"): # a job's line is long, and gets what room there is up to the pedals
		var lines: Rect2 = out["beside"]
		lines.size.x = clampf(x - gap - left, 190.0 * unit, 300.0 * unit)
		out["beside"] = lines
	out["inputs"] = Rect2(x, y, pedals.x, pedals.y)
	var top := 26.0
	if with.get("banner", false):
		out["route"] = Rect2(room.x * 0.5 - 300.0 * unit, top, 600.0 * unit, 74.0 * unit)
		top += 86.0 * unit
	var cards := int(with.get("cards", 0))
	var beside := side
	if cards > 0:
		out["activity"] = Rect2(room.x - side - 380.0 * unit, 34.0, 380.0 * unit, 92.0 * unit * cards - 8.0 * unit)
		beside += 380.0 * unit + gap
		if out.has("route"):
			var most := maxf(room.x - 2.0 * beside, 400.0 * unit)
			if most < 600.0 * unit:
				# Not enough beside the cards for both: the banner moves over to the left.
				most = minf(600.0 * unit, room.x - side - beside)
				out["route"] = Rect2(side, 26.0, most, 74.0 * unit)
	var wide := minf(room.x * 0.8, room.x - 2.0 * beside)
	out["toast"] = Rect2(room.x * 0.5 - wide * 0.5, top, wide, 66.0 * unit)
	out["place"] = Rect2(maxf(side, 60.0), top + 76.0 * unit, 460.0 * unit, 110.0 * unit)
	# Tips stand over whatever is lowest in the middle.
	var tip := Vector2(minf(720.0 * unit, room.x - 2.0 * side), 56.0 * unit)
	var low: float = (out["inputs"] as Rect2).position.y - gap
	var from := room.x * 0.5 - tip.x * 0.5
	if out.has("nav"): # past a large sat-nav rather than over it
		var past := maxf((out["nav"] as Rect2).end.x, (out["turn"] as Rect2).end.x if out.has("turn") else 0.0) + gap
		from = clampf(from, side, maxf(side, room.x - side - tip.x)) if past + tip.x > room.x - side else maxf(from, past)
	for name: String in ["nav", "turn", "beside", "dial"]:
		if out.has(name) and Rect2(from, 0, tip.x, room.y).intersects(out[name]):
			low = minf(low, (out[name] as Rect2).position.y - gap)
	out["tip"] = Rect2(from, low - tip.y, tip.x, tip.y)
	out["corner"] = Rect2(side, 30.0, 200.0 * unit, 24.0 * unit)
	return out


func _nav_shown() -> bool:
	return _set["minimap"] and _set["hud"] and world is World and nav != null and (not nav_in_car or _set["nav_inside"])


## Directions across the top, when no sat-nav is there to give them.
func _banner_shown() -> bool:
	return _set["route_hints"] and nav != null and (nav.has_route or nav.planning) and not _nav_shown() and not nav_in_car


func _lay_out() -> void:
	var with := {"nav": _nav_shown(), "banner": _banner_shown(), "cards": _cards, "seat": nav_in_car, "turn": _nav_turn, "beside": _nav_beside}
	_at = places(size, _u, float(_set["nav_size"]), with)
	var dial: Rect2 = _at["dial"]
	_dial.size = dial.size
	_dial.position = dial.position
	for c: Control in [_numbers, _speed, _lamps]:
		c.position = dial.get_center()
		c.scale = Vector2.ONE * dial.size.x / (296.0 * _u)
	if _at.has("limit"):
		_limit.position = (_at["limit"] as Rect2).get_center()
	if _map != null and _at.has("nav"):
		var box: Rect2 = _at["nav"]
		_map.u = _u * float(_set["nav_size"])
		_map.warn = _alert()
		_map.show_turns = _set["route_hints"]
		_map.show_limit = _set["speed_limit"]
		_map.words = _u
		_map.card = Rect2((_at["turn"] as Rect2).position - box.position, (_at["turn"] as Rect2).size) if _at.has("turn") else Rect2()
		_map.beside = Rect2((_at["beside"] as Rect2).position - box.position, (_at["beside"] as Rect2).size) if _at.has("beside") else Rect2()
		_map.position = box.position
		if _map.size != box.size:
			_map.size = box.size
		_map.arrange()
	var status: Rect2 = _at["status"]
	_status.position = Vector2(status.position.x, size.y - 34.0)
	_route.position = (_at["route"] as Rect2).position + Vector2((_at["route"] as Rect2).size.x * 0.5, 0.0) if _at.has("route") else Vector2(size.x * 0.5, 26.0)
	_toast.position = Vector2(size.x * 0.5, (_at["toast"] as Rect2).position.y)
	_activity.position = Vector2(size.x - maxf(36.0, (size.x - 2300.0) * 0.5), 34.0)
	_place.position = (_at["place"] as Rect2).position + Vector2(0.0, 72.0 * _u)
	var pedals: Rect2 = _at["inputs"]
	_inputs.position = Vector2(pedals.get_center().x, pedals.end.y)
	_inputs.scale = Vector2.ONE * (pedals.size.x / (400.0 * _u))
	var tip: Rect2 = _at["tip"]
	_tip.position = tip.get_center()
	_corner.position = (_at["corner"] as Rect2).position
	for c: Control in [_backing, _numbers, _speed, _lamps, _limit, _status, _route, _toast, _activity, _place, _inputs, _tip, _corner]:
		c.queue_redraw()


## A dark plate with soft corners, as everything on the display stands on.
func _plate(c: Control, r: Rect2, strength: float = 0.8) -> void:
	c.draw_style_box(NavFace.plate(Color(UiKit.INK, snappedf(strength, 0.02)), 9.0 * _u), r)


func _warn() -> Color:
	return Color(1.0, 0.85, 0.25) if _set["colour_safe"] else UiKit.ACCENT


func _alert() -> Color:
	return Color(0.35, 0.65, 1.0) if _set["colour_safe"] else Color(1.0, 0.2, 0.15)


## Words that can be read over snow as well as over night.
func _words(c: Control, kind: String, at: Vector2, text: String, px: float, colour: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	var f := UiKit.font(kind)
	var s := int(px * _u)
	c.draw_string_outline(f, at, text, align, width, s, int(maxf(4.0, 7.0 * _u)), Color(UiKit.INK, 0.3 * colour.a))
	c.draw_string_outline(f, at, text, align, width, s, int(maxf(3.0, 4.0 * _u)), Color(UiKit.INK, 0.72 * colour.a))
	c.draw_string(f, at, text, align, width, s, colour)


# --- Every frame ---

func _process(dt: float) -> void:
	if hidden_for_photo:
		return
	_step_toast(dt)
	_step_corner()
	var there := vehicle != null and is_instance_valid(vehicle)
	var on: bool = there and _set["hud"]
	for c: Control in [_dial, _numbers, _speed, _lamps]:
		c.visible = on
	if not there:
		return
	if vehicle != _known:
		_meet_vehicle()
	_step_calm(dt)
	if on:
		_step_dial(dt)
		_step_lamps()
	_step_limit(on)
	_step_map(dt, on)
	_step_status(dt, on)
	_step_route()
	_step_activity(dt)
	_step_place(dt)
	_step_tips(dt)
	_inputs.visible = show_inputs
	if show_inputs:
		_inputs.queue_redraw()


## Dims the display on a steady cruise, if the player wants that.
func _step_calm(dt: float) -> void:
	var speed := vehicle.speed
	var gear := driver.gear_label() if driver != null else str(vehicle.gear)
	var busy := absf(speed - _last_speed) > 1.2 or gear != _last_gear or _message_time > 0.0 or absf(speed) < 2.0
	busy = busy or vehicle.out[Vehicle.O_ABS] > 0.5 or vehicle.out[Vehicle.O_TC] > 0.5 or vehicle.out[Vehicle.O_ESC] > 0.5
	busy = busy or (acts != null and acts.current != "") or (nav != null and nav.has_route and nav.turn_dist < 400.0)
	_last_speed = lerpf(_last_speed, speed, clampf(dt * 2.0, 0.0, 1.0))
	_last_gear = gear
	_calm = 0.0 if busy else _calm + dt
	var want := 0.25 if (_set["hud_auto_hide"] and _calm > 6.0) else 1.0
	_fade = move_toward(_fade, want, dt * (0.5 if want < _fade else 4.0))
	for c: CanvasItem in [_dial, _numbers, _speed, _lamps, _limit, _status]:
		c.modulate.a = _fade


# --- The dial ---

func _meet_vehicle() -> void:
	_known = vehicle
	_electric = vehicle.spec.get("electric", false)
	var red := float(vehicle.spec["redline_rpm"])
	_marks.clear()
	if _electric:
		_dial_mat.set_shader_parameter("majors", 10.0)
		_dial_mat.set_shader_parameter("zero", 0.3)
		_dial_mat.set_shader_parameter("red_from", 2.0)
	else:
		_top_rpm = ceilf((red * 1.04) / 1000.0) * 1000.0
		for i in int(_top_rpm / 1000.0) + 1:
			_marks.append(str(i))
		_dial_mat.set_shader_parameter("majors", _top_rpm / 1000.0)
		_dial_mat.set_shader_parameter("zero", 0.0)
		_dial_mat.set_shader_parameter("red_from", red / _top_rpm)
	_dial_mat.set_shader_parameter("hot", _alert())
	_dial_mat.set_shader_parameter("fill_neg", Color(0.35, 0.65, 1.0) if _set["colour_safe"] else UiKit.GOOD)
	_numbers.queue_redraw()
	_shown_speed = -1
	_lamp_state = ""


func _step_dial(dt: float) -> void:
	if _electric:
		var push := float(vehicle.out[Vehicle.O_THROTTLE])
		var back := 0.0
		if absf(vehicle.speed) > 1.5 and push < 0.03:
			back = clampf(0.45 + vehicle.in_brake * 0.55, 0.0, 1.0) * clampf(absf(vehicle.speed) / 8.0, 0.0, 1.0)
		_smooth_power = lerpf(_smooth_power, push - back, clampf(dt * 9.0, 0.0, 1.0))
		_dial_mat.set_shader_parameter("value", 0.3 + _smooth_power * (0.7 if _smooth_power > 0.0 else 0.3))
	else:
		_smooth_rpm = lerpf(_smooth_rpm, vehicle.rpm, clampf(dt * 18.0, 0.0, 1.0))
		var red := float(vehicle.spec["redline_rpm"])
		_dial_mat.set_shader_parameter("value", clampf(_smooth_rpm / _top_rpm, 0.0, 1.0))
		# The shift light flashes quickly when it is time to change up.
		var near := _smooth_rpm > red * 0.955
		_dial_mat.set_shader_parameter("alight", 1.0 if near and fmod(Time.get_ticks_msec() / 1000.0, 0.13) < 0.075 else (0.35 if near else 0.0))
		_dial_mat.set_shader_parameter("boost", clampf(vehicle.out[Vehicle.O_BOOST], 0.0, 1.0) if float(vehicle.spec.get("turbo_gain", 0.0)) > 0.0 else -1.0)
	var now := int(round(vehicle.speed_kmh() * (0.621371 if _set["mph"] else 1.0)))
	if now != _shown_speed or _last_gear != _shown_gear:
		_shown_speed = now
		_shown_gear = _last_gear
		_speed.queue_redraw()


func _draw_numbers() -> void:
	var r := 148.0 * _u * 0.655
	if _electric:
		for m: Array in [[0.0, "REGEN"], [0.3, "0"], [0.65, "50"], [1.0, "100"]]:
			_number_at(float(m[0]), m[1], r, 13.0 if m[1] != "REGEN" else 11.0, UiKit.TEXT)
		return
	var red := float(vehicle.spec["redline_rpm"]) if vehicle != null else 9e9
	for i in _marks.size():
		_number_at(float(i) / maxf(_marks.size() - 1, 1), _marks[i], r, 17.0, _alert() if i * 1000.0 >= red - 1.0 else UiKit.TEXT)


func _number_at(share: float, text: String, r: float, px: float, colour: Color) -> void:
	var a := deg_to_rad(-130.0 + 260.0 * share)
	var at := Vector2(sin(a), -cos(a)) * r
	UiKit.write_mid(_numbers, "num", at.x - 30.0 * _u, at.y, text, int(px * _u), Color(colour, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 60.0 * _u)


func _draw_speed() -> void:
	if _shown_speed < 0:
		return
	var w := 200.0 * _u
	_words(_speed, "num_wide", Vector2(-w * 0.5 - 2.0, 24.0 * _u), str(_shown_speed), 64.0, UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, w)
	UiKit.write_mid(_speed, "strong", -w * 0.5, 45.0 * _u, "mph" if _set["mph"] else "km/h", int(15.0 * _u), Color(UiKit.TEXT, 0.75), HORIZONTAL_ALIGNMENT_CENTER, w)
	var g := _shown_gear
	_words(_speed, "num_wide", Vector2(-w * 0.5, -39.0 * _u), g, 27.0, UiKit.ACCENT_HI, HORIZONTAL_ALIGNMENT_CENTER, w)


# --- Lamps round the dial ---

## vehicle.indicator is -1 left, 1 right, 2 both, 0 none, once the vehicle has it.
func _step_lamps() -> void:
	var o := vehicle.out
	var ind: Variant = vehicle.get("indicator")
	var way := int(ind) if ind != null else 0
	var lit := way != 0 and vehicle.indicator_lit
	var wipers: Variant = vehicle.get("wipers")
	var state := "%d%d%d%d%d%d%s%s%d" % [int(o[Vehicle.O_ABS] > 0.5), int(o[Vehicle.O_TC] > 0.5), int(o[Vehicle.O_ESC] > 0.5), int(vehicle.in_handbrake > 0.1), way if lit else 0, int(wipers != null and float(wipers) > 0.0), driver.range_text() if driver != null else "", driver.auto_mode() if driver != null and driver.autodrive_on else "", int(vehicle.fuel * 40.0) if vehicle.fuel_used else -1]
	if state != _lamp_state:
		_lamp_state = state
		_lamps.set_meta("way", way if lit else 0)
		_lamps.set_meta("wipers", wipers != null and float(wipers) > 0.0)
		_lamps.queue_redraw()


func _draw_lamps() -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var o := vehicle.out
	var x := -57.0 * _u
	for l: Array in [["ABS", Vehicle.O_ABS], ["TC", Vehicle.O_TC], ["ESC", Vehicle.O_ESC]]:
		var on: bool = o[int(l[1])] > 0.5
		var box := Rect2(x, 104.0 * _u, 35.0 * _u, 18.0 * _u)
		if on:
			_lamps.draw_rect(box, _warn())
		UiKit.write_mid(_lamps, "bold", box.position.x, box.get_center().y, l[0], int(12.0 * _u), UiKit.INK if on else Color(UiKit.TEXT, 0.55), HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
		x += 40.0 * _u
	var way: int = _lamps.get_meta("way", 0)
	var green := Color(0.35, 0.65, 1.0) if _set["colour_safe"] else Color(0.3, 0.95, 0.45)
	for side: int in [-1, 1]:
		if way == side or way == 2:
			var c := Vector2(side * 52.0, -49.0) * _u
			_lamps.draw_colored_polygon(PackedVector2Array([c + Vector2(side * 13, 0) * _u, c + Vector2(0, -11) * _u, c + Vector2(0, -5) * _u, c + Vector2(-side * 11, -5) * _u, c + Vector2(-side * 11, 5) * _u, c + Vector2(0, 5) * _u, c + Vector2(0, 11) * _u]), green)
	if vehicle.in_handbrake > 0.1:
		UiIcons.draw(_lamps, "handbrake", Vector2(0, 76.0 * _u), 28.0 * _u, _alert())
	elif _lamps.get_meta("wipers", false):
		UiIcons.draw(_lamps, "wiper", Vector2(0, 76.0 * _u), 24.0 * _u, UiKit.TEXT)
	if vehicle.fuel_used:
		var f := clampf(vehicle.fuel, 0.0, 1.0)
		var tint := _alert() if f < Duty.VERY_LOW else (_warn() if f < Duty.LOW else UiKit.TEXT)
		UiIcons.draw(_lamps, "fuel", Vector2(-50.0, 95.0) * _u, 14.0 * _u, tint)
		_lamps.draw_rect(Rect2(-38.0 * _u, 93.0 * _u, 86.0 * _u, 4.0 * _u), Color(1, 1, 1, 0.2))
		_lamps.draw_rect(Rect2(-38.0 * _u, 93.0 * _u, 86.0 * _u * f, 4.0 * _u), tint)
	# What is driving or changing the car, as plates over the dial.
	var chips: PackedStringArray = []
	if driver != null and driver.autodrive_on:
		chips.append({"full": "AUTODRIVE", "cruise": "CRUISE", "lane": "LANE KEEPING"}.get(driver.auto_mode(), "AUTODRIVE"))
	if driver != null and driver.range_text() != "":
		chips.append(driver.range_text())
	var y := -168.0 * _u
	for t in chips:
		var w := UiKit.text_width("bold", t, int(14.0 * _u)) + 26.0 * _u
		_lamps.draw_rect(Rect2(-w * 0.5, y - 12.0 * _u, w, 24.0 * _u), UiKit.PLATE)
		_lamps.draw_rect(Rect2(-w * 0.5, y + 10.0 * _u, w, 3.0 * _u), UiKit.ACCENT)
		UiKit.write_mid(_lamps, "bold", -w * 0.5, y - 1.0, t, int(14.0 * _u), UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER, w)
		y -= 32.0 * _u


## The speed limit, as the sign at the roadside shows it. Over it, a ring appears round the sign.
func _step_limit(on: bool) -> void:
	var state := 0
	if on and _at.has("limit") and _set["speed_limit"] and nav != null and nav.on_road and nav.cursor.valid():
		var limit := nav.cursor.speed_limit()
		state = int(round(limit * 0.621371 / 5.0)) * 5 if _set["mph"] else int(round(limit / 10.0)) * 10
		if vehicle.speed_kmh() > limit * 1.1 + 3.0:
			state += 1000
	if state != _limit_state:
		_limit_state = state
		_limit.queue_redraw()


func _draw_limit() -> void:
	if _limit_state > 0:
		NavFace.draw_limit(_limit, Vector2.ZERO, 24.0 * _u, _limit_state % 1000, _limit_state >= 1000, _alert())


# --- Map, place and time ---

func _step_map(dt: float, on: bool) -> void:
	var there := _nav_shown() and on
	if there and _map == null:
		_map = NavFace.new()
		_map.is_round = true
		add_child(_map)
		move_child(_map, 0)
		move_child(_backing, 0)
		_map.setup(world, nav, acts)
		_lay_out()
	if nav_in_car != _seated:
		_seated = nav_in_car
		_lay_out()
	if there != _at.has("nav") or _banner_shown() != _at.has("route"):
		_lay_out()
	if _map == null:
		return
	_map.visible = there
	if there:
		_map.vehicle = vehicle
		_map.modulate.a = maxf(_fade, 0.55)
		_map.step(dt)
		if _map.turn_part() != _nav_turn or _map.beside_parts() != _nav_beside:
			_nav_turn = _map.turn_part()
			_nav_beside = _map.beside_parts()
			_lay_out()


func _step_status(dt: float, on: bool) -> void:
	_status_wait -= dt
	if _status_wait > 0.0:
		return
	_status_wait = 0.5
	var text := ""
	if on and _set["clock"] and world != null and "atmosphere" in world and world.atmosphere != null:
		var t := float(world.atmosphere.temperature)
		text = "%s\n%s   %s" % [world.atmosphere.clock(), world.atmosphere.describe(), ("%d°F" % int(round(t * 1.8 + 32.0))) if _set["mph"] else "%d°C" % int(round(t))]
	if text != _status_text:
		_status_text = text
		_status.queue_redraw()
	_backing.modulate = _status.modulate
	_backing.queue_redraw()


## One plate for the place, the time and the weather, no wider than what is written on it.
func _draw_backing() -> void:
	var wide := 0.0
	var box: Rect2 = _at["status"]
	if _status_text != "":
		wide = maxf(UiKit.text_width("num", _status_text.get_slice("\n", 0), int(25.0 * _u)), UiKit.text_width("strong", _status_text.get_slice("\n", 1), int(15.0 * _u)))
	if _map != null and _map.is_visible_in_tree() and _at.has("beside") and _map.beside_width() > 0.0:
		var lines: Rect2 = _at["beside"]
		wide = maxf(wide, _map.beside_width())
		box = lines if _status_text == "" else Rect2(box.position.x, lines.position.y, box.size.x, box.end.y - lines.position.y)
	if wide > 0.0:
		_plate(_backing, Rect2(box.position.x - 9.0 * _u, box.position.y - 3.0 * _u, wide + 20.0 * _u, box.size.y + 8.0 * _u), 0.56)


func _draw_status() -> void:
	if _status_text == "":
		return
	_words(_status, "num", Vector2(0, -20.0 * _u), _status_text.get_slice("\n", 0), 25.0, UiKit.TEXT)
	_words(_status, "strong", Vector2(0, 0), _status_text.get_slice("\n", 1), 15.0, Color(UiKit.TEXT, 0.85))


## Where the plate behind the words beside the round map ends, 0 when there is none.
func words_end() -> float:
	return (_at["beside"] as Rect2).position.x + maxf(_map.beside_width(), (_at["status"] as Rect2).size.x) + 11.0 * _u if _map != null and _map.is_visible_in_tree() and _at.has("beside") and _map.beside_width() > 0.0 else 0.0


## The name of the country, large, when the drive starts and when it changes for good.
func _step_place(dt: float) -> void:
	if world == null or not world.has_method("describe"):
		return
	_place_hold -= dt
	if _place_hold <= 0.0:
		_place_hold = 0.5
		var here := String(world.call("describe", vehicle.global_position)).to_upper()
		if here != _place_name:
			# Twice running, so the edge of a region does not flicker between names.
			if here == _place_next or _place_name == "":
				_place_name = here
				_place_age = 0.0
				_place_line = "%s   %s" % [world.atmosphere.clock(), world.atmosphere.describe()] if "atmosphere" in world and world.atmosphere != null else ""
			else:
				_place_hold = 2.0
			_place_next = here
	if _place_age < 6.0:
		_place_age += dt
		_place.queue_redraw()


func _draw_place() -> void:
	if _place_age >= 5.6 or not _set["hud"]:
		return
	var a := smoothstep(0.2, 0.9, _place_age) * (1.0 - smoothstep(4.6, 5.5, _place_age))
	var grow := 1.0 - pow(1.0 - clampf(_place_age / 1.1, 0.0, 1.0), 3.0)
	var w := maxf(UiKit.text_width("wide", _place_name, int(54.0 * _u)) + 40.0, 330.0 * _u)
	_place.draw_line(Vector2(0, 0), Vector2(w * grow, 0), Color(UiKit.TEXT, 0.7 * a), 2.0)
	var sun := Vector2(w * grow, 0)
	_place.draw_circle(sun, 13.0 * _u, Color(UiKit.ACCENT, 0.25 * a), true, -1.0, true)
	_place.draw_circle(sun, 5.0 * _u, Color(UiKit.ACCENT_HI, a), true, -1.0, true)
	_words(_place, "wide", Vector2(-3.0 - (1.0 - grow) * 24.0, -14.0 * _u), _place_name, 54.0, Color(UiKit.TEXT, a))
	_words(_place, "strong", Vector2(0, 28.0 * _u), _place_line, 17.0, Color(UiKit.TEXT, a * 0.9))


# --- Directions ---

func _step_route() -> void:
	var text := ""
	if _banner_shown():
		if nav.has_route:
			var how_far := Activities.distance_text(nav.turn_dist) if nav.turn_dist > 15.0 and nav.turn_way != 3 else ""
			text = "%d|%s|%s|%s" % [nav.turn_way, how_far, nav.turn, ("%s to %s" % [Activities.distance_text(nav.remaining), nav.dest_name]) if nav.turn_way != 2 else ""]
		else:
			text = "9||Working out the way|"
	if text != _route_text:
		_route_text = text
		_route.queue_redraw()


func _draw_route() -> void:
	if _route_text == "":
		return
	var p := _route_text.split("|")
	var h := 74.0 * _u
	var most := (_at["route"] as Rect2).size.x if _at.has("route") else 600.0 * _u
	var far_w := UiKit.write_units(_route, 0.0, 0.0, p[1], int(30.0 * _u), UiKit.TEXT, true) + 20.0 * _u if p[1] != "" else 0.0
	var fit := maxf(far_w + UiKit.text_width("strong", p[2], int(20.0 * _u)), UiKit.text_width("body", p[3], int(15.0 * _u)))
	var w := minf(h + fit + 34.0 * _u, most)
	var x := -w * 0.5
	var room := w - h - 24.0 * _u
	_plate(_route, Rect2(x, 0, w, h), 0.86)
	var c := Vector2(x + h * 0.54, h * 0.5)
	if p[0] == "9":
		UiIcons.draw(_route, "route", c, h * 0.5, UiKit.ACCENT_HI)
	else:
		var way := int(p[0])
		TurnSign.draw(_route, c, h * 0.74, {"way": way, "out": way * PI * 0.5 if absi(way) == 1 else 0.0, "side": RoadCursor.side}, UiKit.ACCENT, Color(UiKit.TEXT, 0.3))
	var tx := x + h + 8.0 * _u
	var line_y := (27.0 if p[3] != "" else 37.0) * _u
	UiKit.write_units(_route, tx, line_y, p[1], int(30.0 * _u), UiKit.TEXT)
	UiKit.write_mid(_route, "strong", tx + far_w, line_y, p[2], int(20.0 * _u), UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, room - far_w)
	UiKit.write_mid(_route, "body", tx, 56.0 * _u, p[3], int(15.0 * _u), UiKit.DIM, HORIZONTAL_ALIGNMENT_LEFT, room)


# --- Messages ---

func _step_toast(dt: float) -> void:
	if _message_time > 0.0:
		_message_time = maxf(0.0, _message_time - dt)
		_message_age += dt
		_toast.queue_redraw()
		_toast_drawn = true
	elif _toast_drawn:
		_toast_drawn = false
		_toast.queue_redraw()


func _draw_toast() -> void:
	if _message_time <= 0.0:
		return
	var a := clampf(_message_time / 0.35, 0.0, 1.0)
	var open := 1.0 - pow(1.0 - clampf(_message_age / 0.28, 0.0, 1.0), 3.0)
	var px := int(19.0 * _u)
	var room := (_at["toast"] as Rect2).size.x - 48.0 * _u
	var lines := _two_lines(_message, px, room)
	var tw := 0.0
	for l in lines:
		tw = maxf(tw, UiKit.text_width("strong", l, px))
	if tw > room:
		px = maxi(int(px * room / tw), 9)
		tw = room
	var w := (tw + 48.0 * _u) * open
	var h := (40.0 if lines.size() < 2 else 66.0) * _u
	_plate(_toast, Rect2(-w * 0.5, 0, w, h), 0.84 * a)
	_toast.draw_rect(Rect2(-w * 0.5 + 16.0 * _u * open, h - 3.0 * _u, w - 32.0 * _u * open, 2.0 * _u), Color(UiKit.ACCENT, a))
	if open > 0.75:
		for i in lines.size():
			UiKit.write_mid(_toast, "strong", -room * 0.5, h * 0.5 - 1.0 + (i - (lines.size() - 1) * 0.5) * 25.0 * _u, lines[i], px, Color(UiKit.TEXT, a * (open - 0.75) * 4.0), HORIZONTAL_ALIGNMENT_CENTER, room)


## Broken at the space nearest the middle when it is too long for one line.
static func _two_lines(text: String, px: int, room: float) -> PackedStringArray:
	if UiKit.text_width("strong", text, px) <= room:
		return PackedStringArray([text])
	var best := -1
	for i in text.length():
		if text[i] == " " and (best < 0 or absi(i * 2 - text.length()) < absi(best * 2 - text.length())):
			best = i
	return PackedStringArray([text]) if best < 0 else PackedStringArray([text.left(best), text.substr(best + 1)])


# --- Activities ---

func _step_activity(dt: float) -> void:
	_job = NavFace.job_card(acts)
	var text := "%s|%s" % [_job.get("title", ""), _job.get("line", "")]
	_job_age = 0.0 if text != _job_text else _job_age + dt
	_job_text = text
	var on := acts != null and (acts.current != "" or acts.drift_score > 60.0 or acts.drift_show > 0.0 or not acts.zone.is_empty() or not acts.lap.is_empty() or _job_shown())
	if on or _act_drawn:
		_activity.queue_redraw()
	_act_drawn = on
	var cards := 0
	if on:
		cards = int(_job_shown()) + int(acts.current == "trial" and float(acts.trial.get("countdown", 0.0)) <= 0.5) + int(not acts.lap.is_empty()) + int(not acts.zone.is_empty())
	if cards != _cards:
		_cards = cards
		_lay_out()


## The whole job card stands there when something about it has changed; after that the sat-nav's line is enough.
func _job_shown() -> bool:
	return not _job.is_empty() and (_job_age < 12.0 or not _at.has("nav"))


func _draw_activity() -> void:
	if acts == null:
		return
	var y := 0.0
	if _job_shown():
		var left: Variant = _job.get("time_left")
		var figure := String(left) if left is String else (Activities.clock(float(left)) if left != null else "")
		y = _card(y, String(_job.get("icon", "box")), String(_job.get("title", "JOB")).to_upper(), String(_job.get("line", "")), String(_job.get("sub", "")) if String(_job.get("sub", "")) != "" else String(_job.get("pay_text", "")), figure, float(_job.get("share", -1.0)))
	if acts.current == "trial":
		if float(acts.trial["countdown"]) > 0.5:
			_draw_countdown(float(acts.trial["countdown"]) - 0.5)
		else:
			y = _draw_trial(y)
	if not acts.lap.is_empty():
		var l := acts.lap
		var best := float(l["best"])
		var last := float(l["last"])
		var running := float(l["time"]) >= 0.0
		var line := ("Best %s" % Activities.clock(best)) if best > 0.0 else ("First lap" if running else "Cross the line to start")
		y = _card(y, "stopwatch", "LAP %d" % (int(l["count"]) + 1), line, ("Last %s" % Activities.clock(last)) if last > 0.0 else String(l["name"]), Activities.clock(maxf(float(l["time"]), 0.0)), float(l["share"]) if running else 0.0)
	if not acts.zone.is_empty():
		var best := float(acts.zone["best"])
		var total := float(acts.zone["total"]) + acts.drift_score
		y = _card(y, "star", "DRIFT ZONE", "Best %d" % int(best) if best > 0.0 else "No score yet", "", str(int(total)), clampf(total / best, 0.0, 1.0) if best > 0.0 else -1.0)
	if acts.drift_score > 60.0 or acts.drift_show > 0.0:
		var live := acts.drift_score > 60.0
		var n := str(int(acts.drift_score if live else acts.drift_last))
		var at := Vector2(size.x * 0.5 - _activity.position.x, size.y * 0.27 - _activity.position.y)
		var c := UiKit.ACCENT_HI if live else UiKit.TEXT
		_words(_activity, "num_wide", at + Vector2(-200.0 * _u, 0), n, 56.0, c, HORIZONTAL_ALIGNMENT_CENTER, 400.0 * _u)
		_words(_activity, "bold", at + Vector2(-200.0 * _u, 26.0 * _u), "SLIDE" if live else "SLIDE SCORED", 16.0, UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 400.0 * _u)


## A plate at the top right: icon, name, two lines and one large figure. share draws a line of progress.
func _card(y: float, icon: String, head: String, line: String, sub: String, figure: String, share: float) -> float:
	var w := 380.0 * _u
	var h := 84.0 * _u
	var x := -w
	var room := w - 66.0 * _u - UiKit.text_width("num", figure, int(34.0 * _u)) - 34.0 * _u
	# Long lines are written smaller first, then on two lines, and only then cut.
	var px := int(18.0 * _u)
	var long := UiKit.text_width("strong", line, px)
	var more := ""
	if long > room:
		px = maxi(int(px * room / long), int(15.0 * _u))
		var words := line.split(" ")
		var first := ""
		var n := 0
		while n < words.size() and (n == 0 or UiKit.text_width("strong", first + " " + words[n], px) <= room):
			first += (" " if n > 0 else "") + words[n]
			n += 1
		more = UiKit.fitted("strong", " ".join(words.slice(n)), px, room) if n < words.size() else ""
		line = UiKit.fitted("strong", first, px, room)
	var down := 20.0 * _u if more != "" else 0.0
	h += down
	_plate(_activity, Rect2(x, y, w, h))
	UiIcons.draw(_activity, icon, Vector2(x + 34.0 * _u, y + h * 0.5), 34.0 * _u, UiKit.ACCENT_HI)
	var tx := x + 66.0 * _u
	var fw := UiKit.text_width("num", figure, int(34.0 * _u))
	UiKit.write_mid(_activity, "bold", tx, y + 19.0 * _u, head, int(14.0 * _u), UiKit.ACCENT_HI)
	UiKit.write_mid(_activity, "strong", tx, y + (42.0 if sub != "" else 50.0) * _u, line, px, UiKit.TEXT)
	if more != "":
		UiKit.write_mid(_activity, "strong", tx, y + (62.0 if sub != "" else 70.0) * _u, more, px, UiKit.TEXT)
	if sub != "":
		UiKit.write_mid(_activity, "body", tx, y + 64.0 * _u + down, sub, int(14.0 * _u), UiKit.DIM, HORIZONTAL_ALIGNMENT_LEFT, room)
	UiKit.write_mid(_activity, "num", -fw - 18.0 * _u, y + h * 0.5, figure, int(34.0 * _u), UiKit.TEXT)
	if share >= 0.0:
		var bar := Rect2(x + 66.0 * _u, y + h - 9.0 * _u, w - 84.0 * _u, 3.0 * _u)
		_activity.draw_rect(bar, Color(1, 1, 1, 0.15))
		_activity.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), UiKit.ACCENT)
	return y + h + 8.0 * _u


func _draw_trial(y: float) -> float:
	var t := acts.trial
	var done := 1.0 - clampf(float(t["left"]) / maxf(float(t["length"]), 1.0), 0.0, 1.0)
	var best := float(t["best"])
	return _card(y, "stopwatch", "TIME TRIAL", "%s to go" % Activities.distance_text(float(t["left"])), "Best %s" % Activities.clock(best) if best > 0.0 else "First run", Activities.clock(float(t["time"])), done)


func _draw_countdown(left: float) -> void:
	var at := Vector2(size.x * 0.5 - _activity.position.x, size.y * 0.42 - _activity.position.y)
	var part := fmod(left, 1.0)
	var px := 150.0 + 50.0 * part * part
	_words(_activity, "num_wide", at + Vector2(-300.0 * _u, 0), str(int(ceil(left))), px, Color(UiKit.ACCENT_HI, clampf(part * 3.0, 0.3, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 600.0 * _u)


# --- Tips for a first drive ---

func _step_tips(dt: float) -> void:
	if _tip_at < 0:
		return
	_tip_age += dt
	if _tip_at == 0 and _tip_age > 2.5 and vehicle.speed_kmh() > 25.0:
		_tip_age = maxf(_tip_age, TIP_TIME)
	if _tip_age > TIP_TIME + 0.4:
		_tip_age = 0.0
		_tip_at += 1
		if _tip_at >= TIPS.size():
			_tip_at = -1
			if not Settings.sandbox:
				Settings.put_base("ui/first_run", false)
	_tip.queue_redraw()


func _draw_tip() -> void:
	if _tip_at < 0:
		return
	var a := smoothstep(0.3, 0.7, _tip_age) * (1.0 - smoothstep(TIP_TIME, TIP_TIME + 0.35, _tip_age))
	var row: Array = TIPS[_tip_at]
	var pad := UiNav.device == "pad"
	var px := int(20.0 * _u)
	var g := 32.0 * _u
	var labels: Array = []
	var total := UiKit.text_width("strong", row[2], px) + 18.0 * _u
	for k: String in row[1 if pad else 0]:
		var name := k if pad else "key:" + Controls.key_text(k.substr(4)).get_slice(" or ", 0)
		labels.append(name)
		total += maxf(UiKit.text_width("bold", name.substr(4).to_upper(), int(g * 0.56)) + g * 0.5, g) + 6.0 * _u
	_tip.modulate.a = a
	_plate(_tip, Rect2(-total * 0.5 - 22.0 * _u, -28.0 * _u, total + 44.0 * _u, 56.0 * _u))
	var x := -total * 0.5
	for name: String in labels:
		x += UiNav.draw_glyph(_tip, x, 0.0, name, g) + 6.0 * _u
	UiKit.write_mid(_tip, "strong", x + 12.0 * _u, 0.0, row[2], px, UiKit.TEXT)


# --- Pedals, steering and figures for checking ---

func _step_corner() -> void:
	var text := ("%d fps" % Engine.get_frames_per_second()) if show_fps else ""
	for l in info_lines:
		text += ("\n" if text != "" else "") + l
	if text != _corner_text:
		_corner_text = text
		_corner.queue_redraw()


func _draw_corner() -> void:
	var y := 14.0 * _u
	for l in _corner_text.split("\n", false):
		_words(_corner, "strong", Vector2(0, y), l, 15.0, UiKit.TEXT)
		y += 21.0 * _u


func _draw_inputs() -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var w := 400.0 * _u
	var h := 92.0 * _u
	var x := -w * 0.5
	var y := -h
	_plate(_inputs, Rect2(x, y, w, h), 0.74)
	var safe: bool = _set["colour_safe"]
	var pedals := [["T", vehicle.in_throttle, Color(0.35, 0.65, 1.0) if safe else UiKit.GOOD], ["B", vehicle.in_brake, Color(1.0, 0.6, 0.1) if safe else UiKit.BAD], ["C", vehicle.in_clutch, Color(0.8, 0.8, 0.85)]]
	for i in 3:
		var r := Rect2(x + (16.0 + i * 28.0) * _u, y + 12.0 * _u, 20.0 * _u, 54.0 * _u)
		_inputs.draw_rect(r, Color(1, 1, 1, 0.12))
		var part := r.size.y * float(pedals[i][1])
		_inputs.draw_rect(Rect2(r.position.x, r.end.y - part, r.size.x, part), pedals[i][2])
		UiKit.write_mid(_inputs, "bold", r.position.x, r.end.y + 13.0 * _u, pedals[i][0], int(12.0 * _u), UiKit.DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	var bx := x + 116.0 * _u
	var bw := w - 134.0 * _u
	UiKit.write_mid(_inputs, "body", bx, y + 16.0 * _u, "Steering", int(13.0 * _u), UiKit.DIM)
	UiKit.write_mid(_inputs, "body", bx, y + 16.0 * _u, Controls.level_name(), int(13.0 * _u), UiKit.DIM, HORIZONTAL_ALIGNMENT_RIGHT, bw)
	_inputs.draw_rect(Rect2(bx, y + 28.0 * _u, bw, 7.0 * _u), Color(1, 1, 1, 0.14))
	_inputs.draw_rect(Rect2(bx + bw * (0.5 + vehicle.in_steer * 0.5) - 3.0 * _u, y + 24.0 * _u, 6.0 * _u, 15.0 * _u), UiKit.TEXT)
	if driver != null and Controls.has_wheel():
		var clipping := driver.ffb.clipping > 0.3
		UiKit.write_mid(_inputs, "body", bx, y + 54.0 * _u, "Wheel force" + (", at its limit" if clipping else ""), int(13.0 * _u), UiKit.DIM)
		_inputs.draw_rect(Rect2(bx, y + 66.0 * _u, bw, 7.0 * _u), Color(1, 1, 1, 0.14))
		_inputs.draw_rect(Rect2(bx + bw * 0.5, y + 66.0 * _u, bw * 0.5 * driver.ffb.force, 7.0 * _u).abs(), _alert() if clipping else _warn())
