class_name MainMenu
extends UiScreen
## The title and the main menu: the name of the game over the studio, then a row of
## tiles along the bottom with the sun on the horizon above the chosen one.

signal drive(opts: Dictionary)
signal wheel_test
signal settings
signal setup
signal garage
signal quit

var showroom: Showroom
var at_title := true
var _logo := TextureRect.new()
var _tiles: Array[UiTile] = []
var _line := UiHorizon.new()
var _shade: TextureRect
var _top_shade: TextureRect
var _open := 0.0 # 0 at the title, 1 at the menu
var _time := 0.0
var _last := 0

const SHARES := [2.25, 1.75, 1.35, 1.05, 1.05, 0.8]


func _backdrop() -> void:
	_top_shade = UiKit.shade(Color(UiKit.INK, 0.62), Color(UiKit.INK, 0.0), Vector2(0, 0), Vector2(0.62, 0.3))
	add_child(_top_shade)
	_shade = UiKit.shade(Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.9), Vector2(0, 0.52), Vector2(0, 1))
	add_child(_shade)


func _build() -> void:
	_slide = Vector2.ZERO
	_logo.texture = load("res://assets/ui/logo.svg")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	add_child(_line)
	var list := [
		["DRIVE", "", func() -> void: setup.emit()],
		["GARAGE", "", func() -> void: garage.emit()],
		["RACE CIRCUIT", "Laps against the clock", func() -> void: drive.emit({"start": 9})],
		["SETTINGS", "Everything", func() -> void: settings.emit()],
		["WHEEL", "Set up and test", func() -> void: wheel_test.emit()],
		["QUIT", "To the desktop", func() -> void: quit.emit()],
	]
	for i in list.size():
		var t := UiTile.new()
		t.title = list[i][0]
		t.line = list[i][1]
		t.pressed.connect(func() -> void:
			if _open > 0.5:
				_last = i
				UiKit.sound("select")
				(list[i][2] as Callable).call())
		t.focus_entered.connect(func() -> void:
			_last = i
			_line.go(t.position.x + t.size.x * 0.5))
		add_child(t)
		_tiles.append(t)
	_tiles[1].on_draw = func(t: UiTile, box: Rect2, _e: float) -> void:
		var c := VehicleSpecs.card(t.vehicle)
		UiKit.draw_badge(t, box.position + Vector2(10, 10), c["class"], int(c["rating"]), 22.0)
	_tiles[1].vehicle = String(Settings.base("drive/vehicle"))
	_tiles[2].icon = "track"
	_tiles[3].icon = "settings"
	_tiles[4].icon = "wheel"
	_tiles[5].icon = "quit"
	hints.note = "v%s" % ProjectSettings.get_setting("application/config/version")
	refresh()
	if not at_title:
		_open = 1.0
		_tiles[0].grab_focus.call_deferred()
	_apply_open()


## Brings the tiles up to date with what was chosen on other screens.
func refresh() -> void:
	var start := int(Settings.base("world/start"))
	_tiles[0].picture = UiPictures.place(start)
	var place: String = UiPictures.PLACES.get(start, UiPictures.PLACES[-1])[1]
	var weather := ""
	for w: Array in SettingsMenu.WEATHERS:
		if w[0] == Settings.base("world/weather"):
			weather = w[1]
	_tiles[0].line = "%s   %s   %s" % [place.capitalize(), UiKit.clock_text(float(Settings.base("world/time"))), "Changing weather" if weather == "Changing" else weather]
	var id := String(Settings.base("drive/vehicle"))
	_tiles[1].vehicle = id
	_tiles[1].line = VehicleSpecs.get_spec(id)["name"]
	for t in _tiles:
		t.queue_redraw()


func _place() -> void:
	if _tiles.is_empty():
		return
	var h := UiKit.px(196.0)
	var y := size.y - 74.0 - h
	var gap := 12.0
	var total := 0.0
	for s: float in SHARES:
		total += s
	var room := size.x - edge() * 2.0 - gap * (_tiles.size() - 1)
	var x := edge()
	for i in _tiles.size():
		var w := room * float(SHARES[i]) / total
		_tiles[i].position = Vector2(x, y)
		_tiles[i].size = Vector2(w, h)
		x += w + gap
	_line.position = Vector2(0, y - 42.0)
	_line.size = Vector2(size.x, 40.0)
	_line.go(_tiles[_last].position.x + _tiles[_last].size.x * 0.5, true)
	_apply_open()


func _apply_open() -> void:
	var e := smoothstep(0.0, 1.0, _open)
	var aspect := _logo.texture.get_size().y / _logo.texture.get_size().x
	var big := minf(size.x * 0.40, 760.0)
	var w := lerpf(big, 330.0, e)
	_logo.size = Vector2(w, w * aspect)
	_logo.position = Vector2(edge() - w * 0.002, lerpf(size.y * 0.36 - w * aspect * 0.5, 46.0, e))
	for i in _tiles.size():
		var t := _tiles[i]
		var late := clampf(_open * 1.9 - i * 0.14, 0.0, 1.0)
		late = 1.0 - pow(1.0 - late, 3.0)
		t.modulate.a = late
		t.position.y = size.y - 74.0 - t.size.y + (1.0 - late) * 70.0
		t.focus_mode = Control.FOCUS_ALL if _open > 0.3 and not leaving else Control.FOCUS_NONE
		t.mouse_filter = Control.MOUSE_FILTER_STOP if _open > 0.3 and not leaving else Control.MOUSE_FILTER_IGNORE
	_line.modulate.a = e
	hints.modulate.a = e
	hints.show_items([["accept", "SELECT"]] if at_title == false else [])
	queue_redraw()


## From the title to the menu.
func enter() -> void:
	if not at_title:
		return
	at_title = false
	UiKit.sound("start")
	if showroom != null:
		showroom.frame("main")
	set_process(true)


## Called when another screen has closed on top of this one.
func come_back() -> void:
	visible = true
	refresh()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)
	if showroom != null:
		showroom.frame("main")
	_tiles[_last].grab_focus.call_deferred()


func _process(dt: float) -> void:
	_time += dt
	if at_title:
		queue_redraw()
	elif _open < 1.0:
		_open = minf(1.0, _open + dt * 1.7)
		_apply_open()
		if _open > 0.3 and get_viewport().gui_get_focus_owner() == null:
			_tiles[_last].grab_focus()


func _draw() -> void:
	if not at_title and _open > 0.6:
		return
	# The start line under the name.
	var a := 1.0 - smoothstep(0.0, 0.4, _open)
	var y := size.y * 0.36 + minf(size.x * 0.47, 860.0) * 0.14 + 74.0
	var x := edge() + 4.0
	var pulse := 0.62 + 0.38 * sin(_time * 2.6)
	draw_line(Vector2(x, y - 34.0), Vector2(x + 60.0, y - 34.0), Color(UiKit.ACCENT, a), 3.0)
	UiKit.write_mid(self, "bold", x, y, "PRESS ANY BUTTON", UiKit.fs(24), Color(UiKit.TEXT, a * pulse))
	UiKit.write_mid(self, "body", x, y + 34.0, "An endless road, yours to drive.", UiKit.fs(17), Color(UiKit.DIM, a * 0.75))


func _input(event: InputEvent) -> void:
	if leaving or not is_visible_in_tree():
		return
	if at_title:
		var go: bool = (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventAction) and event.is_pressed()
		if go:
			get_viewport().set_input_as_handled()
			enter()


func close() -> void:
	pass
