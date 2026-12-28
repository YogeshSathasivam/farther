class_name MainMenu
extends UiScreen
## The title and the main menu over the photographs of Slides: the name of the game, then the choices along the
## bottom, Career and Free drive first, with the sun on the horizon above the chosen one.

signal drive(opts: Dictionary)
signal wheel_test
signal settings
signal setup
signal career
signal garage
signal quit

var at_title := true
var intro := 0.0 # 1 while the opening screen is up: only the name shows, in the middle
var _wants_in := false # a button was pressed during the intro
var _logo := TextureRect.new()
var _tiles: Array[UiTile] = []
var _line := UiHorizon.new()
var _shade: TextureRect
var _top_shade: TextureRect
var _side_shade: TextureRect # under the words of the title, whatever photograph is behind them
var _open := 0.0 # 0 at the title, 1 at the menu
var _last := 0
var _homes: Array[Vector2] = []
var _soft: TextureRect

## How the width is shared: Career, Free drive, Garage, then two columns of slim tiles.
const SHARES := [2.2, 2.2, 1.6, 1.35, 1.2]


const LOGO_BOX := Vector2(330.0, 72.0) # it fits in this in the menu, and on the loading screen
const CAREER := 0
const FREE := 1
const GARAGE := 2


func _backdrop() -> void:
	_top_shade = UiKit.shade(Color(UiKit.INK, 0.55), Color(UiKit.INK, 0.0), Vector2(0, 0.2), Vector2(0.58, 0.42))
	add_child(_top_shade)
	_side_shade = UiKit.shade(Color(UiKit.INK, 0.72), Color(UiKit.INK, 0.0), Vector2(0, 0.42), Vector2(0.6, 0.42))
	add_child(_side_shade)
	_shade = UiKit.shade(Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.82), Vector2(0, 0.58), Vector2(0, 1))
	add_child(_shade)
	for s: TextureRect in [_top_shade, _side_shade, _shade]:
		s.show_behind_parent = true # under the words, not over them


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
		["CAREER", "Taxi, truck, bus and deliveries", func() -> void: career.emit()],
		["FREE DRIVE", "", func() -> void: setup.emit()],
		["GARAGE", "", func() -> void: garage.emit()],
		["RACE CIRCUIT", "Laps against the clock", func() -> void: drive.emit({"start": 9})],
		["SETTINGS", "", func() -> void: settings.emit()],
		["WHEEL", "Set up and test", func() -> void: wheel_test.emit()],
		["QUIT", "", func() -> void: quit.emit()],
	]
	for i in list.size():
		var t := UiTile.new()
		t.title = list[i][0]
		t.line = list[i][1]
		t.slim = i >= 3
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
	# Which tile is next to which: with one more row on the right, guessing from places is not dependable.
	for link: Array in [[0, 6, 1], [1, 0, 2], [2, 1, 3], [3, 2, 4], [4, 3, 0], [5, 2, 6], [6, 5, 0]]:
		var t := _tiles[link[0]]
		t.focus_neighbor_left = t.get_path_to(_tiles[link[1]])
		t.focus_neighbor_right = t.get_path_to(_tiles[link[2]])
	for link: Array in [[3, 5], [4, 6]]:
		_tiles[link[0]].focus_neighbor_bottom = _tiles[link[0]].get_path_to(_tiles[link[1]])
		_tiles[link[1]].focus_neighbor_top = _tiles[link[1]].get_path_to(_tiles[link[0]])
	_tiles[CAREER].place = "career" if UiPictures.exists("career") else UiPictures.place_name(7)
	_tiles[GARAGE].on_draw = func(t: UiTile, box: Rect2, _e: float) -> void:
		var c := VehicleSpecs.card(t.vehicle)
		UiKit.draw_badge(t, box.position + Vector2(10, 10), c["class"], int(c["rating"]), 22.0)
	_tiles[GARAGE].vehicle = String(Settings.base("drive/vehicle"))
	for pair: Array in [[3, "track"], [4, "settings"], [5, "wheel"], [6, "quit"]]:
		_tiles[pair[0]].icon = pair[1]
	_last = FREE
	hints.note_colour = Color(UiKit.TEXT, 0.8)
	hints.note = "%s   v%s" % [UiKit.MAKER, ProjectSettings.get_setting("application/config/version")]
	refresh()
	if not at_title:
		_open = 1.0
		if intro <= 0.0:
			_tiles[_last].grab_focus.call_deferred()
	_apply_open()


## Brings the tiles up to date with what was chosen on other screens.
func refresh() -> void:
	var start := int(Settings.base("world/start"))
	_tiles[FREE].place = UiPictures.place_name(start)
	var place: String = UiPictures.PLACES.get(start, UiPictures.PLACES[-1])[1]
	var weather := ""
	for w: Array in SettingsMenu.WEATHERS:
		if w[0] == Settings.base("world/weather"):
			weather = w[1]
	_tiles[FREE].line = "%s   %s   %s" % [place.capitalize(), UiKit.clock_text(float(Settings.base("world/time"))), "Changing weather" if weather == "Changing" else weather]
	var id := String(Settings.base("drive/vehicle"))
	_tiles[GARAGE].vehicle = id
	_tiles[GARAGE].line = VehicleSpecs.get_spec(id)["name"]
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
	var room := size.x - edge() * 2.0 - gap * (SHARES.size() - 1)
	var x := edge()
	for i in SHARES.size():
		var w := room * float(SHARES[i]) / total
		if i < 3:
			_tiles[i].position = Vector2(x, y)
			_tiles[i].size = Vector2(w, h)
		else:
			for k in 2:
				var t := _tiles[3 + (i - 3) + k * 2]
				t.size = Vector2(w, (h - gap) * 0.5)
				t.position = Vector2(x, y + k * (t.size.y + gap))
		_homes.clear()
		x += w + gap
	for t in _tiles:
		_homes.append(t.position)
	_line.position = Vector2(0, y - 42.0)
	_line.size = Vector2(size.x, 40.0)
	_line.go(_tiles[_last].position.x + _tiles[_last].size.x * 0.5, true)
	_apply_open()


