class_name Garage
extends UiScreen
## Choosing a vehicle, and changing how it looks. The car stands in the studio; the
## camera goes to whatever part is being changed.

const BARS := [["speed", "TOP SPEED"], ["accel", "ACCELERATION"], ["braking", "BRAKING"], ["handling", "CORNERING"], ["offroad", "OFF ROAD"]]
const DRIVES := {"FWD": "Front-wheel drive", "RWD": "Rear-wheel drive", "AWD": "All-wheel drive", "4WD": "Four-wheel drive"}
## Which way to look at the car for a group of options, and for single options that need another view.
const GROUP_SHOTS := {"paint": "paint", "wheels": "wheels", "body": "body", "interior": "interior"}
const OPTION_SHOTS := {"drive/two_tone": "roof", "drive/spoiler": "back", "drive/plate": "back", "drive/ride_height": "garage", "drive/tint": "garage"}
const GROUP_ICONS := {"paint": "paint", "wheels": "wheels", "body": "body", "interior": "interior"}

var showroom: Showroom
var customising := false
var group := 0

var _id := ""
var _card := {}
var _facts := Control.new()
var _shown := {} # the bars as drawn, moving towards the card
var _tiles: Array[UiTile] = []
var _line := UiHorizon.new()
var _wait := 0.0
var _tabs := UiTabs.new()
var _scroll := ScrollContainer.new()
var _rows: VBoxContainer
var _drag := false
var _row_now := 0.0 # where the row of vehicles starts, and where it is sliding to
var _row_want := 0.0


func _backdrop() -> void:
	add_child(UiKit.shade(Color(UiKit.INK, 0.86), Color(UiKit.INK, 0.0), Vector2(0, 0.4), Vector2(0.46, 0.4)))
	add_child(UiKit.shade(Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.88), Vector2(0, 0.62), Vector2(0, 0.98)))


func _build() -> void:
	_slide = Vector2(-22, 0)
	_id = String(Settings.base("drive/vehicle"))
	if not VehicleSpecs.ORDER.has(_id):
		_id = VehicleSpecs.ORDER[0]
	_card = VehicleSpecs.card(_id)
	for b: Array in BARS:
		_shown[b[0]] = 0.0
	_facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_facts.draw.connect(_draw_facts)
	content.add_child(_facts)
	add_child(_line)
	for id: String in VehicleSpecs.ORDER:
		var spec := VehicleSpecs.get_spec(id)
		var t := UiTile.new()
		t.vehicle = id
		t.title = String(spec["model"])
		t.line = String(spec["kind"])
		t.on_draw = func(tile: UiTile, box: Rect2, _e: float) -> void:
			var c := VehicleSpecs.card(tile.vehicle)
			UiKit.draw_badge(tile, box.position + Vector2(8, 8), c["class"], int(c["rating"]), 18.0)
			if tile.vehicle == String(Settings.base("drive/vehicle")):
				UiIcons.draw(tile, "star", Vector2(box.end.x - 18.0, box.position.y + 18.0), 18.0, UiKit.ACCENT)
		t.focus_entered.connect(_choose.bind(id, t))
		t.pressed.connect(_accept)
		add_child(t)
		_tiles.append(t)
	var names: Array = []
	for g: Dictionary in VehicleOptions.GROUPS:
		names.append(String(g["name"]).to_upper())
	_tabs.names = names
	_tabs.picked.connect(_show_group)
	add_child(_tabs)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	add_child(_scroll)
	_rows = UiKit.vbox(3)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
	_switch(customising)


func _place() -> void:
	if _tiles.is_empty():
		return
	_facts.size = Vector2(minf(content.size.x * 0.31, 470.0), content.size.y)
	var h := UiKit.px(150.0)
	var y := size.y - 74.0 - h
	var gap := 10.0
	var room := size.x - edge() * 2.0
	var w := clampf((room - gap * (_tiles.size() - 1)) / _tiles.size(), UiKit.px(168.0), 250.0)
	for t in _tiles:
		t.size = Vector2(w, h)
		t.position.y = y
	_slide_row(true)
	_line.position = Vector2(0, y - 42.0)
	_line.size = Vector2(size.x, 40.0)
	_point_line(true)
	_tabs.position = Vector2(edge(), 44.0 + UiKit.px(104.0))
	_tabs.size = Vector2(minf(520.0 + 60.0 * (float(Settings.v("ui/text_scale")) - 1.0), room), UiKit.px(58.0))
	var top := _tabs.position.y + _tabs.size.y + 10.0
	_scroll.position = Vector2(edge(), top)
	_scroll.size = Vector2(_tabs.size.x, size.y - top - 80.0)


