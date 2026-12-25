class_name SettingsMenu
extends UiPages
## Every option in the game, in pages. Each line is changed with left and right; the
## panel beside the list explains the one that is chosen.

signal open_wheel_test

const PAGES := ["Driving", "This vehicle", "Controls", "Wheel", "World", "Traffic", "Graphics", "Sound", "Interface"]
const PAGE_ICONS := ["driving", "body", "controls", "wheel", "world", "traffic", "graphics", "sound", "interface"]
const SECTIONS := {"Driving": ["drive"], "Controls": ["controls", "mouse", "keys"], "Wheel": ["wheel"], "World": ["world"], "Traffic": ["traffic"], "Graphics": ["graphics"], "Sound": ["audio"], "Interface": ["ui", "updates"]}
const ACTION_NAMES := {
	"throttle": "Accelerate", "brake": "Brake and reverse", "steer_left": "Steer left", "steer_right": "Steer right",
	"handbrake": "Handbrake", "shift_up": "Gear up", "shift_down": "Gear down", "camera": "Change view",
	"reset": "Back on the road", "lights": "Headlights", "full_beam": "Full beam", "horn": "Horn", "autodrive": "Autodrive on or off",
	"autodrive_mode": "Autodrive mode", "map": "Map", "activities": "Things to do", "menu": "Pause",
	"look_left": "Look left", "look_right": "Look right", "look_back": "Look behind", "low_range": "Low range, or hitch a trailer",
	"photo": "Photo mode", "hud": "Input display", "next_vehicle": "Next vehicle", "time_forward": "Move time on",
	"weather_next": "Next weather", "music": "Music play or pause", "music_next": "Next song",
	"indicator_left": "Indicate left", "indicator_right": "Indicate right", "hazards": "Hazard lights", "wipers": "Wipers",
}
const GEARBOXES := [["auto", "Automatic"], ["manual", "Manual"], ["manual_clutch", "Manual + clutch"]]
const STARTS := [[-1, "Anywhere"], [0, "Hills"], [1, "Forest"], [2, "Mountains"], [3, "Desert"], [4, "Coast"], [5, "Farmland"], [8, "A village"], [6, "A town"], [7, "A city"], [9, "A race circuit"], [10, "An airfield"], [11, "A quarry"]]
const WEATHERS := [["dynamic", "Changing"], ["clear", "Clear"], ["fair", "Fair"], ["cloudy", "Cloudy"], ["overcast", "Overcast"], ["rain", "Rain"], ["storm", "Storm"], ["fog", "Fog"], ["snow", "Snow"]]
const SEASONS := [["spring", "Spring"], ["summer", "Summer"], ["autumn", "Autumn"], ["winter", "Winter"]]
const TRAFFIC_PRESETS := [["empty", "Empty roads"], ["relaxed", "Relaxed"], ["realistic", "Realistic"], ["rush_hour", "Rush hour"], ["chaos", "Chaos"]]

var _vehicle := ""


func _init() -> void:
	heading = "SETTINGS"
	pages = PAGES
	icons = PAGE_ICONS
	hint_items = [["sides", "CHANGE"], ["x", "RESET LINE"], ["y", "RESET PAGE"], ["back", "BACK"]]


func _build() -> void:
	_vehicle = Settings.current_vehicle if Settings.current_vehicle != "" else String(Settings.base("drive/vehicle"))
	super._build()


func _page_button() -> void:
	_reset_page()


func _page(name: String) -> void:
	match name:
		"Driving": _page_driving()
		"This vehicle": _page_vehicle()
		"Controls": _page_controls()
		"Wheel": _page_wheel()
		"World": _page_world()
		"Traffic": _page_traffic()
		"Graphics": _page_graphics()
		"Sound": _page_sound()
		"Interface": _page_interface()


