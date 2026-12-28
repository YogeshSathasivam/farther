extends Node
## Saved player settings. Read with Settings.v("section/key"), write with Settings.put().

signal changed(key: String)

const PATH := "user://settings.cfg"
const FILE_VERSION := 2 # of the file. Before 2 it held every default as well, so what a default was cannot be told from a choice
const NEW_DEFAULTS := ["graphics/motion_blur"] # with 2: the old value is not taken over

const DEFAULTS: Dictionary = {
	# Graphics
	"graphics/preset": "high", # low, medium, high, ultra, cinematic
	"graphics/fullscreen": true,
	"graphics/vsync": true,
	"graphics/max_fps": 0,
	"graphics/render_scale": 1.0,
	"graphics/auto_scale": true, # choose the sharpness from the size of the screen and the quality level
	"graphics/upscaler": "auto", # auto, off, fsr1, fsr2, metalfx, metalfx_temporal
	"graphics/smoothing": "auto", # edges: auto, off, fast, best
	"graphics/chosen": false, # true once the first drive has picked a quality level
	"graphics/fov": 62.0,
	"graphics/motion_blur": false,
	"graphics/mirrors": true, # a live picture in the mirrors from the driver's seat
	"graphics/draw_distance": 1.0,
	"graphics/auto_adapt": true,
	# Driving
	"drive/units": "kmh",
	"drive/abs": 1.0,
	"drive/tc": 1.0,
	"drive/esc": 1.0,
	"drive/assists_follow_vehicle": true,
	"drive/gearbox": "auto", # auto, manual, manual_clutch
	"drive/allow_stall": false,
	"drive/steer_assist": true,
	"drive/trailer_help": true, # reversing a trailer on keys or a gamepad: steer where the trailer should go
	"drive/hill_hold": true,
	"drive/camera": 0,
	"drive/vehicle": "coupe",
	"drive/paint": -1, # -1 = the colour it left the factory in; this and the next lines are kept per vehicle
	"drive/finish": -1,
	"drive/two_tone": -1,
	"drive/stripe": -1,
	"drive/rim_style": 0,
	"drive/rim_colour": -1,
	"drive/caliper": -1,
	"drive/spoiler": 0,
	"drive/tint": 1,
	"drive/ride_height": 0.0,
	"drive/plate": "",
	"drive/trim": -1,
	"drive/steer_rotation": 0, # degrees of wheel rotation lock to lock; 0 = as the vehicle was built
	"drive/autodrive_style": "normal", # relaxed, normal, brisk
	"drive/fuel": false, # fuel is used in free drive too; the career always does
	"career/fuel": true, # what the career looks after besides the driving; each can be left out
	"career/wear": true,
	"career/breaks": true,
	"drive/autodrive_mode": "full", # full, cruise (speed only), lane (steering only)
	# Controls
	"controls/level": "auto", # auto, keyboard, gamepad, wheel
	"controls/key_steer_speed": 1.0,
	"controls/simulated_wheel": false,
	"mouse/look": "free", # free: moving the mouse looks round; hold: only with a button held down
	"mouse/speed": 1.0,
	"mouse/invert": false,
	"mouse/return": true, # the view glides back to the road when the mouse is left alone on the move
	"wheel/range": 900, # degrees the player's own wheel turns from stop to stop
	"wheel/range_by_game": true, # set that to suit each vehicle, on wheels that let us
	"wheel/middle": 1.0, # how quickly the car answers near the middle of the wheel; 1 = evenly all the way
	"wheel/ffb_gain": 0.7,
	"wheel/ffb_invert": false,
	"wheel/ffb_road": 0.6,
	"wheel/ffb_damper": 0.3,
	"wheel/ffb_min_force": 0.04,
	"wheel/ffb_soft_lock": true,
	"wheel/steer_axis": 0,
	"wheel/throttle_axis": -1, # -1 = the usual place for this system
	"wheel/brake_axis": -1,
	"wheel/clutch_axis": -1,
	"wheel/throttle_invert": true,
	"wheel/brake_invert": true,
	"wheel/clutch_invert": true,
	"wheel/brake_gamma": 1.6,
	"wheel/steer_deadzone": 0.0,
	"wheel/btn_shift_up": 4,
	"wheel/btn_shift_down": 5,
	"wheel/btn_handbrake": 2,
	"wheel/btn_camera": 3,
	"wheel/btn_horn": 10,
	"wheel/btn_lights": 11,
	"wheel/btn_reset": 8,
	"wheel/btn_menu": 9,
	"wheel/btn_autodrive": 1,
	"wheel/btn_look_left": 7,
	"wheel/btn_look_right": 6,
	"wheel/btn_low_range": 0,
	"wheel/btn_range": -1, # high or low range of a lorry's gears; with a gear lever the paddles do it too
	"wheel/btn_use": 0,
	"wheel/btn_indicator_left": 20,
	"wheel/btn_indicator_right": 19,
	"wheel/btn_wipers": 23,
	"wheel/btn_gear_1": 12,
	"wheel/btn_reverse": 18,
	"wheel/has_shifter": "auto", # auto, yes, no
	"wheel/tested": false,
	# World
	"world/seed": 20261224,
	"world/start": -1, # kind of place to start in, -1 = anywhere
	"world/time": 9.5,
	"world/time_speed": 12.0, # game minutes per real minute
	"world/weather": "dynamic", # dynamic, clear, cloudy, rain, storm, fog, snow
	"world/season": "summer",
	"world/hilliness": 1.0,
	"world/road_twist": 1.0,
	# Traffic
	"traffic/preset": "realistic",
	"people/density": "normal", # people in the streets: off, low, normal, busy
	"traffic/density": 0.5,
	"traffic/oncoming": 0.5,
	"traffic/speed": 1.0,
	"traffic/aggression": 0.3,
	"traffic/trucks": 0.15,
	"traffic/variety": 1.0,
	"traffic/parked": 0.5,
	"traffic/law_abiding": 0.85,
	"traffic/breakdowns": 0.1,
	"traffic/overtaking": true,
	"traffic/collisions": true,
	"traffic/adapt_to_place": true,
	"traffic/adapt_to_time": true,
	"traffic/side": "right", # which side of the road everyone drives on
	"traffic/react": true, # traffic moves over for the horn and flashed lights
	"traffic/roadworks": 0.1,
	# Sound
	"audio/master": 0.8,
	"audio/engine": 0.8,
	"audio/tyres": 0.7,
	"audio/wind": 0.6,
	"audio/ambient": 0.6,
	"audio/traffic": 0.6,
	"audio/music": 0.6,
	"audio/ui": 0.7,
	"audio/menu_music": true, # quiet generated chords behind the menus when no music of your own is playing
	"audio/music_folder": "", # empty = the game's own music folder
	"audio/music_shuffle": true,
	# Interface
	"ui/hud": true,
	"ui/minimap": true,
	"ui/nav_size": 1.0, # of the sat-nav in the corner
	"ui/nav_north_up": false,
	"ui/nav_inside": false, # keep it in the driver's seat too, where the car's own screen shows the way
	"ui/map_colours": "auto", # auto, day, night
	"ui/input_display": false,
	"ui/first_run": true,
	"ui/told_range": false, # how a lorry's two ranges of gears work
	"ui/told_lever": false, # that a gear lever needs the manual gearbox
	"ui/hud_auto_hide": false,
	"ui/speed_limit": true,
	"ui/clock": true,
	"ui/route_hints": true,
	"ui/text_scale": 1.0,
	"ui/colour_safe": false,
	"ui/camera_shake": 1.0,
	# New versions of the game
	"updates/check": true, # look for one at every start
	"updates/skipped": "", # the version the player does not want
	# Keys: 0 = the usual key
	"keys/throttle": 0,
	"keys/use": 0,
	"keys/brake": 0,
	"keys/steer_left": 0,
	"keys/steer_right": 0,
	"keys/handbrake": 0,
	"keys/shift_up": 0,
	"keys/shift_down": 0,
	"keys/camera": 0,
	"keys/reset": 0,
	"keys/lights": 0,
	"keys/horn": 0,
	"keys/autodrive": 0,
	"keys/map": 0,
	"keys/menu": 0,
	"keys/look_left": 0,
	"keys/look_right": 0,
	"keys/look_back": 0,
	"keys/low_range": 0,
	"keys/range": 0,
	"keys/photo": 0,
	"keys/hud": 0,
	"keys/next_vehicle": 0,
	"keys/time_forward": 0,
	"keys/weather_next": 0,
	"keys/music": 0,
	"keys/music_next": 0,
	"keys/activities": 0,
	"keys/indicator_left": 0,
	"keys/indicator_right": 0,
	"keys/hazards": 0,
	"keys/wipers": 0,
	"keys/autodrive_mode": 0,
}

