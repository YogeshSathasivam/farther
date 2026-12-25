class_name UpdateWindow
extends UiScreen
## A new version of the game: what it brings, and whether to install it now, when the game closes, or not at all.
## Then how far the download is, and, if something went wrong, what. Which of these it shows follows from Updater.
## It draws again only when something on it changes.

signal quit

const WIDE := 820.0
const DEAF := 450 # ms at the start in which a button meant for the title does nothing here

var updater: Updater
var showing := ""
var _panel: PanelContainer
var _box: VBoxContainer
var _buttons: Array[UiButton] = []
var _bar: Control
var _count: Label
var _opened := 0


func _backdrop() -> void:
	add_child(UiKit.frost(0.66))


func _build() -> void:
	_opened = Time.get_ticks_msec()
	var centre := CenterContainer.new()
	UiKit.fill(centre)
	content.add_child(centre)
	_box = UiKit.vbox(0)
	_panel = UiKit.panel(_box, Vector2(WIDE, 0))
	var look := StyleBoxFlat.new()
	look.bg_color = Color(UiKit.INK, 0.9)
	look.border_color = UiKit.ACCENT
	look.border_width_top = 4
	look.content_margin_left = 44
	look.content_margin_right = 44
	look.content_margin_top = 34
	look.content_margin_bottom = 40
	_panel.add_theme_stylebox_override("panel", look)
	centre.add_child(_panel)
	updater.changed.connect(_follow)
	_follow()


func _page() -> String:
	if updater.state in [Updater.Is.PREPARING, Updater.Is.READY]:
		return "installing"
	if updater.problem != "":
		return "problem"
	if updater._now and updater.state == Updater.Is.FETCHING:
		return "fetching"
	if updater._now and updater.state == Updater.Is.FETCHED:
		return "hand"
	return "offer"


func _follow() -> void:
	if leaving:
		return
	var now := _page()
	if now != showing:
		showing = now
		_fill()
	if _bar != null:
		_bar.queue_redraw()
		_count.text = _progress_words()


func _fill() -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_buttons.clear()
	_bar = null
	var r := updater.release
	match showing:
		"offer":
			_head("A NEW VERSION IS OUT", "FARTHER %s" % r["version"], "%s   ·   you have %s" % [UpdateRules.size_text(r["size"]), updater.version])
			var news: PackedStringArray = r["news"]
			if not news.is_empty():
				_box.add_child(UiKit.caps("WHAT IS NEW", 14, UiKit.ACCENT_HI))
				_box.add_child(UiKit.gap(10))
				for line in news:
					_box.add_child(_point(line))
					_box.add_child(UiKit.gap(5))
				_box.add_child(UiKit.gap(14))
			if updater.place["how"] == UpdateRules.HAND:
				_say(UpdateRules.hand_words(String(updater.place["why"])))
			else:
				_say("On quit: it downloads while you play and goes in when you close the game.")
			_row([["Install now", updater.install_now], ["Install on quit", func() -> void:
				updater.install_at_quit()
				close()], ["Skip", func() -> void:
				updater.skip()
				close()]])
			hints.show_items([["sides", "CHOOSE"], ["accept", "SELECT"], ["back", "ASK ME NEXT TIME"]])
		"fetching":
			_head("DOWNLOADING", "FARTHER %s" % r["version"], "")
			_bar = Control.new()
			_bar.custom_minimum_size.y = 10.0
			_bar.draw.connect(func() -> void:
				_bar.draw_rect(Rect2(Vector2.ZERO, _bar.size), Color(1, 1, 1, 0.16))
				_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(_bar.size.x * updater.share(), _bar.size.y)), UiKit.ACCENT))
			_box.add_child(_bar)
			_box.add_child(UiKit.gap(12))
			_count = UiKit.label(_progress_words(), true, 16)
			_box.add_child(_count)
			_box.add_child(UiKit.gap(14))
			_say("The game then closes, and the new version starts." if updater.place["how"] != UpdateRules.HAND else "")
			_row([["Cancel", updater.forget]])
			hints.show_items([["back", "CANCEL"]])
		"hand":
			_head("DOWNLOADED", "FARTHER %s" % r["version"], "")
			_say("The game closes. " + UpdateRules.hand_words(String(updater.place["why"])))
			_row([["Open it and close the game", func() -> void:
				updater.open_by_hand()
				quit.emit()], ["Not now", back]])
			hints.show_items([["accept", "SELECT"], ["back", "NOT NOW"]])
		"installing":
			_head("ONE MOMENT", "FARTHER %s" % r["version"], "")
			_say("The new version is being put in place. This takes a few seconds. " + ("The game closes by itself." if updater.at_quit else "The game then starts again by itself."), 0.0)
			hints.show_items([])
		"problem":
			_head("NOT INSTALLED", "FARTHER %s" % (r["version"] if not r.is_empty() else updater.version), "")
			_say(updater.problem)
			var list: Array = [["Get it from the web page", func() -> void:
				OS.shell_open(UpdateRules.PAGE)
				back()], ["Close", back]]
			if updater.can_install():
				list.push_front(["Try again", updater.install_now])
			_row(list)
			hints.show_items([["accept", "SELECT"], ["back", "CLOSE"]])