func _reset_page() -> void:
	var name: String = PAGES[page]
	if name == "This vehicle":
		for key: String in ["drive/steer_rotation", "wheel/ffb_gain", "controls/key_steer_speed", "drive/abs", "drive/tc", "drive/esc", "drive/gearbox", "drive/camera"]:
			Settings.clear_own(_vehicle, key)
	else:
		for section: String in SECTIONS[name]:
			Settings.reset_section(section)
	UiKit.sound("back")
	_said = "This page is back to how the game came."
	_refresh()


# --- Pages ---

func _views() -> Array:
	var out: Array = []
	for m in CameraRig.MODES.size():
		out.append([m, CameraRig.MODES[m]])
	return out


func _page_driving() -> void:
	_note = "A vehicle can have its own steering, force, aids, gearbox and view. See the page This vehicle."
	_add(UiRow.setting("Speed and distance", "drive/units", [["kmh", "Kilometres"], ["mph", "Miles"]], "What the speedometer, signs and distances are written in."))
	_add(UiRow.setting("Gearbox", "drive/gearbox", GEARBOXES, "Manual changes gear when you say so and works the clutch for you. With clutch needs a wheel with three pedals. Electric vehicles have no gears."))
	_add(UiRow.toggle("Engine can stall", "drive/allow_stall", "Only with the clutch pedal."))
	_add(UiRow.toggle("Hold on hills", "drive/hill_hold", "An automatic stays put when stopped with nothing pressed."))
	_add(UiRow.setting("View", "drive/camera", _views(), "The camera a drive starts with."))
	_heading("DRIVING AIDS")
	_add(UiRow.slider("Anti-lock brakes", "drive/abs", 0.0, 1.0, 0.05, "Stops the wheels locking under hard braking, so you can still steer."))
	_add(UiRow.slider("Traction control", "drive/tc", 0.0, 1.0, 0.05, "Stops the driven wheels spinning when you accelerate."))
	_add(UiRow.slider("Stability control", "drive/esc", 0.0, 1.0, 0.05, "Brakes single wheels to catch a slide. Turn it down to drift."))
	_add(UiRow.toggle("Aids follow the vehicle", "drive/assists_follow_vehicle", "On: each vehicle keeps its factory tuning, and the three sliders scale it. Off: the sliders are used as they are."))
	_add(UiRow.toggle("Steering help", "drive/steer_assist", "On keys and gamepads: keeps to a straight line, stops the car swinging on when you let go, gives a little when the wheels spin, lock or run wide, and helps to catch a slide."))
	_add(UiRow.toggle("Trailer reversing help", "drive/trailer_help", "On keys and gamepads, backing up with a trailer: press the way its rear should go, and the wheel is worked for you."))
	_heading("AUTODRIVE")
	_add(UiRow.setting("Driving style", "drive/autodrive_style", [["relaxed", "Relaxed"], ["normal", "Normal"], ["brisk", "Brisk"]], "How fast autodrive takes bends and how hard it brakes."))
	_add(UiRow.setting("What it does", "drive/autodrive_mode", [["full", "Steering + speed"], ["cruise", "Speed only"], ["lane", "Steering only"]], "Autodrive follows the road, keeps to speed limits, stops for traffic and follows a route if you have set one."))


## A line for a value this vehicle can have to itself.
func _own(r: UiRow, key: String) -> void:
	var id := _vehicle
	r.getter = func() -> Variant:
		var v: Variant = Settings.for_vehicle(id, key)
		if key == "drive/steer_rotation" and int(v) == 0:
			return int(VehicleSpecs.get_spec(id)["lock_to_lock_deg"])
		return v
	r.setter = func(v: Variant) -> void: Settings.put_own(id, key, int(round(v)) if Settings.DEFAULTS[key] is int else v)
	r.resetter = func() -> void: Settings.clear_own(id, key)
	r.tag = func() -> String: return "own value" if Settings.has_own(id, key) else ("as built" if key == "drive/steer_rotation" and int(Settings.base(key)) == 0 else "shared")
	_add(r)


