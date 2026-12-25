extends Node
## Two fingers on a trackpad over every list in the menus: the list goes as far as they do in every picture, each
## movement counts once although Godot hands it on twice, and a mouse wheel does what it always did.

var failures := 0
var main: Node
var _came := 0 # gestures as Godot hands them on


func check(ok: bool, what: String) -> void:
	print("  ok    " if ok else "  WRONG ", what)
	if not ok:
		failures += 1


func _input(event: InputEvent) -> void: # before the autoload
	_came += int(event is InputEventPanGesture)


func wait(frames: int = 30) -> void:
	for i in frames:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_window().size = Vector2i(1920, 1080) # a point of the interface is not a pixel
	get_window().notification(NOTIFICATION_VP_MOUSE_ENTER) # there is no real mouse to come in
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await wait()
	UiNav.press("ui_accept")
	await wait(90)
	_pan(Vector2(3.0, 3.0), Vector2(0.0, 1.0))
	_pan(Vector2(3.0, 3.0), Vector2(0.0, 1.0))
	await wait(2)
	check(_came == 4, "Godot hands every gesture on twice (%d of 2); should it ever stop, take the echo out of Fingers" % _came)

	main.menu._tiles[0].grab_focus()
	var seen := 0
	var settings := SettingsMenu.new()
	seen += await _pages(settings, "settings")
	var career := CareerMenu.new()
	seen += await _pages(career, "career")
	check(seen > 0, "some of these pages are longer than the screen (%d)" % seen)

	var g := Garage.new()
	g.customising = true
	main.ui.add_child(g)
	await wait()
	g._scroll.size.y = 120.0 # its lists are short
	await wait(6)
	await _list(g._scroll, "garage")
	g.queue_free()

	# The way a list of tiles stands in the album.
	var tiles := ScrollContainer.new()
	tiles.follow_focus = true
	tiles.position = Vector2(100.0, 100.0)
	tiles.size = Vector2(500.0, 400.0)
	main.ui.add_child(tiles)
	var grid := Control.new()
	grid.custom_minimum_size = Vector2(480.0, 3000.0)
	tiles.add_child(grid)
	for i in 15:
		var t := UiTile.new()
		t.position = Vector2(0.0, i * 200.0)
		t.size = Vector2(480.0, 190.0)
		grid.add_child(t)
	await wait()
	await _list(tiles, "tiles")
	tiles.queue_free()
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(0 if failures == 0 else 1)


## Every page of a screen that is longer than the screen. How many there were.
func _pages(screen: UiPages, name: String) -> int:
	main.ui.add_child(screen)
	await wait()
	var seen := 0
	for i in screen.pages.size():
		screen.show_page(i)
		await wait(10)
		var long := screen._list.size.y
		if long < 120.0:
			print("        %s, %s: hardly anything in it yet" % [name, screen.pages[i]])
			continue
		if screen._list.get_combined_minimum_size().y > screen._scroll.size.y + 1.0:
			seen += 1
		else:
			screen._scroll.size.y = screen._list.get_combined_minimum_size().y * 0.5 # the same list in a lower window
			await wait(6)
		await _list(screen._scroll, "%s, %s" % [name, String(screen.pages[i]).to_lower()])
		screen._place()
	screen.queue_free()
	await wait(4)
	return seen


func _pan(at: Vector2, points: Vector2) -> void:
	var pan := InputEventPanGesture.new()
	pan.position = get_viewport().get_final_transform() * at
	pan.delta = points / _fingers().point()
	Input.parse_input_event(pan)


func _fingers() -> Node:
	return get_node("/root/Fingers")


func _point(at: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = get_viewport().get_final_transform() * at
	move.global_position = move.position
	move.relative = Vector2(20.0, 0.0)
	move.screen_relative = move.relative
	Input.parse_input_event(move)


func _list(s: ScrollContainer, name: String) -> void:
	var bar := s.get_v_scroll_bar()
	var end := (s.get_child(0) as Control).get_combined_minimum_size().y - s.size.y # the bar may still know the page before
	if end < 20.0:
		check(false, "%s: there is something to scroll" % name)
		return
	s.scroll_vertical = 0
	# Near the edge, where a line under the pointer is mostly cut.
	var at := s.get_global_rect().position + Vector2(90.0, 9.0)
	_point(at - Vector2(30.0, 0.0))
	await wait(2)
	_point(at)
	await wait(3)
	var over := get_viewport().gui_get_hovered_control()
	check(over != null and s.is_ancestor_of(over), "%s: the pointer is over it" % name)
	var due := bar.value
	var held := true
	var off := 0.0
	var most := 0.0
	for down: float in [1.0, -1.0]:
		for i in 24:
			for k in 1 + i % 3: # one, two or three between two pictures
				var by := down * minf(end * 0.02, 14.0) * (1.0 if i < 14 else (24.0 - i) / 10.0)
				_pan(at, Vector2(2.0, by))
				due = clampf(due + by, 0.0, end)
				most = maxf(most, due)
			await get_tree().process_frame
			await get_tree().process_frame
			off = maxf(off, absf(bar.value - due))
			held = held and not s.follow_focus
	await wait(3)
	check(off < 0.6 and most > 20.0 and absf(bar.value - due) < 0.6, "%s: goes with the fingers in every picture (%.2f points off, %.0f points down and back)" % [name, off, most])
	await wait(20)
	check(held, "%s: a line under the pointer does not pull at it meanwhile" % name)
	check(s.follow_focus, "%s: and shows the chosen line again once they rest" % name)
	s.scroll_vertical = 0
	await wait(2)
	var from := bar.value
	for pressed: bool in [true, false]:
		var turn := InputEventMouseButton.new()
		turn.button_index = MOUSE_BUTTON_WHEEL_DOWN
		turn.pressed = pressed
		turn.factor = 1.0
		turn.position = get_viewport().get_final_transform() * (s.get_global_rect().get_center() * Vector2(0.0, 1.0) + Vector2(at.x, 0.0))
		turn.global_position = turn.position
		Input.parse_input_event(turn)
	await get_tree().process_frame
	check(absf(bar.value - from - minf(bar.page / 8.0, end)) < 1.1, "%s: a wheel moves it an eighth of what is seen, as ever (%.0f points)" % [name, bar.value - from])
