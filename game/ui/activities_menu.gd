class_name ActivitiesMenu
extends UiScreen
## Things to do: deliveries, time trials, the map, photo mode, places to go and the record.

signal open_map
signal open_photo
signal open_album

var _site_rows: Array = []
var nav: Navigator
var acts: Activities
var _tiles: Array[UiTile] = []
var _places_box: GridContainer
var _places: Array = []
var _heads := Control.new()
var _record := Control.new()
var _state := "Looking for places nearby"


func _backdrop() -> void:
	add_child(UiKit.frost(0.7, 3.2))


func _build() -> void:
	var t := UiKit.title("THINGS TO DO", 40)
	t.position = Vector2(-2, -4)
	content.add_child(t)
	if acts.current == "delivery":
		_tile("CALL OFF", "The delivery to %s" % String(acts.delivery.get("name", "")), "box", _stop)
	elif acts.current == "trial":
		_tile("STOP", "The time trial", "stopwatch", _stop)
	else:
		_tile("DELIVERY", "Carry something to a place some way off", "box", func() -> void:
			if _places.is_empty():
				_state = "No village or town within reach to deliver to"
				_heads.queue_redraw()
				return
			acts.start_delivery(_places)
			close())
		_tile("TIME TRIAL", "This road, from a standing start", "stopwatch", func() -> void:
			close()
			acts.start_trial())
	_tile("MAP", "Look around and choose a place", "map", func() -> void:
		open_map.emit()
		close())
	_tile("PHOTO MODE", "Stop time and take a picture", "camera", func() -> void:
		open_photo.emit()
		close())
	_tile("ALBUM", "The places you have found", "pin", func() -> void:
		open_album.emit()
		close())
	if nav.has_route:
		_tile("CLEAR ROUTE", "Stop guiding to %s" % nav.dest_name, "route", func() -> void:
			nav.clear_route()
			close())
	_heads.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heads.draw.connect(_draw_heads)
	content.add_child(_heads)
	_places_box = GridContainer.new()
	_places_box.columns = 2
	_places_box.add_theme_constant_override("h_separation", 8)
	_places_box.add_theme_constant_override("v_separation", 4)
	content.add_child(_places_box)
	_record.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_record.draw.connect(_draw_record)
	content.add_child(_record)
	hints.show_items([["accept", "SELECT"], ["back", "DRIVE ON"]])
	nav.places_found.connect(_on_places)
	nav.find_places(7)
	nav.landmarks_found.connect(_on_landmarks)
	nav.find_landmarks(5)
	_tiles[0].grab_focus.call_deferred()


func _stop() -> void:
	acts.cancel()
	close()


func _tile(name: String, line: String, icon: String, on_press: Callable) -> void:
	var t := UiTile.new()
	t.title = name
	t.line = line
	t.icon = icon
	t.pressed.connect(func() -> void:
		if not leaving:
			UiKit.sound("select")
			on_press.call())
	content.add_child(t)
	_tiles.append(t)


func _place() -> void:
	if _places_box == null:
		return
	var w := content.size.x
	var gap := 12.0
	var tw := (w - gap * (_tiles.size() - 1)) / _tiles.size()
	var y := UiKit.px(78.0)
	var th := UiKit.px(210.0)
	for i in _tiles.size():
		_tiles[i].position = Vector2(i * (tw + gap), y)
		_tiles[i].size = Vector2(tw, th)
	_heads.position = Vector2(0, y + th + 26.0)
	_heads.size = Vector2(w, 30.0)
	var top := _heads.position.y + UiKit.px(34.0)
	_places_box.position = Vector2(0, top)
	_places_box.size = Vector2(w * 0.56, 100.0)
	_record.position = Vector2(w * 0.6, top)
	_record.size = Vector2(w * 0.4, content.size.y - top)


func _draw_heads() -> void:
	UiKit.write(_heads, "bold", Vector2.ZERO, "GO TO", UiKit.fs(15), UiKit.ACCENT_HI)
	if _places.is_empty():
		UiKit.write(_heads, "body", Vector2(0, UiKit.px(34.0)), _state, UiKit.fs(16), UiKit.DIM)
	UiKit.write(_heads, "bold", Vector2(content.size.x * 0.6, 0), "RECORD", UiKit.fs(15), UiKit.ACCENT_HI)


func _on_places(list: Array) -> void:
	if leaving:
		return
	_places = list
	for c in _places_box.get_children():
		if _site_rows.has(c):
			continue
		_places_box.remove_child(c)
		c.queue_free()
	if list.is_empty():
		_state = "No villages or towns within reach. Try the map."
	_heads.queue_redraw()
	# The nearest of each kind first, then whatever else is close.
	var shown: Array = []
	for type: int in [1, 2, 3]:
		for p: Dictionary in list:
			if int(p["type"]) == type:
				shown.append(p)
				break
	for p: Dictionary in list:
		if shown.size() >= 7:
			break
		if not shown.has(p):
			shown.append(p)
	shown.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	for p: Dictionary in shown:
		var known := acts.discovered(p["cell"])
		var r := UiRow.action(String(p["name"]), "", "%s  %s" % [String(PlaceNames.KINDS[int(p["type"])]).capitalize(), Activities.distance_text(float(p["dist"]))], func() -> void:
			nav.go_to(p["cell"], p["name"], int(p["type"]))
			close())
		r.value_from = 0.42
		r.plain = true
		if not known:
			r.title += "  *"
		_places_box.add_child(r)
	for r: Control in _site_rows:
		_places_box.move_child(r, -1)


## The nearest airfield, quarry and circuit go below the villages and towns.
func _on_landmarks(list: Array) -> void:
	if leaving:
		return
	for r: Control in _site_rows:
		r.queue_free()
	_site_rows = []
	var kinds := {}
	for s: Dictionary in list:
		if kinds.has(s["kind"]):
			continue
		kinds[s["kind"]] = true
		var r := UiRow.action(String(s["name"]), "", Activities.distance_text(float(s["dist"])), func() -> void:
			nav.go_to_landmark(s)
			close())
		r.value_from = 0.42
		r.plain = true
		if not acts.discovered_site(s["key"]):
			r.title += "  *"
		_site_rows.append(r)
		_places_box.add_child(r)


func _draw_record() -> void:
	var w := _record.size.x
	var y := 0.0
	for line in acts.trip_lines():
		# "Name: value" lines are set out in two columns; the rest as they are.
		for part: String in line.split("   ", false):
			var cut := part.find(": ")
			if cut > 0:
				UiKit.write_mid(_record, "body", 0.0, y + 14.0, part.left(cut), UiKit.fs(15), UiKit.DIM)
				UiKit.write_mid(_record, "strong", 0.0, y + 14.0, part.substr(cut + 2), UiKit.fs(15), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, w)
			else:
				UiKit.write_mid(_record, "body", 0.0, y + 14.0, part, UiKit.fs(15), UiKit.TEXT)
			_record.draw_rect(Rect2(0, y + UiKit.px(29.0), w, 1.0), Color(1, 1, 1, 0.1))
			y += UiKit.px(31.0)
	if not _places.is_empty():
		_record.draw_multiline_string(UiKit.font("body"), Vector2(0, y + 26.0), "* Not visited yet. Slides score by themselves; purple on the sat-nav is a drift zone. A gravel road driven from end to end counts as a trail.", HORIZONTAL_ALIGNMENT_LEFT, w, UiKit.fs(13), 3, UiKit.DIM)


func _button(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and event.is_action("activities"):
		back()
		return true
	return false