## The row is longer than the screen: it slides so that the chosen vehicle and its neighbours are in view.
func _slide_row(at_once: bool) -> void:
	var step := _tiles[0].size.x + 10.0
	var all := step * _tiles.size() - 10.0
	var from := size.x * 0.5 - all * 0.5
	if all > size.x - edge() * 2.0:
		from = clampf(size.x * 0.5 - step * (VehicleSpecs.ORDER.find(_id) + 0.5), size.x - edge() - all, edge())
	_row_want = from
	if at_once:
		_row_now = from
		_lay_row()


func _lay_row() -> void:
	for i in _tiles.size():
		_tiles[i].position.x = _row_now + (_tiles[i].size.x + 10.0) * i


func _point_line(at_once: bool = false) -> void:
	var i := VehicleSpecs.ORDER.find(_id)
	if i >= 0 and i < _tiles.size():
		_line.go(_row_want + (_tiles[i].size.x + 10.0) * i + _tiles[i].size.x * 0.5, at_once)


## Between picking a car and changing it.
func _switch(to_custom: bool) -> void:
	customising = to_custom
	for t in _tiles:
		t.visible = not to_custom
	_line.visible = not to_custom
	_tabs.visible = to_custom
	_scroll.visible = to_custom
	if to_custom:
		hints.show_items([["sides", "CHANGE"], ["page_left page_right", "SECTION"], ["x", "AS BUILT"], ["back", "DONE"]])
		_show_group(group)
	else:
		hints.show_items([["accept", "DRIVE THIS ONE"], ["y", "CUSTOMISE"], ["back", "BACK"]])
		if showroom != null:
			showroom.frame("garage")
		var i := maxi(VehicleSpecs.ORDER.find(_id), 0)
		_tiles[i].grab_focus.call_deferred()
	hints.note = "Drag to turn the car" if UiNav.device == "keys" else "Right stick turns the car"
	_facts.queue_redraw()


func _choose(id: String, _t: UiTile) -> void:
	var same := id == _id
	_id = id
	_slide_row(false)
	_point_line()
	if same:
		return
	_card = VehicleSpecs.card(id)
	_wait = 0.12 # so running along the row does not build every car on the way
	_facts.queue_redraw()


func _accept() -> void:
	UiKit.sound("select")
	Settings.put_base("drive/vehicle", _id)
	close()


func back() -> void:
	if customising:
		UiKit.sound("back")
		Settings.save()
		_switch(false)
		return
	UiKit.sound("back")
	if showroom != null:
		showroom.show_vehicle(String(Settings.base("drive/vehicle")))
	close()


func _button(event: InputEvent) -> bool:
	for r in _rows.get_children():
		if r is UiRow and (r as UiRow).editing:
			return false
	if event.is_action_pressed("menu_y") and not customising:
		UiKit.sound("select")
		_switch(true)
	elif customising and event.is_action_pressed("menu_page_left"):
		_tabs.pick(group - 1)
	elif customising and event.is_action_pressed("menu_page_right"):
		_tabs.pick(group + 1)
	else:
		return false
	return true


## Opens a group of options by its id, for the command line.
func open_group(id: String) -> void:
	for i in VehicleOptions.GROUPS.size():
		if String(VehicleOptions.GROUPS[i]["id"]) == id:
			group = i
	_switch(true)


func _show_group(i: int) -> void:
	group = i
	_tabs.current = i
	_tabs.pick(i, true)
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	for o: Dictionary in VehicleOptions.groups_for(_id)[i]["options"]:
		_rows.add_child(_line_for(o))
	_scroll.scroll_vertical = 0
	_look(String(GROUP_SHOTS.get(VehicleOptions.GROUPS[i]["id"], "garage")))
	if _rows.get_child_count() > 0:
		(_rows.get_child(0) as Control).grab_focus.call_deferred()


