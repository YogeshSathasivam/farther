class_name DriveSetup
extends Control
## Chosen before a drive: the vehicle and its colour, where and when to start,
## the weather and the traffic.

signal closed
signal start(opts: Dictionary)
signal vehicle_changed(id: String, colour: Color)

var _vehicle := ""
var _col: VBoxContainer
var _name: Label
var _blurb: Label
var _facts: Label
var _swatches: HBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vehicle = String(Settings.base("drive/vehicle"))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	margin.add_theme_constant_override("margin_left", 60)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)
	_col = UiKit.vbox(10)
	var panel := UiKit.panel(_col, Vector2(600, 0))
	margin.add_child(panel)
	_col.add_child(UiKit.title("Choose your drive", 30))

	var pick := UiKit.hbox(10)
	var prev := UiKit.button("  <  ", _step.bind(-1))
	_name = UiKit.title("", 26)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pick.add_child(prev)
	pick.add_child(_name)
	pick.add_child(UiKit.button("  >  ", _step.bind(1)))
	_col.add_child(pick)
	_blurb = UiKit.label("", true, 16)
	_col.add_child(_blurb)
	_facts = UiKit.label("", false, 15)
	_col.add_child(_facts)
	_swatches = UiKit.hbox(6)
	_col.add_child(_swatches)

	_col.add_child(UiKit.row("Start in", UiKit.choice("world/start", SettingsMenu.STARTS)))
	_col.add_child(UiKit.row("Time of day", UiKit.slider_fn(func() -> float: return float(Settings.base("world/time")), func(v: float) -> void: Settings.put_base("world/time", v), 0.0, 23.75, 0.25, "clock", 1.0)))
	_col.add_child(UiKit.row("Weather", UiKit.choice("world/weather", SettingsMenu.WEATHERS)))
	_col.add_child(UiKit.row("Season", UiKit.choice("world/season", SettingsMenu.SEASONS)))
	_col.add_child(UiKit.row("Traffic", UiKit.choice_fn(func() -> Variant: return Settings.base("traffic/preset"), func(v: Variant) -> void: Traffic.apply_preset(v), SettingsMenu.TRAFFIC_PRESETS)))
	var seed_row := UiKit.hbox(10)
	var edit := LineEdit.new()
	edit.text = str(int(Settings.base("world/seed")))
	edit.custom_minimum_size.x = 150
	edit.text_changed.connect(func(t: String) -> void:
		if t.is_valid_int():
			Settings.put_base("world/seed", int(t)))
	seed_row.add_child(edit)
	seed_row.add_child(UiKit.button("New world", func() -> void:
		var n := randi_range(1, 99999999)
		Settings.put_base("world/seed", n)
		edit.text = str(n)))
	_col.add_child(UiKit.row("World number", seed_row, "The same number always gives the same world."))
	for r in _col.get_children():
		if r is HBoxContainer and r.get_child_count() == 2 and r.get_child(0) is VBoxContainer:
			(r.get_child(0) as Control).custom_minimum_size.x = 200

	var buttons := UiKit.hbox(10)
	var go := UiKit.button("Start driving", func() -> void:
		Settings.put_base("drive/vehicle", _vehicle)
		Settings.save()
		start.emit({"scene": "world", "vehicle": _vehicle})
		queue_free(), 260)
	go.modulate = UiKit.ACCENT.lerp(Color.WHITE, 0.4)
	buttons.add_child(go)
	buttons.add_child(UiKit.button("Back", close))
	_col.add_child(buttons)
	_refresh()
	go.grab_focus.call_deferred()


func close() -> void:
	Settings.save()
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _step(by: int) -> void:
	var i := VehicleSpecs.ORDER.find(_vehicle)
	_vehicle = VehicleSpecs.ORDER[posmod(i + by, VehicleSpecs.ORDER.size())]
	Settings.put_base("drive/vehicle", _vehicle)
	_refresh()


func _refresh() -> void:
	var spec := VehicleSpecs.get_spec(_vehicle)
	_name.text = spec["name"]
	_blurb.text = spec["blurb"]
	# Peak power from the torque curve: kW = Nm x rpm / 9549.
	var curve: Array = spec["torque_curve"]
	var kw := 0.0
	for i in range(0, curve.size(), 2):
		kw = maxf(kw, float(curve[i]) * float(curve[i + 1]) / 9549.0)
	kw *= 1.0 + float(spec.get("turbo_gain", 0.0))
	var drive_names := {"FWD": "Front-wheel drive", "RWD": "Rear-wheel drive", "AWD": "All-wheel drive", "4WD": "Four-wheel drive"}
	var mph: bool = Settings.base("drive/units") == "mph"
	var power := "%d hp" % int(kw * 1.341) if mph else "%d kW" % int(kw)
	var weight := "%d lb" % int(float(spec["mass"]) * 2.2046) if mph else "%d kg" % int(spec["mass"])
	_facts.text = "%s     %s     %s     %s" % [power, weight, drive_names.get(String(spec["drive"]), String(spec["drive"])), "Electric" if spec.get("electric", false) else "%d gears" % (spec["gears"] as Array).size()]
	for c in _swatches.get_children():
		_swatches.remove_child(c)
		c.queue_free()
	var chosen := int(Settings.for_vehicle(_vehicle, "drive/paint"))
	for i in range(-1, VehicleSpecs.PAINTS.size()):
		var colour: Color = spec["paint"] if i < 0 else VehicleSpecs.PAINTS[i][1]
		var b := Button.new()
		b.custom_minimum_size = Vector2(36, 36)
		b.tooltip_text = "As built" if i < 0 else String(VehicleSpecs.PAINTS[i][0])
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = colour.lerp(Color.WHITE, 0.08)
			sb.set_corner_radius_all(18)
			sb.set_border_width_all(3 if i == chosen or state == "focus" else 1)
			sb.border_color = UiKit.ACCENT if i == chosen else (Color.WHITE if state != "normal" else Color(1, 1, 1, 0.3))
			b.add_theme_stylebox_override(state, sb)
		b.pressed.connect(func() -> void:
			if i < 0:
				Settings.clear_own(_vehicle, "drive/paint")
			else:
				Settings.put_own(_vehicle, "drive/paint", i)
			_refresh())
		_swatches.add_child(b)
	vehicle_changed.emit(_vehicle, VehicleSpecs.paint_colour(_vehicle))
