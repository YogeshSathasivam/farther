extends Node
## Saved player settings. Read with Settings.v("section/key"), write with Settings.put().

signal changed(key: String)

const PATH := "user://settings.cfg"

const DEFAULTS: Dictionary = {
	# Graphics
	"graphics/preset": "high", # low, medium, high, ultra, cinematic
	"graphics/fullscreen": true,
	"graphics/vsync": true,
	"graphics/max_fps": 0,
	"graphics/render_scale": 1.0,
	"graphics/upscaler": "auto", # auto, off, fsr2, metalfx
	"graphics/fov": 62.0,
	"graphics/motion_blur": true,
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
	"drive/camera": 0,
	"drive/vehicle": "coupe",
	"drive/paint": -1,
	# Controls
	"controls/level": "auto", # auto, keyboard, gamepad, wheel
	"controls/key_steer_speed": 1.0,
	"controls/simulated_wheel": false,
	"wheel/range": 900,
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
	"audio/music_folder": "", # empty = the game's own music folder
	"audio/music_shuffle": true,
	# Interface
	"ui/hud": true,
	"ui/minimap": true,
	"ui/input_display": false,
	"ui/first_run": true,
}

var _values: Dictionary = {}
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
		for key: String in DEFAULTS:
			var parts := key.split("/")
			if cfg.has_section_key(parts[0], parts[1]):
				var value: Variant = cfg.get_value(parts[0], parts[1])
				var want := typeof(DEFAULTS[key])
				var got := typeof(value)
				if got == want or (got in [TYPE_INT, TYPE_FLOAT] and want in [TYPE_INT, TYPE_FLOAT]):
					_values[key] = value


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


func v(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func put(key: String, value: Variant) -> void:
	if _values.get(key) == value:
		return
	_values[key] = value
	_dirty = true
	changed.emit(key)


func reset_section(section: String) -> void:
	for key: String in DEFAULTS:
		if key.begins_with(section + "/"):
			put(key, DEFAULTS[key])


func save() -> void:
	if not _dirty or sandbox:
		return
	var cfg := ConfigFile.new()
	for key: String in _values:
		var parts := key.split("/")
		cfg.set_value(parts[0], parts[1], _values[key])
	cfg.save(PATH)
	_dirty = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		save()
