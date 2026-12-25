class_name DriveSetup
extends UiScreen
## Where to drive and when: the kind of country as pictures, the time of day as a strip of
## sky, then weather, season, traffic and the world number.

signal start(opts: Dictionary)
signal garage

const WEATHER_ICONS := {"dynamic": "dynamic", "clear": "clear", "fair": "fair", "cloudy": "cloudy", "overcast": "overcast", "rain": "rain", "storm": "storm", "fog": "fog", "snow": "snow"}

var _photo := "" # names, see UiPictures.named
var _old_photo := ""
var _mix := 1.0
var _tint := Color.WHITE
var _places: UiStrip
var _lines: VBoxContainer
var _foot: HBoxContainer
var _seed: UiRow
var _go: UiButton
var _car := Control.new()
var _car_hover := false


func _build() -> void:
	_slide = Vector2(0, 26)
	add_to_group("vehicle_pictures") # drawn again when a photograph has come
	_photo = UiPictures.place_name(int(Settings.base("world/start")))
	_tint = _light()
	var places: Array = []
	for p: Array in SettingsMenu.STARTS:
		places.append([p[0], String(UiPictures.PLACES[p[0]][1]).trim_prefix("A ").trim_prefix("AN "), UiPictures.place_name(p[0])])
	_places = UiStrip.make("", places, func() -> Variant: return int(Settings.base("world/start")), func(v: Variant) -> void: Settings.put_base("world/start", v))
	_places.photos = true
	_places.tall = 148.0
	_places.changed.connect(func() -> void:
		_old_photo = _photo
		_photo = UiPictures.place_name(int(Settings.base("world/start")))
		_mix = 0.0)
	content.add_child(_places)
	_lines = UiKit.vbox(6)
	content.add_child(_lines)
	_lines.add_child(UiDay.new())
	var weather: Array = []
	for w: Array in SettingsMenu.WEATHERS:
		weather.append([w[0], w[1], WEATHER_ICONS.get(w[0], "cloudy")])
	_lines.add_child(UiStrip.make("WEATHER", weather, func() -> Variant: return Settings.base("world/weather"), func(v: Variant) -> void: Settings.put_base("world/weather", v)))
	var seasons: Array = []
	for s: Array in SettingsMenu.SEASONS:
		seasons.append([s[0], s[1], s[0]])
	_lines.add_child(UiStrip.make("SEASON", seasons, func() -> Variant: return Settings.base("world/season"), func(v: Variant) -> void: Settings.put_base("world/season", v)))
	_lines.add_child(UiStrip.make("TRAFFIC", SettingsMenu.TRAFFIC_PRESETS, func() -> Variant: return Settings.base("traffic/preset"), func(v: Variant) -> void: Traffic.apply_preset(v)))
	_foot = UiKit.hbox(8)
	_lines.add_child(_foot)
	_seed = UiRow.new()
	_seed.kind = "text"
	_seed.numbers_only = true
	_seed.title = "World number"
	_seed.tall = 56.0
	_seed.getter = func() -> String: return str(int(Settings.base("world/seed")))
	_seed.setter = func(t: String) -> void:
		if t.is_valid_int():
			Settings.put_base("world/seed", int(t))
	_foot.add_child(_seed)
	var mix := UiKit.button("NEW WORLD", _shuffle, 190)
	mix.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_foot.add_child(mix)
	_go = UiKit.button("START DRIVE", _start, 420)
	_go.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_go.add_theme_font_override("font", UiKit.font("wide"))
	_go.add_theme_font_size_override("font_size", UiKit.fs(24))
	_foot.add_child(_go)
	_car.mouse_filter = Control.MOUSE_FILTER_STOP
	_car.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_car.add_to_group("vehicle_pictures")
	_car.draw.connect(_draw_car)
	_car.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_to_garage())
	_car.mouse_entered.connect(func() -> void:
		_car_hover = true
		_car.queue_redraw())
	_car.mouse_exited.connect(func() -> void:
		_car_hover = false
		_car.queue_redraw())
	content.add_child(_car)
	hints.show_items([["accept", "START DRIVE"], ["sides", "CHANGE"], ["x", "NEW WORLD"], ["y", "GARAGE"], ["back", "BACK"]])
	_places.grab_focus.call_deferred()


func _place() -> void:
	if _lines == null:
		return
	var need := _lines.get_combined_minimum_size().y
	_lines.position = Vector2(0, content.size.y - need - 8.0)
	_lines.size = Vector2(content.size.x, need)
	var h := UiKit.px(148.0)
	_places.position = Vector2(0, _lines.position.y - h - 14.0)
	_places.size = Vector2(content.size.x, h)
	_car.size = Vector2(UiKit.px(330.0), UiKit.px(150.0))
	_car.position = Vector2(content.size.x - _car.size.x, 0)


func _shuffle() -> void:
	Settings.put_base("world/seed", randi_range(1, 99999999))
	_seed.queue_redraw()


