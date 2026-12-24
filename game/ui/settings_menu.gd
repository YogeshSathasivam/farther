class_name SettingsMenu
extends Control
## Every option in the game, in pages. Works with a mouse, keys or a gamepad.

signal closed
signal open_wheel_test

const PAGES := ["Driving", "This vehicle", "Controls", "Wheel", "World", "Traffic", "Graphics", "Sound", "Interface"]
const SECTIONS := {"Driving": ["drive"], "Controls": ["controls", "keys"], "Wheel": ["wheel"], "World": ["world"], "Traffic": ["traffic"], "Graphics": ["graphics"], "Sound": ["audio"], "Interface": ["ui"]}
const ACTION_NAMES := {
	"throttle": "Accelerate", "brake": "Brake and reverse", "steer_left": "Steer left", "steer_right": "Steer right",
	"handbrake": "Handbrake", "shift_up": "Gear up", "shift_down": "Gear down", "camera": "Change view",
	"reset": "Back on the road", "lights": "Headlights", "horn": "Horn", "autodrive": "Autodrive on or off",
	"autodrive_mode": "Autodrive mode", "map": "Map", "activities": "Things to do", "menu": "Pause",
	"look_left": "Look left", "look_right": "Look right", "look_back": "Look behind", "low_range": "Low range (4x4)",
	"photo": "Photo mode", "hud": "Input display", "next_vehicle": "Next vehicle", "time_forward": "Move time on",
	"weather_next": "Next weather", "music": "Music play or pause", "music_next": "Next song",
}
const GEARBOXES := [["auto", "Automatic"], ["manual", "Manual, clutch done for you"], ["manual_clutch", "Manual with clutch pedal"]]
const STARTS := [[-1, "Anywhere"], [0, "Hills"], [1, "Forest"], [2, "Mountains"], [3, "Desert"], [4, "Coast"], [5, "Farmland"], [8, "A village"], [6, "A town"], [7, "A city"]]
const WEATHERS := [["dynamic", "Changes as you drive"], ["clear", "Clear"], ["fair", "Fair"], ["cloudy", "Cloudy"], ["overcast", "Overcast"], ["rain", "Rain"], ["storm", "Storm"], ["fog", "Fog"], ["snow", "Snow"]]
const SEASONS := [["spring", "Spring"], ["summer", "Summer"], ["autumn", "Autumn"], ["winter", "Winter"]]
const TRAFFIC_PRESETS := [["empty", "Empty roads"], ["relaxed", "Relaxed"], ["realistic", "Realistic"], ["rush_hour", "Rush hour"], ["chaos", "Chaos"]]

