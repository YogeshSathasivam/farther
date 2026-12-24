class_name ActivitiesMenu
extends Control
## Things to do: routes, deliveries, time trials, photo mode and the trip record.

signal closed
signal open_map
signal open_photo

var nav: Navigator
var acts: Activities
var _places_box: VBoxContainer
var _places: Array = []
var _first: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.025, 0.03, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var cols := UiKit.hbox(18)
	centre.add_child(cols)

	var left := UiKit.vbox(8)
	cols.add_child(UiKit.panel(left, Vector2(430, 0)))
	left.add_child(UiKit.title("Things to do", 28))
	if acts.current == "delivery":
		_first = UiKit.button("Call off the delivery", func() -> void:
			acts.cancel()
			close())
		left.add_child(_first)
	elif acts.current == "trial":
		_first = UiKit.button("Stop the time trial", func() -> void:
			acts.cancel()
			close())
		left.add_child(_first)
	else:
		_first = UiKit.button("Take a delivery", func() -> void:
			if _places.is_empty():
				return
			acts.start_delivery(_places)
			close())
		left.add_child(_first)
		left.add_child(UiKit.label("Carry something to a village, town or city some way off.", true, 14))
		left.add_child(UiKit.button("Time this road", func() -> void:
			close()
			acts.start_trial()))
		left.add_child(UiKit.label("From a standing start at the beginning of this road to the next junction. Your best time for each road and vehicle is kept.", true, 14))
	left.add_child(UiKit.button("Open the map", func() -> void:
		open_map.emit()
		close()))
	left.add_child(UiKit.button("Photo mode", func() -> void:
		open_photo.emit()
		close()))
	if nav.has_route:
		left.add_child(UiKit.button("Clear the route", func() -> void:
			nav.clear_route()
			close()))
	left.add_child(UiKit.label("Sliding through bends scores by itself, and purple stretches on the small map are drift zones. Gravel roads driven from end to end count as trails. Places are discovered by driving into them.", true, 14))
	left.add_child(UiKit.button("Back to the drive", close))

	var mid := UiKit.vbox(8)
	cols.add_child(UiKit.panel(mid, Vector2(400, 0)))
	mid.add_child(UiKit.title("Go to", 28))
	_places_box = UiKit.vbox(6)
	mid.add_child(_places_box)
	_places_box.add_child(UiKit.label("Looking for places nearby…", true, 15))

	var right := UiKit.vbox(6)
	cols.add_child(UiKit.panel(right, Vector2(470, 0)))
	right.add_child(UiKit.title("Trip record", 28))
	for line in acts.trip_lines():
		right.add_child(UiKit.label(line, false, 16))

	nav.places_found.connect(_on_places)
	nav.find_places(7)
	_first.grab_focus.call_deferred()


func _on_places(list: Array) -> void:
	_places = list
	for c in _places_box.get_children():
		_places_box.remove_child(c)
		c.queue_free()
	if list.is_empty():
		_places_box.add_child(UiKit.label("No villages or towns within reach. Try the map.", true, 15))
		return
	# The nearest of each kind first, then whatever else is close.
	var shown: Array = []
	for type: int in [1, 2, 3]:
		for p: Dictionary in list:
			if int(p["type"]) == type:
				shown.append(p)
				break
	for p: Dictionary in list:
		if shown.size() >= 8:
			break
		if not shown.has(p):
			shown.append(p)
	shown.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	for p: Dictionary in shown:
		var known := acts.discovered(p["cell"])
		var text := "%s, %s, %s%s" % [p["name"], PlaceNames.KINDS[int(p["type"])], Activities.distance_text(float(p["dist"])), "" if known else "  (new)"]
		_places_box.add_child(UiKit.button(text, func() -> void:
			nav.go_to(p["cell"], p["name"], int(p["type"]))
			close()))


func close() -> void:
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event.is_action("ui_cancel") or event.is_action("activities")):
		get_viewport().set_input_as_handled()
		close()