func _page_vehicle() -> void:
	var spec := VehicleSpecs.get_spec(_vehicle)
	var names: Array = []
	for id in VehicleSpecs.ORDER:
		names.append([id, VehicleSpecs.get_spec(id)["name"]])
	var a: Dictionary = spec["assists"]
	_note = "Shared means the value all vehicles use. Change a line and it belongs to this vehicle alone; reset the line to share it again.\n\nAs built, the %s turns its wheel %d° from lock to lock, with anti-lock brakes at %d%%, traction control %d%% and stability control %d%%." % [spec["name"], int(spec["lock_to_lock_deg"]), int(float(a["abs"]) * 100.0), int(float(a["tc"]) * 100.0), int(float(a["esc"]) * 100.0)]
	_add(UiRow.choice("Vehicle", String(spec["blurb"]), func() -> Variant: return _vehicle, func(v: Variant) -> void:
		_vehicle = v
		_refresh(), names))
	var blank := Callable()
	var percent := func(v: float) -> String: return "%.0f%%" % (v * 100.0)
	_own(UiRow.span("Steering rotation", "How far the wheel turns from lock to lock. Never more than the wheel itself can turn.", blank, blank, 180.0, 1500.0, 10.0, func(v: float) -> String: return "%.0f°" % v), "drive/steer_rotation")
	_own(UiRow.span("Force strength", "How hard a steering wheel pulls in this vehicle.", blank, blank, 0.0, 1.0, 0.05, percent), "wheel/ffb_gain")
	_own(UiRow.span("Key steering speed", "How quickly the wheels turn when you hold a key.", blank, blank, 0.5, 1.6, 0.05, percent), "controls/key_steer_speed")
	_own(UiRow.span("Anti-lock brakes", "Stops the wheels locking under hard braking.", blank, blank, 0.0, 1.0, 0.05, percent), "drive/abs")
	_own(UiRow.span("Traction control", "Stops the driven wheels spinning.", blank, blank, 0.0, 1.0, 0.05, percent), "drive/tc")
	_own(UiRow.span("Stability control", "Brakes single wheels to catch a slide.", blank, blank, 0.0, 1.0, 0.05, percent), "drive/esc")
	if not spec.get("electric", false):
		_own(UiRow.choice("Gearbox", "", blank, blank, GEARBOXES), "drive/gearbox")
	_own(UiRow.choice("View", "The camera this vehicle starts with.", blank, blank, _views()), "drive/camera")


func _page_controls() -> void:
	_note = "Gamepad: left stick steers, right trigger accelerates, left trigger brakes, A handbrake, X and B change gear, Y changes view, Start pauses. The direction pad has headlights, map, autodrive and low range."
	_add(UiRow.setting("Drive with", "controls/level", [["auto", "Last used"], ["keyboard", "Keyboard"], ["gamepad", "Gamepad"], ["wheel", "Steering wheel"]], "Just now: %s." % Controls.level_name()))
	_add(UiRow.slider("Key steering speed", "controls/key_steer_speed", 0.5, 1.6, 0.05, "How quickly the wheel is turned when you hold a key or a stick. A tap is a small correction; hold the key for a corner."))
	_add(UiRow.toggle("Steering help", "drive/steer_assist", "On keys and gamepads: keeps to a straight line, stops the car swinging on when you let go, gives a little when the wheels spin, lock or run wide, and helps to catch a slide."))
	_heading("MOUSE")
	_add(UiRow.setting("Look with the mouse", "mouse/look", [["free", "Freely"], ["hold", "While a button is held"]], "Move the mouse to look round, as far as you like in either direction."))
	_add(UiRow.slider("Mouse speed", "mouse/speed", 0.2, 3.0, 0.05, "How far the view turns when you move the mouse."))
	_add(UiRow.toggle("Mouse up and down swapped", "mouse/invert", "Push the mouse away from you to look down."))
	_add(UiRow.toggle("View returns to the road", "mouse/return", "On the move, the view glides back to the road when you leave the mouse alone. Standing still it stays where you left it."))
	_add(UiRow.toggle("Pretend wheel", "controls/simulated_wheel", "A stand-in steering wheel driven from the keys, to try wheel features without one."))
	_heading("KEYS")
	for name: String in Controls.KEYS:
		var setting := "keys/" + name
		if not Settings.DEFAULTS.has(setting):
			continue
		var r := UiRow.new()
		r.kind = "key"
		r.title = ACTION_NAMES.get(name, name.capitalize())
		r.about = "Choose it, then press the new key. Escape leaves it as it is."
		r.getter = func() -> String: return Controls.key_text(name)
		r.setter = func(code: int) -> void: Settings.put_base(setting, code)
		r.resetter = func() -> void: Settings.put_base(setting, 0)
		r.tall = 40.0
		_add(r)