func _apply_open() -> void:
	var e := smoothstep(0.0, 1.0, _open)
	var aspect := _logo.texture.get_size().y / _logo.texture.get_size().x
	var w := lerpf(_title_width(), UiKit.logo_size(LOGO_BOX).x, e)
	var at := Vector2(edge() - w * 0.002, lerpf(size.y * 0.36 - w * aspect * 0.5, 46.0, e))
	if intro > 0.0: # where the start-up picture has it (WarmUp.logo_box)
		var k := smoothstep(0.0, 1.0, intro)
		var box := WarmUp.logo_box(size)
		w = lerpf(w, box.size.x, k)
		at = at.lerp(box.position, k)
	_logo.size = Vector2(w, w * aspect)
	_logo.position = at
	for i in _tiles.size():
		var t := _tiles[i]
		var late := clampf(_open * 1.9 - mini(i, 4) * 0.14, 0.0, 1.0)
		late = 1.0 - pow(1.0 - late, 3.0)
		t.modulate.a = late * (1.0 - intro)
		t.position.y = (_homes[i].y if i < _homes.size() else t.position.y) + (1.0 - late) * 70.0
		t.focus_mode = Control.FOCUS_ALL if _open > 0.3 and intro <= 0.0 and not leaving else Control.FOCUS_NONE
		t.mouse_filter = Control.MOUSE_FILTER_STOP if _open > 0.3 and intro <= 0.0 and not leaving else Control.MOUSE_FILTER_IGNORE
	_line.modulate.a = e * (1.0 - intro)
	hints.modulate.a = e * (1.0 - intro)
	hints.show_items([["accept", "SELECT"]] if at_title == false else [])
	queue_redraw()


func _title_width() -> float:
	return UiKit.logo_size(Vector2(minf(size.x * 0.40, 760.0), size.y * 0.24)).x


## From the title to the menu.
func enter() -> void:
	if not at_title:
		return
	at_title = false
	UiKit.sound("start")
	set_process(true)


## Called when another screen has closed on top of this one.
func come_back() -> void:
	visible = true
	refresh()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)
	_tiles[_last].grab_focus.call_deferred()


## The opening screen goes: the name moves from the middle to its place at the side.
func reveal() -> void:
	var t := create_tween()
	t.tween_method(func(v: float) -> void:
		intro = v
		_apply_open(), 1.0, 0.0, 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_callback(func() -> void:
		if at_title:
			if _wants_in:
				enter()
		else:
			_tiles[_last].grab_focus())


func _process(dt: float) -> void:
	_top_shade.modulate.a = 1.0 - intro
	_side_shade.modulate.a = (1.0 - intro) * (1.0 - smoothstep(0.0, 1.0, _open))
	_shade.modulate.a = (1.0 - intro) * lerpf(0.35, 1.0, smoothstep(0.0, 1.0, _open)) # there are tiles to read only in the menu
	if intro > 0.0:
		return
	if not at_title and _open < 1.0:
		_open = minf(1.0, _open + dt * 1.7)
		_apply_open()
		if _open > 0.3 and get_viewport().gui_get_focus_owner() == null:
			_tiles[_last].grab_focus()


func _draw() -> void:
	if (not at_title and _open > 0.6) or intro > 0.4:
		return
	# The start line under the name.
	var a := (1.0 - smoothstep(0.0, 0.4, _open)) * (1.0 - smoothstep(0.0, 0.4, intro))
	var y := size.y * 0.36 + _title_width() * _logo.texture.get_height() / _logo.texture.get_width() * 0.5 + 92.0
	var x := edge() + 4.0
	draw_line(Vector2(x, y - 34.0), Vector2(x + 60.0, y - 34.0), Color(UiKit.ACCENT, a), 3.0)
	UiKit.write_mid(self, "bold", x, y, "PRESS ANY BUTTON", UiKit.fs(24), Color(UiKit.PLATE, a))
	UiKit.write_mid(self, "body", x, y + 34.0, "An endless road, yours to drive.", UiKit.fs(17), Color(UiKit.TEXT, a * 0.92))
	UiKit.write_mid(self, "strong", x, size.y - 46.0, UiKit.MAKER, UiKit.fs(16), Color(UiKit.TEXT, a * 0.85))


func _input(event: InputEvent) -> void:
	if leaving or not is_visible_in_tree():
		return
	if at_title:
		var go: bool = (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventAction) and event.is_pressed()
		if go:
			get_viewport().set_input_as_handled()
			if intro > 0.0:
				_wants_in = true
			else:
				enter()


func close() -> void:
	pass