## Settings that could go further in an older version. What was stored then is brought into these limits.
const RANGES := {"controls/key_steer_speed": [0.5, 1.6]}

## Settings a vehicle may have its own value for.
const PER_VEHICLE: Array[String] = ["drive/steer_rotation", "wheel/ffb_gain", "controls/key_steer_speed", "drive/abs", "drive/tc", "drive/esc", "drive/gearbox", "drive/camera",
	"drive/paint", "drive/finish", "drive/two_tone", "drive/stripe", "drive/rim_style", "drive/rim_colour", "drive/caliper", "drive/spoiler", "drive/tint", "drive/ride_height", "drive/plate", "drive/trim"]
var _values: Dictionary = {}
var _own: Dictionary = {} # vehicle id -> {key: value}
## The vehicle being driven. Its own values, where it has any, are what v() returns.
var current_vehicle := ""
var _dirty := false
var sandbox := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_values = DEFAULTS.duplicate()
	# Automated runs and tests use the defaults and leave the player's settings alone.
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("res://tests/") or arg.begins_with("--shots") or arg.begins_with("--quit") or arg == "--defaults":
			sandbox = true
	var cfg := ConfigFile.new()
	if not sandbox and cfg.load(PATH) == OK:
		read(cfg)

	# For automated runs: --set=traffic/roadworks=1,traffic/density=0.8 (never saved).
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--set="):
			for pair in arg.substr(6).split(",", false):
				var kv := pair.split("=")
				if kv.size() == 2 and DEFAULTS.has(kv[0]):
					var d: Variant = DEFAULTS[kv[0]]
					match typeof(d):
						TYPE_BOOL: _values[kv[0]] = kv[1] in ["1", "true", "on", "yes"]
						TYPE_INT: _values[kv[0]] = int(kv[1])
						TYPE_FLOAT: _values[kv[0]] = float(kv[1])
						_: _values[kv[0]] = kv[1]