func _page_wheel() -> void:
	_note = ("Connected: %s." % Controls.wheel_name) if Controls.has_wheel() else "No steering wheel found. Plug one in and it is picked up within a couple of seconds."
	_note += "\n\nForce feedback was built against a simulated wheel and is still to be confirmed on a real one. Start low."
	_add(UiRow.action("Wheel test and set-up", "See what the wheel sends, walk through setting it up, and try its forces.", "Open", func() -> void:
		open_wheel_test.emit()
		close()))
	_add(UiRow.slider("Wheel rotation", "wheel/range", 180.0, 1080.0, 10.0, "Set this to the rotation chosen in the wheel's own software. A Logitech G29 is 900°.", "%.0f°", 1.0))
	_add(UiRow.setting("Has an H-shifter", "wheel/has_shifter", [["auto", "Find out"], ["yes", "Yes"], ["no", "No"]]))
	_heading("FORCE FEEDBACK")
	_add(UiRow.slider("Strength", "wheel/ffb_gain", 0.0, 1.0, 0.05, "How hard the wheel pulls overall."))
	_add(UiRow.slider("Road feel", "wheel/ffb_road", 0.0, 1.0, 0.05, "Surface texture, kerbs and tyre scrub."))
	_add(UiRow.slider("Damping", "wheel/ffb_damper", 0.0, 1.0, 0.05, "Weight in the wheel. More stops it swinging when let go."))
	_add(UiRow.slider("Smallest force", "wheel/ffb_min_force", 0.0, 0.2, 0.01, "Lifts faint forces above the motor's own friction."))
	_add(UiRow.toggle("Stop at the steering lock", "wheel/ffb_soft_lock", "The wheel goes firm where the vehicle's own steering would stop."))
	_add(UiRow.toggle("Forces the wrong way round", "wheel/ffb_invert", "Turn on if the wheel pulls away from the centre."))
	_heading("PEDALS")
	_add(UiRow.slider("Brake feel", "wheel/brake_gamma", 1.0, 2.5, 0.05, "Higher needs a firmer push for full braking.", "%.2f", 1.0))
	_add(UiRow.slider("Steering dead zone", "wheel/steer_deadzone", 0.0, 0.1, 0.005, "Ignores small movements round the centre.", "%.1f%%"))
	var turned := [[true, "No"], [false, "Yes"]]
	_add(UiRow.setting("Accelerator the wrong way round", "wheel/throttle_invert", turned, "Turn on if the car accelerates with the pedal up."))
	_add(UiRow.setting("Brake the wrong way round", "wheel/brake_invert", turned))
	_add(UiRow.setting("Clutch the wrong way round", "wheel/clutch_invert", turned))


func _seed_row() -> UiRow:
	var r := UiRow.new()
	r.kind = "text"
	r.numbers_only = true
	r.title = "World number"
	r.about = "The world is made from this number. The same number always gives the same roads, towns and hills, so you can share it. Used from the next drive."
	r.getter = func() -> String: return str(int(Settings.base("world/seed")))
	r.setter = func(t: String) -> void:
		if t.is_valid_int():
			Settings.put_base("world/seed", int(t))
	r.resetter = func() -> void: Settings.put_base("world/seed", Settings.DEFAULTS["world/seed"])
	return r