func _head(over: String, name: String, under: String) -> void:
	_box.add_child(UiKit.caps(over, 15, UiKit.ACCENT_HI))
	_box.add_child(UiKit.gap(4))
	_box.add_child(UiKit.title(name, 40))
	if under != "":
		_box.add_child(UiKit.gap(4))
		_box.add_child(UiKit.label(under, true, 16))
	_box.add_child(UiKit.gap(24))


func _say(text: String, under: float = 26.0) -> void:
	if text != "":
		_box.add_child(UiKit.label(text, false, 17))
	_box.add_child(UiKit.gap(under))


## One line of news, with a small mark before it. A plain label: nothing in it can be a link or markup.
func _point(text: String) -> Control:
	var h := UiKit.hbox(14)
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(8, UiKit.px(24.0))
	mark.draw.connect(func() -> void: mark.draw_rect(Rect2(0, UiKit.px(12.0) - 1.0, 8, 3), UiKit.ACCENT))
	h.add_child(mark)
	var l := UiKit.label(text, false, 17)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	return h


func _row(list: Array) -> void:
	var h := UiKit.hbox(12)
	for it: Array in list:
		var b := UiKit.button(it[0], func() -> void:
			if Time.get_ticks_msec() - _opened > DEAF and not leaving:
				(it[1] as Callable).call())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", UiKit.fs(19))
		h.add_child(b)
		_buttons.append(b)
	_box.add_child(h)
	# Round and round, and never out to the menu underneath.
	for i in _buttons.size():
		var b := _buttons[i]
		var left := b.get_path_to(_buttons[posmod(i - 1, _buttons.size())])
		var right := b.get_path_to(_buttons[(i + 1) % _buttons.size()])
		b.focus_neighbor_left = left
		b.focus_neighbor_right = right
		b.focus_previous = left
		b.focus_next = right
		b.focus_neighbor_top = b.get_path_to(b)
		b.focus_neighbor_bottom = b.get_path_to(b)
	_focus.call_deferred()


## A moment later, when the page may already be another one.
func _focus() -> void:
	if not _buttons.is_empty() and _buttons[0].is_inside_tree():
		_buttons[0].grab_focus()


func _progress_words() -> String:
	var whole: int = updater.release["size"]
	return "%d of %s" % [roundi(updater.share() * whole / 1000000.0), UpdateRules.size_text(whole)]


## Back never decides anything for good: it stops a download, or closes the window until the next start.
func back() -> void:
	if showing == "installing" or Time.get_ticks_msec() - _opened <= DEAF:
		return
	UiKit.sound("back")
	if showing == "fetching":
		updater.forget()
		return
	updater.problem = ""
	updater._now = false
	close()