func _start() -> void:
	if leaving:
		return
	Settings.save()
	UiKit.sound("start")
	start.emit({"scene": "world", "vehicle": String(Settings.base("drive/vehicle"))})


func _to_garage() -> void:
	if not leaving:
		UiKit.sound("select")
		garage.emit()


func _button(event: InputEvent) -> bool:
	if _seed.editing:
		return false
	if event.is_action_pressed("menu_x"):
		UiKit.sound("select")
		_shuffle()
	elif event.is_action_pressed("menu_y"):
		_to_garage()
	elif event.is_action_pressed("ui_accept"):
		# Accept starts the drive from anywhere, except on the two things that have a use for it.
		var on := get_viewport().gui_get_focus_owner()
		if on is UiRow or on is UiButton:
			return false
		_start()
	else:
		return false
	return true


## The light of the chosen hour and weather, laid over the photograph.
func _light() -> Color:
	var h := float(Settings.base("world/time"))
	var day := smoothstep(5.2, 8.5, h) * (1.0 - smoothstep(17.2, 20.4, h))
	var low := maxf(1.0 - absf(h - 7.0) / 1.7, 1.0 - absf(h - 18.7) / 1.7)
	var c := Color(0.13, 0.17, 0.32).lerp(Color(1, 1, 1), day)
	c = c.lerp(Color(1.0, 0.66, 0.44), clampf(low, 0.0, 1.0) * 0.8)
	match String(Settings.base("world/weather")):
		"overcast", "rain", "fog", "snow":
			c = c * Color(0.74, 0.78, 0.84)
		"storm":
			c = c * Color(0.5, 0.55, 0.65)
	return Color(c, 1.0)


func _process(dt: float) -> void:
	var want := _light()
	_mix = minf(1.0, _mix + dt * 3.0)
	_tint = _tint.lerp(want, 1.0 - exp(-dt * 6.0))
	if _mix >= 1.0 and absf(_tint.r - want.r) + absf(_tint.g - want.g) + absf(_tint.b - want.b) < 0.004:
		if _tint == want:
			return # nothing moves, so nothing is drawn
		_tint = want
	queue_redraw()


func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	var zoom := 1.03
	draw_rect(full, UiKit.INK)
	if _mix < 1.0 and _old_photo != "":
		UiPictures.cover(self, UiPictures.named(_old_photo), full, _tint, zoom)
	UiPictures.cover(self, UiPictures.named(_photo), full, Color(_tint, _mix), zoom)
	_fall(0.0, size.y * 0.26, 0.5, 0.0)
	_fall(size.y * 0.36, size.y * 0.66, 0.0, 0.66)
	_fall(size.y * 0.66, size.y, 0.66, 0.92)
	var x := content.position.x
	var info: Array = UiPictures.PLACES.get(int(Settings.base("world/start")), UiPictures.PLACES[-1])
	UiKit.write(self, "bold", Vector2(x, content.position.y), "WHERE TO", UiKit.fs(16), UiKit.ACCENT_HI)
	UiKit.write(self, "wide", Vector2(x - 4.0, content.position.y + UiKit.px(18.0)), info[1], UiKit.fs(72), UiKit.TEXT)
	UiKit.write(self, "body", Vector2(x, content.position.y + UiKit.px(18.0) + UiKit.fs(72) * 1.22), info[2], UiKit.fs(18), Color(UiKit.TEXT, 0.9))


func _fall(y0: float, y1: float, a0: float, a1: float) -> void:
	draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(size.x, y0), Vector2(size.x, y1), Vector2(0, y1)]), PackedColorArray([Color(UiKit.INK, a0), Color(UiKit.INK, a0), Color(UiKit.INK, a1), Color(UiKit.INK, a1)]))


func _draw_car() -> void:
	var s := _car.size
	var id := String(Settings.base("drive/vehicle"))
	var card := VehicleSpecs.card(id)
	_car.draw_rect(Rect2(Vector2.ZERO, s), Color(UiKit.INK, 0.72))
	if _car_hover:
		_car.draw_rect(Rect2(Vector2.ZERO, s), UiKit.PLATE, false, 3.0)
	var foot := UiKit.px(44.0)
	var t := UiPictures.vehicle(id)
	if t != null:
		var k := minf((s.x - 20.0) / t.get_width(), (s.y - foot - 8.0) / t.get_height())
		var d := t.get_size() * k
		_car.draw_texture_rect(t, Rect2(Vector2((s.x - d.x) * 0.5, (s.y - foot - d.y) * 0.5 + 6.0), d), false)
	_car.draw_rect(Rect2(0, s.y - foot, s.x, foot), Color(0, 0, 0, 0.35))
	UiKit.write_mid(_car, "bold", 14.0, s.y - foot * 0.5, String(card["model"]).to_upper(), UiKit.fs(16), UiKit.TEXT)
	UiKit.draw_badge(_car, Vector2(s.x - 74.0, s.y - foot * 0.5 - 10.0), card["class"], int(card["rating"]), 20.0)