func _page_world() -> void:
	var number := _add(_seed_row())
	_add(UiRow.action("New world", "Picks a number nobody has driven yet.", "Shuffle", func() -> void:
		Settings.put_base("world/seed", randi_range(1, 99999999))
		number.queue_redraw()))
	_add(UiRow.setting("Start in", "world/start", STARTS, "The kind of place the next drive begins in."))
	_add(UiRow.slider("Hills", "world/hilliness", 0.5, 1.5, 0.05, "Flatter or steeper country. Used from the next drive."))
	_add(UiRow.slider("Bends", "world/road_twist", 0.5, 1.5, 0.05, "Straighter or twistier roads. Used from the next drive."))
	_heading("TIME AND WEATHER")
	var time := _add(UiRow.span("Time of day", "", func() -> Variant: return float(Settings.base("world/time")), func(v: float) -> void: Settings.put_base("world/time", v), 0.0, 23.75, 0.25, UiKit.clock_text))
	time.resetter = func() -> void: Settings.put_base("world/time", Settings.DEFAULTS["world/time"])
	_add(UiRow.setting("How fast time passes", "world/time_speed", [[0.0, "Stands still"], [1.0, "As in life"], [12.0, "Day in two hours"], [48.0, "Day in half an hour"], [144.0, "Day in ten minutes"]]))
	_add(UiRow.setting("Weather", "world/weather", WEATHERS, "Changing weather follows the season and the land. Any other choice stays as it is."))
	_add(UiRow.setting("Season", "world/season", SEASONS))


