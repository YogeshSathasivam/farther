class_name AlbumScreen
extends UiScreen
## The album: a page for every place found, and one of them large when it is chosen.

const COLUMNS := 4

var album: Album
var _pages: Array = []
var _tiles: Array[UiTile] = []
var _scroll := ScrollContainer.new()
var _grid := Control.new()
var _large := Control.new()
var _open := -1


func _backdrop() -> void:
	add_child(UiKit.frost(0.8, 3.4))


func _build() -> void:
	var t := UiKit.title("ALBUM", 40)
	t.position = Vector2(-2, -4)
	content.add_child(t)
	_pages = album.pages()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	content.add_child(_scroll)
	_scroll.add_child(_grid)
	for i in _pages.size():
		var page: Dictionary = _pages[i]
		var tile := UiTile.new()
		tile.title = String(page["name"])
		tile.line = "%s, %s" % [Album.kind_name(int(page["kind"])), _day(page)]
		tile.picture = album.picture(page)
		tile.icon = "camera"
		tile.pressed.connect(_show.bind(i))
		_grid.add_child(tile)
		_tiles.append(tile)
	_large.mouse_filter = Control.MOUSE_FILTER_STOP
	_large.visible = false
	_large.draw.connect(_draw_large)
	_large.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			back())
	content.add_child(_large)
	if _pages.is_empty():
		var none := UiKit.label("Nothing here yet. Lighthouses, castles, views and other places beside the road get a page when you stop by. A picture you take there in photo mode goes on it.", true, 19)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.position = Vector2(0, UiKit.px(78.0))
		none.size = Vector2(UiKit.px(760.0), 90.0)
		content.add_child(none)
	else:
		_tiles[0].grab_focus.call_deferred()
	_hint()


static func _day(page: Dictionary) -> String:
	var months := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
	var d := String(page.get("day", "")).split("-")
	return "%d %s %s" % [int(d[2]), months[clampi(int(d[1]) - 1, 0, 11)], d[0]] if d.size() == 3 else ""


func _hint() -> void:
	if _open >= 0:
		hints.show_items([["sides", "NEXT"], ["back", "ALL PAGES"]])
	elif _pages.is_empty():
		hints.show_items([["back", "BACK"]])
	else:
		hints.show_items([["accept", "OPEN"], ["back", "BACK"]])


func _place() -> void:
	var top := UiKit.px(74.0)
	_scroll.position = Vector2(0, top)
	_scroll.size = content.size - Vector2(0, top)
	_large.position = Vector2.ZERO
	_large.size = content.size
	var gap := 16.0
	var w := (content.size.x - gap * COLUMNS) / COLUMNS
	var h := w * 0.5625 + UiKit.px(64.0)
	for i in _tiles.size():
		_tiles[i].position = Vector2((i % COLUMNS) * (w + gap) + 6.0, 16.0 + (i / COLUMNS) * (h + gap + 4.0))
		_tiles[i].size = Vector2(w - 6.0, h)
	_grid.custom_minimum_size = Vector2(0, 24.0 + ceilf(float(_tiles.size()) / COLUMNS) * (h + gap + 4.0))


func _show(i: int) -> void:
	if leaving:
		return
	UiKit.sound("select")
	_open = i
	_large.visible = true
	_scroll.visible = false
	_large.queue_redraw()
	_hint()


func back() -> void:
	if _open >= 0:
		UiKit.sound("back")
		var was := _open
		_open = -1
		_large.visible = false
		_scroll.visible = true
		_tiles[was].grab_focus()
		_hint()
	else:
		super()


func _button(event: InputEvent) -> bool:
	if _open < 0:
		return false
	var way := int(event.is_action_pressed("ui_right")) - int(event.is_action_pressed("ui_left"))
	if way != 0:
		_open = posmod(_open + way, _pages.size())
		UiKit.sound("move")
		_large.queue_redraw()
	return way != 0


func _draw_large() -> void:
	if _open < 0:
		return
	var page: Dictionary = _pages[_open]
	var foot := UiKit.px(86.0)
	var h := _large.size.y - foot - 16.0
	var w := minf(h * 16.0 / 9.0, _large.size.x - 16.0)
	h = w * 9.0 / 16.0
	var at := Vector2((_large.size.x - w) * 0.5, 8.0)
	_large.draw_rect(Rect2(at - Vector2(8, 8), Vector2(w + 16.0, h + foot + 16.0)), UiKit.PLATE)
	var pic := album.picture(page)
	if pic != null:
		UiPictures.cover(_large, pic, Rect2(at, Vector2(w, h)), Color.WHITE, 1.0)
	else:
		_large.draw_rect(Rect2(at, Vector2(w, h)), Color(UiKit.INK, 0.85))
	UiKit.write_mid(_large, "wide", at.x + 8.0, at.y + h + foot * 0.36, String(page["name"]), UiKit.fs(30), UiKit.INK)
	UiKit.write_mid(_large, "strong", at.x + 8.0, at.y + h + foot * 0.76, "%s, found on %s" % [Album.kind_name(int(page["kind"])), _day(page)], UiKit.fs(16), Color(UiKit.INK, 0.75))
	UiKit.write_mid(_large, "strong", at.x + 8.0, at.y + h + foot * 0.76, "Your own picture" if bool(page.get("own", false)) else "Take a picture here in photo mode and it goes on this page", UiKit.fs(14), Color(UiKit.INK, 0.6), HORIZONTAL_ALIGNMENT_RIGHT, w - 16.0)