var page := 0
var _body: VBoxContainer
var _title: Label
var _tabs: Array[Button] = []
var _vehicle := ""
var _waiting_key := ""
var _reset: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vehicle = Settings.current_vehicle if Settings.current_vehicle != "" else String(Settings.base("drive/vehicle"))
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.025, 0.03, 0.78)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 70)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 44)
	add_child(margin)
	var cols := UiKit.hbox(22)
	margin.add_child(cols)
	var left := UiKit.vbox(6)
	left.custom_minimum_size.x = 230
	cols.add_child(left)
	left.add_child(UiKit.title("Settings", 30))
	for i in PAGES.size():
		var b := UiKit.button(PAGES[i], show_page.bind(i))
		left.add_child(b)
		_tabs.append(b)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	_reset = UiKit.button("Reset this page", _reset_page)
	left.add_child(_reset)
	left.add_child(UiKit.button("Back", close))
	var right := UiKit.vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var panel := UiKit.panel(right)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(panel)
	_title = UiKit.title("", 26)
	right.add_child(_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	right.add_child(scroll)
	_body = UiKit.vbox(12)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	show_page(page)
	_tabs[page].grab_focus.call_deferred()


func close() -> void:
	Settings.save()
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if _waiting_key != "":
		if event is InputEventKey and event.pressed and not event.echo:
			get_viewport().set_input_as_handled()
			if event.physical_keycode != KEY_ESCAPE:
				Settings.put_base("keys/" + _waiting_key, int(event.physical_keycode))
			_waiting_key = ""
			show_page(page)
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _reset_page() -> void:
	var name: String = PAGES[page]
	if name == "This vehicle":
		Settings.clear_own(_vehicle)
	else:
		for section: String in SECTIONS[name]:
			Settings.reset_section(section)
	show_page(page)


func show_page(i: int) -> void:
	page = i
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	for t in _tabs.size():
		_tabs[t].modulate = Color.WHITE if t == i else Color(1, 1, 1, 0.72)
	_title.text = PAGES[i]
	_reset.text = "Reset this vehicle" if PAGES[i] == "This vehicle" else "Reset this page"
	match PAGES[i]:
		"Driving": _page_driving()
		"This vehicle": _page_vehicle()
		"Controls": _page_controls()
		"Wheel": _page_wheel()
		"World": _page_world()
		"Traffic": _page_traffic()
		"Graphics": _page_graphics()
		"Sound": _page_sound()
		"Interface": _page_interface()


func _row(name: String, control: Control, hint: String = "") -> void:
	_body.add_child(UiKit.row(name, control, hint))


func _note(text: String) -> void:
	_body.add_child(UiKit.label(text, true, 15))


func _heading(text: String) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	_body.add_child(gap)
	var l := UiKit.label(text, false, 20)
	l.add_theme_color_override("font_color", UiKit.ACCENT)
	_body.add_child(l)


# --- Pages ---

func _page_driving() -> void:
	_row("Speed and distance", UiKit.choice("drive/units", [["kmh", "Kilometres"], ["mph", "Miles"]]))
	_row("Gearbox", UiKit.choice("drive/gearbox", GEARBOXES), "A clutch pedal needs a wheel with three pedals. Electric vehicles have no gears.")
	_row("Engine can stall", UiKit.toggle("drive/allow_stall"), "Only with the clutch pedal.")
	_row("Hold on hills", UiKit.toggle("drive/hill_hold"), "An automatic stays put when stopped with nothing pressed.")
	_heading("Driving aids")
	_row("Anti-lock brakes", UiKit.slider("drive/abs", 0.0, 1.0, 0.05), "Stops the wheels locking under hard braking.")
	_row("Traction control", UiKit.slider("drive/tc", 0.0, 1.0, 0.05), "Stops the driven wheels spinning.")
	_row("Stability control", UiKit.slider("drive/esc", 0.0, 1.0, 0.05), "Brakes single wheels to catch a slide.")
	_row("Aids follow the vehicle", UiKit.toggle("drive/assists_follow_vehicle"), "Each vehicle keeps its factory tuning, and the three sliders scale it. Off: the sliders are used as they are.")
	_row("Steering help on keys and gamepads", UiKit.toggle("drive/steer_assist"), "Helps to catch a slide when you cannot hold an exact angle.")
	_heading("Autodrive")
	_row("Driving style", UiKit.choice("drive/autodrive_style", [["relaxed", "Relaxed"], ["normal", "Normal"], ["brisk", "Brisk"]]))
	_row("What it does", UiKit.choice("drive/autodrive_mode", [["full", "Steers and controls speed"], ["cruise", "Controls speed only"], ["lane", "Steers only"]]), "Autodrive follows the road, keeps to speed limits, stops for traffic and follows a route if you have set one.")
	_heading("View")
	var views: Array = []
	for m in CameraRig.MODES.size():
		views.append([m, CameraRig.MODES[m]])
	_row("View", UiKit.choice("drive/camera", views))
	_note("A vehicle can have its own steering rotation, force strength, aids, gearbox and view. See the page This vehicle.")


func _general_text(key: String) -> String:
	var value: Variant = Settings.base(key)
	match key:
		"drive/steer_rotation":
			return "as each vehicle was built" if int(value) == 0 else "%d°" % int(value)
		"drive/gearbox":
			for g: Array in GEARBOXES:
				if g[0] == value:
					return g[1]
		"drive/camera":
			return CameraRig.MODES[clampi(int(value), 0, CameraRig.MODES.size() - 1)]
		"controls/key_steer_speed":
			return "%.0f%%" % (float(value) * 100.0)
	return "%.0f%%" % (float(value) * 100.0)


func _own_row(name: String, key: String, make: Callable, hint: String = "") -> void:
	var own := Settings.has_own(_vehicle, key)
	var line := UiKit.hbox(12)
	var pick := UiKit.choice_fn(func() -> Variant: return own, func(v: Variant) -> void:
		if v:
			var start: Variant = Settings.base(key)
			if key == "drive/steer_rotation" and int(start) == 0:
				start = int(VehicleSpecs.get_spec(_vehicle)["lock_to_lock_deg"])
			Settings.put_own(_vehicle, key, start)
		else:
			Settings.clear_own(_vehicle, key)
		show_page.call_deferred(page), [[false, "Same as other vehicles"], [true, "Own value"]])
	pick.custom_minimum_size.x = 250
	line.add_child(pick)
	if own:
		var control: Control = make.call(func() -> Variant: return Settings.for_vehicle(_vehicle, key), func(v: Variant) -> void: Settings.put_own(_vehicle, key, v))
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(control)
	else:
		var same := UiKit.label(_general_text(key), true, 16)
		same.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(same)
	_row(name, line, hint)


func _page_vehicle() -> void:
	var spec := VehicleSpecs.get_spec(_vehicle)
	var names: Array = []
	for id in VehicleSpecs.ORDER:
		names.append([id, VehicleSpecs.get_spec(id)["name"]])
	_row("Vehicle", UiKit.choice_fn(func() -> Variant: return _vehicle, func(v: Variant) -> void:
		_vehicle = v
		show_page.call_deferred(page), names), "Each vehicle remembers its own values.")
	var a: Dictionary = spec["assists"]
	_note("%s  As built: %d° of steering rotation, anti-lock brakes %d%%, traction control %d%%, stability control %d%%." % [spec["blurb"], int(spec["lock_to_lock_deg"]), int(float(a["abs"]) * 100.0), int(float(a["tc"]) * 100.0), int(float(a["esc"]) * 100.0)])
	var percent := func(lo: float, hi: float) -> Callable:
		return func(getter: Callable, setter: Callable) -> Control:
			return UiKit.slider_fn(getter, setter, lo, hi, 0.05)
	_own_row("Steering rotation", "drive/steer_rotation", func(getter: Callable, setter: Callable) -> Control:
		return UiKit.slider_fn(getter, func(v: float) -> void: setter.call(int(v)), 180.0, 1500.0, 10.0, "%.0f°", 1.0), "How far the wheel turns from lock to lock. Never more than the wheel itself can turn.")
	_own_row("Force strength", "wheel/ffb_gain", percent.call(0.0, 1.0), "How hard the wheel pulls in this vehicle.")
	_own_row("Key steering speed", "controls/key_steer_speed", percent.call(0.4, 2.0))
	_own_row("Anti-lock brakes", "drive/abs", percent.call(0.0, 1.0))
	_own_row("Traction control", "drive/tc", percent.call(0.0, 1.0))
	_own_row("Stability control", "drive/esc", percent.call(0.0, 1.0))
	if not spec.get("electric", false):
		_own_row("Gearbox", "drive/gearbox", func(getter: Callable, setter: Callable) -> Control: return UiKit.choice_fn(getter, setter, GEARBOXES))
	var views: Array = []
	for m in CameraRig.MODES.size():
		views.append([m, CameraRig.MODES[m]])
	_own_row("View", "drive/camera", func(getter: Callable, setter: Callable) -> Control: return UiKit.choice_fn(getter, setter, views))


func _page_controls() -> void:
	_row("Drive with", UiKit.choice("controls/level", [["auto", "Whatever was used last"], ["keyboard", "Keyboard"], ["gamepad", "Gamepad"], ["wheel", "Steering wheel"]]), "Now: %s" % Controls.level_name())
	_row("Key steering speed", UiKit.slider("controls/key_steer_speed", 0.4, 2.0, 0.05), "How quickly the wheels turn when you hold a key.")
	_row("Pretend wheel", UiKit.toggle("controls/simulated_wheel"), "A stand-in steering wheel driven from the keys, to try wheel features without one.")
	_heading("Keys")
	_note("Choose a key, then press the new one. Escape leaves it as it is.")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for action: String in ACTION_NAMES:
		var l := UiKit.label(ACTION_NAMES[action], false, 16)
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.custom_minimum_size.x = 220
		grid.add_child(l)
		var b := UiKit.button("Press a key…" if _waiting_key == action else Controls.key_text(action), func() -> void:
			_waiting_key = action
			show_page(page))
		b.custom_minimum_size.x = 170
		grid.add_child(b)
	_note("Gamepad: left stick steers, right trigger accelerates, left trigger brakes, A handbrake, X and B change gear, Y changes view.")


func _page_wheel() -> void:
	if Controls.has_wheel():
		_note("Connected: %s" % Controls.wheel_name)
	else:
		_note("No steering wheel found. Plug one in and it is picked up within a couple of seconds.")
	_body.add_child(UiKit.button("Open the wheel test", func() -> void:
		open_wheel_test.emit()
		close()))
	_row("Wheel rotation", UiKit.slider("wheel/range", 180.0, 1080.0, 10.0, "%.0f°", 1.0), "Set this to the rotation chosen in the wheel's own software. A Logitech G29 is 900°.")
	_row("Has an H-shifter", UiKit.choice("wheel/has_shifter", [["auto", "Find out by itself"], ["yes", "Yes"], ["no", "No"]]))
	_heading("Force feedback")
	_note("Force feedback has been built against a simulated wheel and is still to be confirmed on real hardware. Start low.")
	_row("Strength", UiKit.slider("wheel/ffb_gain", 0.0, 1.0, 0.05))
	_row("Road feel", UiKit.slider("wheel/ffb_road", 0.0, 1.0, 0.05), "Surface texture, kerbs and tyre scrub.")
	_row("Damping", UiKit.slider("wheel/ffb_damper", 0.0, 1.0, 0.05), "Weight in the wheel. More stops it swinging when let go.")
	_row("Smallest force", UiKit.slider("wheel/ffb_min_force", 0.0, 0.2, 0.01), "Lifts faint forces above the motor's own friction.")
	_row("Stop at the vehicle's steering lock", UiKit.toggle("wheel/ffb_soft_lock"))
	_row("Forces the wrong way round", UiKit.toggle("wheel/ffb_invert"), "Turn on if the wheel pulls away from centre.")
	_heading("Pedals")
	_row("Brake feel", UiKit.slider("wheel/brake_gamma", 1.0, 2.5, 0.05, "%.2f", 1.0), "Higher needs a firmer push for full braking.")
	_row("Steering dead zone", UiKit.slider("wheel/steer_deadzone", 0.0, 0.1, 0.005, "%.1f%%"))
	_row("Accelerator the wrong way round", UiKit.choice("wheel/throttle_invert", [[true, "No"], [false, "Yes"]]))
	_row("Brake the wrong way round", UiKit.choice("wheel/brake_invert", [[true, "No"], [false, "Yes"]]))
	_row("Clutch the wrong way round", UiKit.choice("wheel/clutch_invert", [[true, "No"], [false, "Yes"]]))


func _seed_box() -> Control:
	var h := UiKit.hbox(10)
	var edit := LineEdit.new()
	edit.text = str(int(Settings.base("world/seed")))
	edit.custom_minimum_size.x = 200
	edit.text_changed.connect(func(t: String) -> void:
		if t.is_valid_int():
			Settings.put_base("world/seed", int(t)))
	h.add_child(edit)
	h.add_child(UiKit.button("New world", func() -> void:
		var n := randi_range(1, 99999999)
		Settings.put_base("world/seed", n)
		edit.text = str(n)))
	return h


func _page_world() -> void:
	_note("The world is made from a number. The same number always gives the same roads, towns and hills, so you can share it.")
	_row("World number", _seed_box(), "Used from the next drive.")
	_row("Start in", UiKit.choice("world/start", STARTS), "Used from the next drive.")
	_row("Hills", UiKit.slider("world/hilliness", 0.5, 1.5, 0.05), "Flatter or steeper country. Used from the next drive.")
	_row("Bends", UiKit.slider("world/road_twist", 0.5, 1.5, 0.05), "Straighter or twistier roads. Used from the next drive.")
	_heading("Time and weather")
	_row("Time of day", UiKit.slider("world/time", 0.0, 23.75, 0.25, "clock", 1.0))
	_row("How fast time passes", UiKit.choice("world/time_speed", [[0.0, "Stands still"], [1.0, "As in life"], [12.0, "A day in two hours"], [48.0, "A day in half an hour"], [144.0, "A day in ten minutes"]]))
	_row("Weather", UiKit.choice("world/weather", WEATHERS))
	_row("Season", UiKit.choice("world/season", SEASONS))


func _page_traffic() -> void:
	var line := UiKit.hbox(8)
	for p: Array in TRAFFIC_PRESETS:
		var b := UiKit.button(p[1], func() -> void:
			Traffic.apply_preset(p[0])
			show_page(page))
		if Settings.base("traffic/preset") == p[0]:
			b.modulate = UiKit.ACCENT
		line.add_child(b)
	_body.add_child(line)
	_note("A preset sets everything below. Change anything afterwards to make it your own.")
	_row("How much traffic", UiKit.slider("traffic/density", 0.0, 1.0, 0.05))
	_row("Share coming the other way", UiKit.slider("traffic/oncoming", 0.0, 1.0, 0.05))
	_row("Speed", UiKit.slider("traffic/speed", 0.6, 1.4, 0.05), "Against the speed limit.")
	_row("Impatience", UiKit.slider("traffic/aggression", 0.0, 1.0, 0.05), "Closer following, harder braking, more passing.")
	_row("Keeps to the rules", UiKit.slider("traffic/law_abiding", 0.0, 1.0, 0.05), "Lower: more speeding and more jumped lights.")
	_row("Trucks", UiKit.slider("traffic/trucks", 0.0, 0.6, 0.05))
	_row("Mix of vehicles", UiKit.slider("traffic/variety", 0.0, 1.0, 0.05))
	_row("Parked vehicles", UiKit.slider("traffic/parked", 0.0, 1.0, 0.05))
	_row("Breakdowns", UiKit.slider("traffic/breakdowns", 0.0, 1.0, 0.05))
	_row("Roadworks", UiKit.slider("traffic/roadworks", 0.0, 1.0, 0.05))
	_row("Passing", UiKit.toggle("traffic/overtaking"), "Traffic passes slower vehicles and things in the way.")
	_row("Traffic is solid", UiKit.toggle("traffic/collisions"), "Off: you drive through other vehicles.")
	_row("Gives way to horn and lights", UiKit.toggle("traffic/react"), "Sound the horn or flash the lights and the vehicle ahead moves over.")
	_row("More in towns, less in the wilds", UiKit.toggle("traffic/adapt_to_place"))
	_row("Rush hours and quiet nights", UiKit.toggle("traffic/adapt_to_time"))
	_row("Drive on the", UiKit.choice("traffic/side", [["right", "Right"], ["left", "Left"]]))


func _page_graphics() -> void:
	_row("Quality", UiKit.choice("graphics/preset", [["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"], ["cinematic", "Cinematic"]]), "Low suits laptops with built-in graphics. Cinematic is for photos.")
	_row("Full screen", UiKit.toggle("graphics/fullscreen"))
	_row("Sync to the screen", UiKit.toggle("graphics/vsync"), "Stops tearing.")
	_row("Frame rate limit", UiKit.choice("graphics/max_fps", [[0, "None"], [30, "30"], [60, "60"], [90, "90"], [120, "120"], [144, "144"], [240, "240"]]))
	_row("Sharpness to suit the screen", UiKit.toggle("graphics/auto_scale"), "Draws about 1080 to 1440 lines, by quality level, and scales up to bigger screens. Turn off to set it yourself.")
	_row("Sharpness", UiKit.slider("graphics/render_scale", 0.5, 1.0, 0.05), "Used when the row above is off. Lower draws fewer pixels: a big gain in speed.")
	_row("Scaling method", UiKit.choice("graphics/upscaler", [["auto", "Best for this computer"], ["off", "Plain"], ["fsr1", "FSR 1"], ["fsr2", "FSR 2"], ["metalfx", "MetalFX (Mac)"], ["metalfx_temporal", "MetalFX temporal (Mac)"]]), "Used when sharpness is below full. FSR 2 and MetalFX temporal look best and cost most.")
	_row("Edge smoothing", UiKit.choice("graphics/smoothing", [["auto", "Best for this quality"], ["off", "Off"], ["fast", "Fast"], ["best", "Best"]]))
	_row("Keep the frame rate up", UiKit.toggle("graphics/auto_adapt"), "Lowers sharpness for a while when the frame rate drops below 60, or below your limit if that is lower.")
	_row("How far you can see", UiKit.slider("graphics/draw_distance", 0.6, 1.5, 0.05))
	_row("Field of view", UiKit.slider("graphics/fov", 45.0, 90.0, 1.0, "%.0f°", 1.0))
	_row("Motion blur", UiKit.toggle("graphics/motion_blur"))


func _page_sound() -> void:
	_row("Everything", UiKit.slider("audio/master", 0.0, 1.0, 0.05))
	_row("Engine", UiKit.slider("audio/engine", 0.0, 1.0, 0.05))
	_row("Tyres and knocks", UiKit.slider("audio/tyres", 0.0, 1.0, 0.05))
	_row("Wind", UiKit.slider("audio/wind", 0.0, 1.0, 0.05))
	_row("Rain, thunder and countryside", UiKit.slider("audio/ambient", 0.0, 1.0, 0.05))
	_row("Other vehicles", UiKit.slider("audio/traffic", 0.0, 1.0, 0.05))
	_heading("Your music")
	_row("Music", UiKit.slider("audio/music", 0.0, 1.0, 0.05))
	_row("Shuffle", UiKit.toggle("audio/music_shuffle"))
	var folder := MusicPlayer.folder()
	var line := UiKit.hbox(10)
	line.add_child(UiKit.button("Open the music folder", func() -> void: OS.shell_open(folder)))
	_row("Music folder", line, "Put mp3, ogg or wav files in it. %s starts and stops the music, %s skips a song." % [Controls.key_text("music"), Controls.key_text("music_next")])
	_note(folder)


func _page_interface() -> void:
	_row("Driving display", UiKit.toggle("ui/hud"), "Speed, gear and revs.")
	_row("Fade when nothing changes", UiKit.toggle("ui/hud_auto_hide"), "The display dims on a steady cruise and comes back when something happens.")
	_row("Small map", UiKit.toggle("ui/minimap"))
	_row("Speed limit", UiKit.toggle("ui/speed_limit"))
	_row("Clock and weather", UiKit.toggle("ui/clock"))
	_row("Route directions", UiKit.toggle("ui/route_hints"))
	_row("Show what the controls are doing", UiKit.toggle("ui/input_display"))
	_row("Text size", UiKit.choice("ui/text_scale", [[0.85, "Small"], [1.0, "Normal"], [1.2, "Large"], [1.4, "Larger"]]), "Menus change the next time they open.")
	_row("Colours for colour blindness", UiKit.toggle("ui/colour_safe"), "Uses blue and orange instead of green and red, and never colour alone.")
	_row("Camera shake", UiKit.slider("ui/camera_shake", 0.0, 1.0, 0.05), "Vibration at speed and on rough ground. Turn down if it is uncomfortable.")
	_heading("If something goes wrong")
	_note("Saves a text file with your system details, changed settings and the end of the game's log, to attach when you report a problem. Nothing is sent anywhere.")
	var report_line := HBoxContainer.new()
	var report_note := UiKit.label("", true, 15)
	report_line.add_child(UiKit.button("Save a problem report", func() -> void:
		var path := ProblemReport.save()
		if path == "":
			report_note.text = "Could not write the file."
		else:
			report_note.text = "Saved to %s" % path
			OS.shell_show_in_file_manager(path)))
	report_line.add_child(report_note)
	_body.add_child(report_line)