func _look(shot: String) -> void:
	if showroom != null and showroom.shot != shot:
		showroom.frame(shot)


func _applied() -> void:
	if showroom != null:
		showroom.refresh_options()
	_facts.queue_redraw()


## The line on the screen for one entry in VehicleOptions.GROUPS.
func _line_for(o: Dictionary) -> Control:
	var key: String = o["key"]
	var id := _id
	var get_it := func() -> Variant: return VehicleOptions.get_value(id, key)
	var set_it := func(v: Variant) -> void:
		Settings.put_own(id, key, v)
		_applied()
	var clear := func() -> void:
		Settings.clear_own(id, key)
		_applied()
	var shot := String(OPTION_SHOTS.get(key, GROUP_SHOTS.get(VehicleOptions.GROUPS[group]["id"], "garage")))
	var as_built: bool = VehicleOptions.DEFAULTS.get(key) is int and int(VehicleOptions.DEFAULTS[key]) == -1
	if o["kind"] == "colour":
		var s := UiSwatches.new()
		s.title = o["label"]
		s.getter = func() -> Variant: return int(VehicleOptions.get_value(id, key))
		s.setter = func(v: Variant) -> void:
			if int(v) < 0:
				clear.call()
			else:
				set_it.call(int(v))
		var built := Color(-1, 0, 0)
		if key == "drive/paint":
			built = VehicleSpecs.get_spec(id)["paint"]
		elif key == "drive/stripe":
			built = (VehicleSpecs.get_spec(id)["look"] as Dictionary).get("stripe", built)
		s.choices = [[-1, "As built", built]]
		var list := VehicleOptions.colours(o["values"])
		for k in list.size():
			s.choices.append([k, list[k][0], list[k][1]])
		s.focused.connect(_look.bind(shot))
		return s
	var r: UiRow
	match String(o["kind"]):
		"choice":
			var list: Array = []
			if as_built:
				list.append([-1, "As built"])
			for k in (o["values"] as Array).size():
				list.append([k, o["values"][k]])
			r = UiRow.choice(o["label"], "", get_it, set_it, list)
		"range":
			r = UiRow.span(o["label"], "", get_it, set_it, float(o["min"]), float(o["max"]), float(o["step"]), func(v: float) -> String:
				return "Standard" if is_zero_approx(v) else ("%+.0f%%" % (v * 100.0)))
		_:
			r = UiRow.new()
			r.kind = "text"
			r.title = o["label"]
			r.max_length = int(o.get("max_length", 8))
			r.getter = func() -> String:
				var t := String(VehicleOptions.get_value(id, key))
				return t if t != "" else "As built"
			r.setter = func(t: String) -> void:
				if t.strip_edges() == "" or t == "As built":
					clear.call()
				else:
					set_it.call(t)
	r.value_from = 0.4
	r.resetter = clear
	r.focused.connect(func(_r: UiRow) -> void: _look(shot))
	return r