func _page_traffic() -> void:
	_note = "A mood sets everything below it. Change any line afterwards to make it your own."
	var r := UiRow.choice("Mood of the roads", "", func() -> Variant: return Settings.base("traffic/preset"), func(v: Variant) -> void: Traffic.apply_preset(v), TRAFFIC_PRESETS)
	r.changed.connect(func() -> void:
		for c in _list.get_children():
			c.queue_redraw())
	_add(r)
	_heading("HOW MUCH")
	_add(UiRow.slider("How much traffic", "traffic/density", 0.0, 1.0, 0.05))
	_add(UiRow.setting("People in the streets", "people/density", [["off", "Nobody"], ["low", "A few"], ["normal", "Normal"], ["busy", "Busy"]], "Fewer are out at night and in the rain. They always get clear of your car."))
	_add(UiRow.slider("Coming the other way", "traffic/oncoming", 0.0, 1.0, 0.05, "The share of vehicles on the other side of the road."))
	_heading("HOW IT DRIVES")
	_add(UiRow.slider("Speed", "traffic/speed", 0.6, 1.4, 0.05, "Against the speed limit."))
	_add(UiRow.slider("Impatience", "traffic/aggression", 0.0, 1.0, 0.05, "Closer following, harder braking, more passing."))
	_add(UiRow.slider("Keeps to the rules", "traffic/law_abiding", 0.0, 1.0, 0.05, "Lower: more speeding and more jumped lights."))
	_heading("WHAT IS ON THE ROAD")
	_add(UiRow.slider("Trucks", "traffic/trucks", 0.0, 0.6, 0.05))
	_add(UiRow.slider("Mix of vehicles", "traffic/variety", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Parked vehicles", "traffic/parked", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Breakdowns", "traffic/breakdowns", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Roadworks", "traffic/roadworks", 0.0, 1.0, 0.05))
	_heading("RULES")
	_add(UiRow.toggle("Passing", "traffic/overtaking", "Traffic passes slower vehicles and things in the way."))
	_add(UiRow.toggle("Traffic is solid", "traffic/collisions", "Off: you drive through other vehicles."))
	_add(UiRow.toggle("Gives way to horn and lights", "traffic/react", "Sound the horn or flash the lights and the vehicle ahead moves over."))
	_add(UiRow.toggle("More in towns, less in the wilds", "traffic/adapt_to_place"))
	_add(UiRow.toggle("Rush hours and quiet nights", "traffic/adapt_to_time"))
	_add(UiRow.setting("Drive on the", "traffic/side", [["left", "Left"], ["right", "Right"]]))


func _page_graphics() -> void:
	_heading("PICTURE")
	_add(UiRow.setting("Quality", "graphics/preset", [["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"], ["cinematic", "Cinematic"]], "Low suits laptops with built-in graphics. Cinematic is for photos."))
	_add(UiRow.action("Choose for me", "Measures this computer again while the next drive loads, and picks the quality it can hold.", "Measure", func() -> void:
		Settings.put_base("graphics/chosen", false)
		_said = "The quality will be measured when the next drive loads."
		_side.queue_redraw()))
	_heading("SCREEN")
	_add(UiRow.toggle("Full screen", "graphics/fullscreen"))
	_add(UiRow.toggle("Sync to the screen", "graphics/vsync", "Stops tearing."))
	_add(UiRow.setting("Frame rate limit", "graphics/max_fps", [[0, "None"], [30, "30"], [60, "60"], [90, "90"], [120, "120"], [144, "144"], [240, "240"]]))
	_heading("SHARPNESS")
	_add(UiRow.toggle("Sharpness to suit the screen", "graphics/auto_scale", "Draws about 1080 to 1440 lines, by quality level, and scales up to bigger screens. Turn off to set it yourself."))
	_add(UiRow.slider("Sharpness", "graphics/render_scale", 0.5, 1.0, 0.05, "Used when the line above is off. Lower draws fewer pixels: a big gain in speed."))
	_add(UiRow.setting("Scaling method", "graphics/upscaler", [["auto", "Best here"], ["off", "Plain"], ["fsr1", "FSR 1"], ["fsr2", "FSR 2"], ["metalfx", "MetalFX"], ["metalfx_temporal", "MetalFX temporal"]], "Used when sharpness is below full. FSR 2 and MetalFX temporal look best and cost most. MetalFX is for Macs."))
	_add(UiRow.setting("Edge smoothing", "graphics/smoothing", [["auto", "To suit quality"], ["off", "Off"], ["fast", "Fast"], ["best", "Best"]]))
	_add(UiRow.toggle("Keep the frame rate up", "graphics/auto_adapt", "Lowers sharpness little by little when the frame rate drops below 60, or below your limit if that is lower."))
	_heading("VIEW")
	_add(UiRow.slider("How far you can see", "graphics/draw_distance", 0.6, 1.5, 0.05))
	_add(UiRow.slider("Field of view", "graphics/fov", 45.0, 90.0, 1.0, "How much the camera takes in. Wider feels faster.", "%.0f°", 1.0))
	_add(UiRow.toggle("Motion blur", "graphics/motion_blur"))
	_add(UiRow.toggle("Working mirrors", "graphics/mirrors", "The road behind, live in the mirrors from the driver's seat."))


func _page_sound() -> void:
	_heading("LOUDNESS")
	_add(UiRow.slider("Everything", "audio/master", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Engine", "audio/engine", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Tyres and knocks", "audio/tyres", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Wind", "audio/wind", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Weather and countryside", "audio/ambient", 0.0, 1.0, 0.05, "Rain, thunder, birds and wind in the trees."))
	_add(UiRow.slider("Other vehicles", "audio/traffic", 0.0, 1.0, 0.05))
	_add(UiRow.slider("Menus", "audio/ui", 0.0, 1.0, 0.05))
	_add(UiRow.toggle("Menu music", "audio/menu_music", "Quiet chords behind the menus when none of your own music is playing."))
	_heading("YOUR MUSIC")
	_add(UiRow.slider("Music", "audio/music", 0.0, 1.0, 0.05))
	_add(UiRow.toggle("Shuffle", "audio/music_shuffle"))
	var folder := MusicPlayer.folder()
	_add(UiRow.action("Music folder", "Put mp3, ogg or wav files in it. %s starts and stops the music, %s skips a song.\n\n%s" % [Controls.key_text("music"), Controls.key_text("music_next"), folder], "Open folder", func() -> void: OS.shell_open(folder)))


func _page_interface() -> void:
	_heading("WHILE DRIVING")
	_add(UiRow.toggle("Driving display", "ui/hud", "Speed, gear and revs."))
	_add(UiRow.toggle("Fade when nothing changes", "ui/hud_auto_hide", "The display dims on a steady cruise and comes back when something happens."))
	_add(UiRow.toggle("Sat-nav", "ui/minimap", "The road ahead, the way to go and the next turn, in the corner."))
	_add(UiRow.setting("Sat-nav size", "ui/nav_size", [[0.85, "Small"], [1.0, "Normal"], [1.25, "Large"], [1.55, "Largest"]]))
	_add(UiRow.setting("Sat-nav turns", "ui/nav_north_up", [[false, "With the car"], [true, "North stays up"]]))
	_add(UiRow.toggle("Sat-nav in the driver's seat", "ui/nav_inside", "Keeps the corner sat-nav in the driver's seat, beside the one on the car's own screen."))
	_add(UiRow.setting("Map colours", "ui/map_colours", [["auto", "By the time of day"], ["day", "Always light"], ["night", "Always dark"]]))
	_add(UiRow.toggle("Speed limit", "ui/speed_limit"))
	_add(UiRow.toggle("Clock and weather", "ui/clock"))
	_add(UiRow.toggle("Route directions", "ui/route_hints"))
	_add(UiRow.toggle("Input display", "ui/input_display", "Bars for what the pedals and the steering are doing."))
	_add(UiRow.toggle("Show the first-drive tips again", "ui/first_run", "The buttons for driving, shown as you need them on your next drive."))
	_heading("COMFORT")
	var text := _add(UiRow.setting("Text size", "ui/text_scale", [[0.85, "Small"], [1.0, "Normal"], [1.2, "Large"], [1.4, "Larger"]]))
	text.changed.connect(func() -> void:
		theme = UiKit.theme()
		_title.add_theme_font_size_override("font_size", UiKit.fs(40))
		_layout()
		_refresh())
	_add(UiRow.toggle("Colours for colour blindness", "ui/colour_safe", "Uses blue and orange instead of green and red, and never colour alone."))
	_add(UiRow.slider("Camera shake", "ui/camera_shake", 0.0, 1.0, 0.05, "Vibration at speed and on rough ground. Turn down if it is uncomfortable."))
	_updates()
	_heading("IF SOMETHING GOES WRONG")
	_add(UiRow.action("Problem report", "Saves a text file with your system details, changed settings and the end of the game's log, to attach when you report a problem. Nothing is sent anywhere.", "Save", func() -> void:
		var path := ProblemReport.save()
		_said = "Could not write the file." if path == "" else "Saved to %s" % path
		_side.queue_redraw()
		if path != "":
			OS.shell_show_in_file_manager(path)))


func _updates() -> void:
	var updater := Updater.me
	if updater == null:
		return
	_heading("NEW VERSIONS")
	_add(UiRow.toggle("Look for new versions", "updates/check", "At every start, the game asks its own page on GitHub for the newest version. It says nothing about you or your computer."))
	_add(UiRow.action("This is Farther %s" % updater.version, "Asks for the newest version now. One that you skipped is offered again.", "Check now", func() -> void:
		_said = "Looking…"
		_side.queue_redraw()
		updater.look(true)
		if not updater.changed.is_connected(_update_answer):
			updater.changed.connect(_update_answer)
		_update_answer()))


## The answer to "Check now". When there is a newer version, the menu underneath has the window for it.
func _update_answer() -> void:
	var updater := Updater.me
	_said = updater.words()
	if updater.can_install():
		if updater.driving.is_valid() and updater.driving.call():
			_said += " Go back to the main menu to get it."
		elif not leaving:
			close()
	_side.queue_redraw()
