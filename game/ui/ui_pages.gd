class_name UiPages
extends UiScreen
## A screen of pages: names along the top with the sun under the open one, a list of lines that scrolls,
## and beside it a panel that explains the chosen line. Settings and Career are made of this.
##
## To make one: extend it, set pages and icons in _init(), and fill the open page in _page(name) with
## _heading() and _add(UiRow...). _note is said under the panel, _said is the answer to an action.
## _refresh() builds the page again and keeps the chosen line.

var heading := "PAGES"
var pages: Array = []
var icons: Array = [] # one for each page, names from UiIcons
var hint_items: Array = [["sides", "CHANGE"], ["back", "BACK"]]
var page := 0
var _tabs := UiTabs.new()
var _scroll := ScrollContainer.new()
var _list: VBoxContainer
var _side := Control.new()
var _title: Label
var _row: UiRow # the line the panel is describing
var _note := "" # words for the page as a whole
var _said := "" # an answer from an action, such as where a file was saved


func _backdrop() -> void:
	add_child(UiKit.frost(0.78, 3.4))


func _build() -> void:
	_title = UiKit.title(heading, 40)
	content.add_child(_title)
	_tabs.names = pages
	_tabs.picked.connect(show_page)
	content.add_child(_tabs)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	content.add_child(_scroll)
	_list = UiKit.vbox(3)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side.draw.connect(_draw_side)
	content.add_child(_side)
	hints.show_items(hint_items)
	show_page(page)


## For screens to fill in: the lines of a page.
func _page(_name: String) -> void:
	pass


## What the extra button (F, or Y on a gamepad) does.
func _page_button() -> void:
	pass


func _place() -> void:
	if _list == null:
		return
	var w := content.size.x
	var top := UiKit.px(62.0)
	_title.position = Vector2(-2, -4)
	_tabs.position = Vector2(0, top)
	_tabs.size = Vector2(w, UiKit.px(58.0))
	var y := top + UiKit.px(58.0) + 14.0
	var list_w := clampf(w * 0.62, 760.0, 1060.0)
	_scroll.position = Vector2(0, y)
	_scroll.size = Vector2(list_w, content.size.y - y - 10.0)
	_side.position = Vector2(list_w + 44.0, y)
	_side.size = Vector2(w - list_w - 44.0, content.size.y - y - 10.0)


func _button(event: InputEvent) -> bool:
	if _row != null and _row.editing:
		return false
	if event.is_action_pressed("menu_page_left"):
		_tabs.pick(page - 1)
	elif event.is_action_pressed("menu_page_right"):
		_tabs.pick(page + 1)
	elif event.is_action_pressed("menu_y"):
		_page_button()
	else:
		return false
	return true


func show_page(i: int) -> void:
	page = i
	_said = ""
	_note = ""
	_tabs.current = i
	_tabs.pick(i, true)
	_fill()
	_scroll.scroll_vertical = 0
	_choose_first.call_deferred()


func _fill() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_row = null
	_page(String(pages[page]))


func _choose_first() -> void:
	for c in _list.get_children():
		if c is UiRow:
			(c as UiRow).grab_focus()
			_scroll.scroll_vertical = 0
			return


## Rebuilds the page and goes back to the line that was chosen.
func _refresh() -> void:
	var at := _row.get_index() if _row != null and is_instance_valid(_row) else 0
	var scroll := _scroll.scroll_vertical
	_fill()
	var again := func() -> void:
		_scroll.scroll_vertical = scroll
		if at < _list.get_child_count() and _list.get_child(at) is UiRow:
			(_list.get_child(at) as UiRow).grab_focus()
		else:
			_choose_first()
	again.call_deferred()


func _add(r: UiRow) -> UiRow:
	r.focused.connect(func(row: UiRow) -> void:
		_row = row
		_side.queue_redraw())
	r.changed.connect(_side.queue_redraw)
	_list.add_child(r)
	return r


func _heading(text: String) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = UiKit.px(46.0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func() -> void: UiKit.write_mid(c, "bold", 2.0, c.size.y * 0.62, text, UiKit.fs(14), UiKit.ACCENT_HI))
	_list.add_child(c)


## The panel on the right: what the chosen line does.
func _draw_side() -> void:
	var w := _side.size.x
	UiIcons.draw(_side, String(icons[page]) if page < icons.size() else "settings", Vector2(23, 26), 46.0, UiKit.ACCENT)
	var y := 66.0
	if _row != null and is_instance_valid(_row):
		var f := UiKit.font("wide")
		var fsize := UiKit.fs(21)
		_side.draw_multiline_string(f, Vector2(0, y + f.get_ascent(fsize)), _row.title, HORIZONTAL_ALIGNMENT_LEFT, w, fsize, -1, UiKit.TEXT)
		y += f.get_multiline_string_size(_row.title, HORIZONTAL_ALIGNMENT_LEFT, w, fsize).y + 12.0
		var about := _row.about
		if about != "":
			y = _paragraph(about, y, UiKit.fs(16), UiKit.TEXT, w)
	if _said != "":
		_side.draw_rect(Rect2(0, y + 6.0, 3.0, UiKit.px(24.0)), UiKit.ACCENT)
		y = _paragraph(_said, y + 4.0, UiKit.fs(15), UiKit.ACCENT_HI, w, 14.0)
	if _note != "":
		_side.draw_line(Vector2(0, y + 14.0), Vector2(w, y + 14.0), Color(1, 1, 1, 0.16), 1.0)
		_paragraph(_note, y + 28.0, UiKit.fs(14), UiKit.DIM, w)


func _paragraph(text: String, y: float, fsize: int, colour: Color, w: float, x: float = 0.0) -> float:
	var f := UiKit.font("body")
	_side.draw_multiline_string(f, Vector2(x, y + f.get_ascent(fsize)), text, HORIZONTAL_ALIGNMENT_LEFT, w - x, fsize, -1, colour)
	return y + f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w - x, fsize).y + 10.0