## Takes over what a settings file says, also one written by an older version.
func read(cfg: ConfigFile) -> void:
	var old := int(cfg.get_value("file", "version", 1)) < FILE_VERSION
	for key: String in DEFAULTS:
		if old and key in NEW_DEFAULTS:
			_dirty = true
			continue
		var parts := key.split("/")
		if cfg.has_section_key(parts[0], parts[1]):
			var value: Variant = cfg.get_value(parts[0], parts[1])
			var want := typeof(DEFAULTS[key])
			var got := typeof(value)
			if got == want or (got in [TYPE_INT, TYPE_FLOAT] and want in [TYPE_INT, TYPE_FLOAT]):
				_values[key] = _within(key, value)
	for section in cfg.get_sections():
		if section.begins_with("vehicle."):
			var own := {}
			for k in cfg.get_section_keys(section):
				var key := String(k).replace(".", "/")
				if PER_VEHICLE.has(key):
					own[key] = _within(key, cfg.get_value(section, k))
			if not own.is_empty():
				_own[section.substr(8)] = own


static func _within(key: String, value: Variant) -> Variant:
	if RANGES.has(key) and typeof(value) in [TYPE_INT, TYPE_FLOAT]:
		return clampf(value, RANGES[key][0], RANGES[key][1])
	return value


func v(key: String) -> Variant:
	if current_vehicle != "" and _own.has(current_vehicle) and _own[current_vehicle].has(key):
		return _own[current_vehicle][key]
	return _values.get(key, DEFAULTS.get(key))


## The value for everything that has no value of its own.
func base(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func put(key: String, value: Variant) -> void:
	if current_vehicle != "" and _own.has(current_vehicle) and _own[current_vehicle].has(key):
		put_own(current_vehicle, key, value)
		return
	put_base(key, value)


func put_base(key: String, value: Variant) -> void:
	if _values.get(key) == value:
		return
	_values[key] = value
	_dirty = true
	changed.emit(key)


func has_own(vehicle: String, key: String) -> bool:
	return _own.has(vehicle) and _own[vehicle].has(key)


## What a vehicle uses: its own value, or the general one.
func for_vehicle(vehicle: String, key: String) -> Variant:
	if has_own(vehicle, key):
		return _own[vehicle][key]
	return base(key)


func put_own(vehicle: String, key: String, value: Variant) -> void:
	if not PER_VEHICLE.has(key):
		return
	if not _own.has(vehicle):
		_own[vehicle] = {}
	if _own[vehicle].get(key) == value:
		return
	_own[vehicle][key] = value
	_dirty = true
	if vehicle == current_vehicle:
		changed.emit(key)


func clear_own(vehicle: String, key: String = "") -> void:
	if not _own.has(vehicle):
		return
	var keys: Array = _own[vehicle].keys() if key == "" else [key]
	for k: String in keys:
		_own[vehicle].erase(k)
	_dirty = true
	if vehicle == current_vehicle:
		for k: String in keys:
			changed.emit(k)


## Call when the player gets into a vehicle, so its own values take effect.
func set_vehicle(vehicle: String) -> void:
	if vehicle == current_vehicle:
		return
	current_vehicle = vehicle
	for key in PER_VEHICLE:
		changed.emit(key)


func reset_section(section: String) -> void:
	for key: String in DEFAULTS:
		if key.begins_with(section + "/"):
			put_base(key, DEFAULTS[key])


func save() -> void:
	if not _dirty or sandbox:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("file", "version", FILE_VERSION)
	for key: String in _values:
		var parts := key.split("/")
		cfg.set_value(parts[0], parts[1], _values[key])
	for vehicle: String in _own:
		for key: String in _own[vehicle]:
			cfg.set_value("vehicle." + vehicle, key.replace("/", "."), _own[vehicle][key])
	cfg.save(PATH)
	_dirty = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		save()