func _process(dt: float) -> void:
	if leaving:
		return
	if _wait > 0.0:
		_wait -= dt
		if _wait <= 0.0 and showroom != null:
			showroom.show_vehicle(_id, Color(-1, 0, 0), true)
	if absf(_row_want - _row_now) > 0.2 and not _tiles.is_empty():
		_row_now = lerpf(_row_now, _row_want, 1.0 - exp(-dt * 11.0))
		_lay_row()
	var moving := false
	for b: Array in BARS:
		var want := float(_card[b[0]])
		var now := float(_shown[b[0]])
		if absf(want - now) > 0.001:
			_shown[b[0]] = lerpf(now, want, 1.0 - exp(-dt * 7.0))
			moving = true
	if moving:
		_facts.queue_redraw()
	if showroom != null and Controls.gamepad >= 0:
		var stick := Vector2(Input.get_joy_axis(Controls.gamepad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(Controls.gamepad, JOY_AXIS_RIGHT_Y))
		if stick.length() > 0.2:
			showroom.turn(Vector2(-stick.x, stick.y) * dt * 110.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_drag = event.pressed
	elif event is InputEventMouseMotion and _drag and showroom != null:
		showroom.turn(Vector2(-event.relative.x, event.relative.y) * 0.3)


func _draw_facts() -> void:
	var w := _facts.size.x
	var mph: bool = Settings.base("drive/units") == "mph"
	UiKit.write(_facts, "bold", Vector2(0, 0), String(_card["make"]).to_upper(), UiKit.fs(16), UiKit.ACCENT_HI)
	var big := UiKit.fs(46)
	var model := String(_card["model"]).to_upper()
	while big > 20 and UiKit.text_width("wide", model, big) > w * 1.25:
		big -= 2
	UiKit.write(_facts, "wide", Vector2(-3, UiKit.px(20.0)), model, big, UiKit.TEXT)
	var y := UiKit.px(20.0) + UiKit.fs(46) * 1.22
	var bw := UiKit.draw_badge(_facts, Vector2(0, y), _card["class"], int(_card["rating"]), 26.0)
	UiKit.write_mid(_facts, "bold", bw + 14.0, y + 13.0, String(_card["kind"]).to_upper(), UiKit.fs(14), UiKit.DIM)
	if customising:
		return
	y += 26.0 + 16.0
	var f := UiKit.font("body")
	var fs := UiKit.fs(16)
	_facts.draw_multiline_string(f, Vector2(0, y + f.get_ascent(fs)), _card["blurb"], HORIZONTAL_ALIGNMENT_LEFT, w, fs, 3, Color(UiKit.TEXT, 0.86))
	y += f.get_multiline_string_size(_card["blurb"], HORIZONTAL_ALIGNMENT_LEFT, w, fs, 3).y + 18.0
	var values := {
		"speed": "%d %s" % ([int(float(_card["top_kmh"]) * 0.621371), "mph"] if mph else [int(_card["top_kmh"]), "km/h"]),
		"accel": "%.1f s" % float(_card["t100"]),
		"braking": "%d %s" % ([int(float(_card["brake_m"]) * 3.2808), "ft"] if mph else [int(round(float(_card["brake_m"]))), "m"]),
		"handling": "%.2f g" % float(_card["lat_g"]),
		"offroad": "",
	}
	var step := UiKit.px(39.0)
	for b: Array in BARS:
		UiKit.write_mid(_facts, "bold", 0.0, y + 8.0, b[1], UiKit.fs(13), UiKit.DIM)
		if values[b[0]] != "":
			UiKit.write_units(_facts, w - UiKit.write_units(_facts, 0.0, 0.0, values[b[0]], UiKit.fs(17), UiKit.TEXT, true), y + 7.0, values[b[0]], UiKit.fs(17), UiKit.TEXT)
		var bar := Rect2(0, y + UiKit.px(20.0), w, 5.0)
		_facts.draw_rect(bar, Color(1, 1, 1, 0.14))
		var part := clampf(float(_shown[b[0]]), 0.0, 1.0)
		_facts.draw_rect(Rect2(bar.position, Vector2(w * part, 5.0)), UiKit.TEXT)
		_facts.draw_rect(Rect2(bar.position + Vector2(w * part - 5.0, -3.0), Vector2(5.0, 11.0)), UiKit.ACCENT)
		y += step
	y += 8.0
	var power := "%d hp" % int(_card["hp"]) if mph else "%d kW" % int(_card["kw"])
	var weight := "%d lb" % int(float(_card["kg"]) * 2.2046) if mph else "%d kg" % int(_card["kg"])
	var cells := [[power, "Power"], ["%d Nm" % int(_card["nm"]), "Torque"], [weight, "Weight"]]
	for i in cells.size():
		var x := i * w / 3.0
		if i > 0:
			_facts.draw_rect(Rect2(x - 14.0, y + 2.0, 1.0, UiKit.px(40.0)), Color(1, 1, 1, 0.2))
		UiKit.write_units(_facts, x, y + UiKit.px(12.0), cells[i][0], UiKit.fs(22), UiKit.TEXT)
		UiKit.write_mid(_facts, "body", x, y + UiKit.px(34.0), cells[i][1], UiKit.fs(13), UiKit.DIM)
	y += UiKit.px(60.0)
	UiKit.write_mid(_facts, "strong", 0.0, y, "%s, %s" % [DRIVES.get(String(_card["drive"]), String(_card["drive"])), "electric" if _card["electric"] else "%d gears" % int(_card["gears"])], UiKit.fs(15), Color(UiKit.TEXT, 0.86))
