class_name MapScreen
extends UiScreen
## The map over the whole screen: the country as far as one cares to look, places to find in a list, and
## the way to wherever one picks. Move it with two fingers on a trackpad, drag it, turn the mouse wheel over it, or
## use keys, a stick or a steering wheel's buttons; what is under the cross in the middle can then be chosen.
## How it moves is worked out by MapMotion.

var world: World
var nav: Navigator
var acts: Activities
var vehicle: Vehicle

var painter := MapPainter.new()
var names := MapLabels.new()
var panel := MapPanel.new()
var motion := MapMotion.new()
var centre: Vector2: # world x, z in the middle of the screen
	get:
		return motion.centre
var mpp: float: # metres in a point
	get:
		return motion.mpp
var selected: Dictionary = {} # what has been picked: see _item
var route: NavRoute
var _pic := TextureRect.new()
var _over := Control.new()
var _fingers := "" # what two fingers move until they rest: map, list or card
var _rested := 1.0 # seconds since they last did
var _moved := 0.0
var _pointer := Vector2.INF # where the mouse is, or INF when it is not in use
var _hover: Dictionary = {}
var _aiming := false
var _task := -1
var _made: NavRoute
var _making: Array = [] # the navigator's legs that are being made into a line
var _stale := true
var _fit := false # show the whole way once it is known
var _whole := false
var _places: Array = []
var _all_places := false # nothing more is being looked for
var _sites: Array = []
var _found: Array = [] # facilities from further off
var _found_task := -1
var _found_out: Array = []
var _key := false # the key to the colours is open
var _hot: Array = [] # [Rect2, Callable]: what can be clicked on the cards
var _steps_from := 0.0 # turns of the way that are scrolled past, and where that is going
var _steps_to := 0.0
var _kept := [90, 70, 2]
var _was_3d := false


func _backdrop() -> void:
	_slide = Vector2.ZERO
	add_child(painter)
	painter.setup(MapStore.of(world), Vector2i(64, 64), false)
	_pic.texture = painter.view.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	names.painter = painter
	names.store = painter.store
	names.share_out = true # choosing them all in one picture would be felt while the map moves
	names.at_once = 1200
	names.text_size = float(Settings.v("ui/text_scale"))
	names.visited = func(label: Dictionary) -> bool: return acts == null or acts.discovered(label.get("cell", Vector2i.ZERO))
	for c: Control in [_pic, names, _over]:
		add_child(UiKit.fill(c))
	_over.draw.connect(_draw_over)


func _build() -> void:
	content.visible = false
	var store := painter.store
	_kept = [store.most_land, store.most_pieces, store.at_once]
	store.most_land = 420
	store.most_pieces = 260
	store.at_once = 6
	# Nothing of the drive can be seen behind the map, so it need not be drawn.
	_was_3d = get_viewport().disable_3d
	if DisplayServer.get_name() != "headless":
		get_viewport().disable_3d = true
	add_child(panel)
	move_child(hints, -1)
	panel.picked.connect(_from_list)
	panel.kind_changed.connect(_fill)
	panel.typed.connect(_fill)
	panel.pushed.connect(_two_fingers.bind("list"))
	_put(_me())
	for found: Signal in [nav.places_so_far, nav.places_found]:
		found.connect(func(list: Array) -> void:
			_places = list
			_all_places = found == nav.places_found
			_news = true)
	nav.landmarks_found.connect(func(list: Array) -> void:
		_sites = list
		_news = true)
	nav.find_places(9)
	nav.find_landmarks(6)
	nav.route_changed.connect(func() -> void:
		_stale = true
		if not nav.has_route and not nav.planning:
			route = null
			painter.set_route(PackedFloat64Array()))
	painter.store.cell_ready.connect(func(_c: Vector2i) -> void: _news = true)
	focus_mode = Control.FOCUS_ALL
	grab_focus.call_deferred()
	_find_facilities()
	_fill()
	_say_hints()


var _news := false # there is more to put in the list
var _pace := Vector2.ZERO # metres a second the map moves
var _still := 0.0 # seconds since the map last moved or the list was filled


func _exit_tree() -> void:
	for t: int in [_task, _found_task]:
		if t >= 0:
			WorkerThreadPool.wait_for_task_completion(t)
	var store := painter.store
	if store != null and is_instance_valid(store):
		store.most_land = _kept[0]
		store.most_pieces = _kept[1]
		store.at_once = _kept[2]


func vanish() -> void:
	get_viewport().disable_3d = _was_3d
	super.vanish()


func _place() -> void:
	if painter.store == null or size.x < 8.0:
		return
	var sharp := get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 1.0
	painter.resize(Vector2i((size * sharp).max(Vector2(16, 16)).min(Vector2(3840, 2400))), minf(sharp, minf(3840.0 / size.x, 2400.0 / size.y)))
	var side := maxf(24.0, (size.x - 2300.0) * 0.5)
	panel.position = Vector2(side, 24.0)
	panel.size = Vector2(minf(UiKit.px(380.0), size.x * 0.34), size.y - 24.0 - 74.0)
	names.bounds = Rect2(Vector2.ZERO, size)
	names.again()
	motion.size = size
	motion.cross = _cross()
	_over.queue_redraw()


func _say_hints() -> void:
	if panel.active:
		hints.show_items([["accept", "SHOW"], ["arrows", "CHOOSE"], ["page_left page_right", "KIND"], ["back", "BACK TO THE MAP"]])
	else:
		var what := "PICK"
		if not selected.is_empty():
			what = "CLEAR ROUTE" if _is_goal(selected) else "SET ROUTE"
		hints.show_items([["accept", what], ["arrows", "MOVE"], ["page_left page_right", "ZOOM"], ["x", "LIST"], ["y", "WHERE I AM" if not nav.has_route or _whole else "WHOLE ROUTE"], ["back", "CLEAR" if not selected.is_empty() else "DRIVE ON"]])


# --- Looking about ---

func _me() -> Vector2:
	return Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)


## The part of the screen with nothing over it, and the cross in the middle of it.
func _open() -> Rect2:
	var left := panel.position.x + panel.size.x
	return Rect2(left, 0.0, size.x - left, size.y - 62.0)


func _cross() -> Vector2:
	return _open().get_center()


func _put(place: Vector2) -> void:
	motion.put(place)


func _go(place: Vector2, at_mpp: float) -> void:
	motion.go(place, at_mpp)


func to_screen(place: Vector2) -> Vector2:
	return motion.to_screen(place)


func to_world(at: Vector2) -> Vector2:
	return motion.to_world(at)


func _process(dt: float) -> void:
	if painter.store == null:
		return
	dt = minf(dt, 0.05)
	_poll()
	if not leaving:
		_steer(dt)
	_rested += dt
	var was := centre
	motion.step(dt)
	# What it is moving towards is made in time, but no further ahead than half a screen.
	_pace = _pace.lerp((centre - was) / maxf(dt, 0.001), 1.0 - exp(-dt * 10.0)) if motion.moving else Vector2.ZERO
	painter.ahead = (_pace * 0.3).limit_length(size.y * 0.5 * mpp)
	if absf(_steps_to - _steps_from) > 0.002:
		_steps_from = lerpf(_steps_from, _steps_to, 1.0 - exp(-dt * 16.0))
	if motion.moving and _pointer != Vector2.INF and not motion.held():
		_hover = _under(_pointer, 22.0) # the map moved away below it
	painter.look(centre.x, centre.y, mpp)
	painter.set_night(NavFace.night_of(world))
	painter.step(dt)
	# Nothing is written under the list, the cards or the player.
	var at := to_screen(_me())
	names.kept_clear = [Rect2(panel.position, panel.size).grow(4.0), Rect2(0, size.y - 62.0, size.x, 62.0), Rect2(at - Vector2(19, 19), Vector2(38, 38)), _corner_box]
	if _card_box.size.x > 0.0:
		names.kept_clear.append(_card_box.grow(4.0))
	for spot: Vector2 in _pins:
		names.kept_clear.append(Rect2(to_screen(spot) - Vector2(17, 43), Vector2(34, 48)))
	names.step(dt)
	# The list is not sorted anew while the map moves: that would be felt.
	_still = 0.0 if motion.moving else _still + dt
	if _news and _still > 0.25:
		_news = false
		_still = 0.0
		_fill(true)
	_over.queue_redraw()


## Held keys, a stick, and the triggers.
func _steer(dt: float) -> void:
	if panel.active or panel.typing():
		motion.hold(Vector2.ZERO, 0.0)
		return
	var pan := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	var pad := Controls.gamepad
	var close := Input.get_axis("menu_page_left", "menu_page_right")
	if pad >= 0:
		var look := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if absf(look.y) > 0.2:
			close -= look.y
		close += Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
	pan = pan if pan.length() > 0.12 else Vector2.ZERO
	close = close if absf(close) > 0.12 else 0.0
	motion.hold(pan, close)
	if pan != Vector2.ZERO or close != 0.0:
		_take_aim()
	if _aiming:
		_hover = _under(_cross(), 34.0)


func _take_aim() -> void:
	_aiming = true
	_pointer = Vector2.INF


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var at: Vector2 = event.position
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				var clicks := MapMotion.clicks_of(event) * (1.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.0)
				if _on_card(at):
					_steps_to += clicks * 2.0
				else:
					motion.turn_wheel(clicks, at)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			panel.field.release_focus()
			_leave_list()
			if event.pressed:
				_moved = 0.0
				if event.double_click and not selected.is_empty() and not _on_card(at):
					_accept()
					_moved = INF # letting go must not pick the spot again
					return
				if not _on_card(at):
					motion.grab(at)
			else:
				var clicked := _moved < 6.0
				motion.let_go()
				if clicked and not _click(at):
					_select(_at_pointer(at))
	elif event is InputEventMouseMotion:
		_aiming = false
		_pointer = event.position
		if motion.held():
			_moved += event.relative.length()
			motion.drag(event.position)
		_hover = _under(event.position, 22.0)
	elif event is InputEventGesture and MapMotion.is_echo(event):
		return
	elif event is InputEventMagnifyGesture:
		if not _on_card(event.position):
			motion.pinch(event.factor, event.position)
	elif event is InputEventPanGesture:
		_two_fingers(MapMotion.points_of(event, get_viewport().get_final_transform().get_scale().x), "card" if _on_card(event.position) else "map")


## Two fingers moved over the map, the list or the card. What they began on goes on moving until they rest, also
## while it glides, wherever the pointer is by then.
func _two_fingers(points: Vector2, over: String) -> void:
	if _rested > 0.15 or _fingers == "":
		_fingers = over
	_rested = 0.0
	match _fingers:
		"map":
			motion.pan(points)
		"list":
			panel.push(points.y)
		"card":
			_steps_to += points.y / UiKit.px(48.0)
			_steps_from = _steps_to


func _button(event: InputEvent) -> bool:
	if panel.typing():
		if event is InputEventKey and event.pressed:
			if event.keycode == KEY_ESCAPE:
				panel.field.release_focus()
				_leave_list()
				return true
			if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_DOWN]:
				panel.field.release_focus()
				_enter_list()
				return true
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.is_action("map"):
			back()
			return true
		if event.keycode == KEY_DELETE:
			nav.clear_route()
			return true
		if event.keycode == KEY_SLASH:
			panel.field.grab_focus.call_deferred()
			return true
		if event.keycode == KEY_K:
			_key = not _key
			return true
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_RIGHT_STICK:
		_key = not _key
		return true
	if UiNav.hit(event, "menu_x"):
		if panel.active:
			_leave_list()
		else:
			_enter_list()
		return true
	if panel.active:
		return _list_button(event)
	if event.is_action_pressed("ui_accept"):
		if selected.is_empty():
			_select(_at_pointer(_cross() if _pointer == Vector2.INF else _pointer))
		else:
			_accept()
		return true
	if event.is_action_pressed("ui_cancel") and not selected.is_empty():
		_select({})
		UiKit.sound("back")
		return true
	if UiNav.hit(event, "menu_y"):
		_whole = nav.has_route and not _whole
		if _whole:
			_show_route()
		else:
			_go(_me(), minf(mpp, 3.0))
		_say_hints()
		return true
	# A wheel's direction pad sends single presses, so each moves the map a step.
	if event is InputEventAction and event.is_pressed():
		for pair: Array in [["ui_left", Vector2.LEFT], ["ui_right", Vector2.RIGHT], ["ui_up", Vector2.UP], ["ui_down", Vector2.DOWN]]:
			if event.is_action(pair[0]):
				if UiNav.device != "pad":
					motion.nudge((pair[1] as Vector2) * 110.0)
					_take_aim()
				return true
		for pair: Array in [["menu_page_left", 1.45], ["menu_page_right", 1.0 / 1.45]]:
			if event.is_action(pair[0]):
				motion.zoom_step(float(pair[1]))
				return true
	for way: String in ["ui_left", "ui_right", "ui_up", "ui_down", "ui_focus_next", "ui_focus_prev"]:
		if event.is_action(way):
			return true # the map moves by itself while these are held
	return false


func _list_button(event: InputEvent) -> bool:
	if UiNav.hit(event, "ui_up"):
		panel.move(-1)
	elif UiNav.hit(event, "ui_down"):
		panel.move(1)
	elif UiNav.hit(event, "ui_left") or UiNav.hit(event, "menu_page_left"):
		panel.choose_kind(panel.kind - 1)
	elif UiNav.hit(event, "ui_right") or UiNav.hit(event, "menu_page_right"):
		panel.choose_kind(panel.kind + 1)
	elif event.is_action_pressed("ui_accept"):
		panel.pick()
	elif event.is_action_pressed("ui_cancel"):
		UiKit.sound("back")
		_leave_list()
	else:
		return event is InputEventAction
	return true


func _enter_list() -> void:
	panel.active = true
	_say_hints()


func _leave_list() -> void:
	if panel.active:
		panel.active = false
		_say_hints()
	grab_focus()


# --- What there is to pick ---

## One thing that can be picked: {what, name, line, icon, colour, x, z, dist, data}.
func _item(what: String, title: String, line: String, icon: String, colour: Color, x: float, z: float, data: Dictionary) -> Dictionary:
	return {"what": what, "name": title, "line": line, "icon": icon, "colour": colour, "x": x, "z": z, "dist": _me().distance_to(Vector2(x, z)), "data": data}


func _place_item(type: int, title: String, x: float, z: float, data: Dictionary) -> Dictionary:
	var line := String(PlaceNames.KINDS[clampi(type, 0, 4)]).capitalize()
	if acts != null and Navigator.is_place(type) and int(data.get("slot", 0)) == 0 and not acts.discovered(data["cell"]):
		line += ", not visited yet"
	return _item("place", title, line, "pin", Color("c8641c"), x, z, data)


func _sign_item(what: String, kind: String, title: String, x: float, z: float, data: Dictionary) -> Dictionary:
	var sign: Array = MapLabels.SIGNS.get(kind, MapLabels.SIGNS["landmark"])
	var line: String = {"fuel": "Fuel and charging", "services": "Services", "station": "Station", "hospital": "Hospital", "depot": "Depot", "parking": "Parking", "bus_depot": "Bus depot", "cafe": "Cafe", "taxi_rank": "Taxi rank", "bus_stop": "Bus stop", "airfield": "Airfield", "quarry": "Quarry", "circuit": "Race circuit"}.get(kind, String(data.get("line", "Landmark")))
	if what == "site" and acts != null and data.has("key") and not acts.discovered_site(data["key"]):
		line += ", not visited yet"
	return _item(what, title if title != "" else line, line, sign[0], Color(String(sign[1])), x, z, data)


func _from_label(l: Dictionary) -> Dictionary:
	match String(l.get("what", "")):
		"place":
			return _place_item(int(l["type"]), l["text"], float(l["x"]), float(l["z"]), {"cell": l["cell"], "type": l["type"], "name": l["text"], "slot": l.get("slot", 0)})
		"facility":
			return _sign_item("facility", l["kind"], l["text"], float(l["x"]), float(l["z"]), l["data"])
		"site":
			return _sign_item("site", MapLabels.SITE_KINDS.get(int(l["kind"]), "landmark"), l["text"], float(l["x"]), float(l["z"]), l["data"])
		"landmark":
			return _sign_item("landmark", "landmark", l["text"], float(l["x"]), float(l["z"]), l.get("data", {}))
	return {}


func _under(at: Vector2, reach: float) -> Dictionary:
	if panel.get_rect().has_point(at) or _on_card(at):
		return {}
	return names.under(at, reach)


## What a click there means: the sign or place there, or else simply that spot.
func _at_pointer(at: Vector2) -> Dictionary:
	var l := _under(at, 30.0)
	if not l.is_empty() and not l.get("what", "") in ["peak", "crossing"]:
		return _from_label(l)
	var w := to_world(at)
	var title := "This spot"
	var place := nav.nearest_node(w.x, w.y)
	if not nav.has_method("go_to_point"):
		if place.is_empty():
			return {}
		return _place_item(int(place["type"]), place["name"] if Navigator.is_place(int(place["type"])) else "Junction", float(place["x"]), float(place["z"]), place)
	var near := world.gen.nearest_road(w.x, w.y, maxf(40.0, 30.0 * mpp))
	if near.get("found", false):
		var key: Vector3i = near["key"]
		var road := String(world.gen.get_road(key.x, key.y, key.z).get("name", ""))
		if road != "":
			title = road
	var line := "Near %s" % place["name"] if not place.is_empty() and Navigator.is_place(int(place["type"])) else "On the map"
	return _item("spot", title, line, "target", Color("4a5460"), w.x, w.y, {})


func _select(item: Dictionary) -> void:
	selected = item
	if not item.is_empty():
		UiKit.sound("move")
	_say_hints()


func _from_list(item: Dictionary) -> void:
	_select(item)
	_leave_list()
	if item.get("kind_of", "") == "street":
		_go(Vector2(item["x"], item["z"]), 0.8)
	else:
		_go(Vector2(item["x"], item["z"]), clampf(mpp, 1.6, 5.0))


func _is_goal(item: Dictionary) -> bool:
	return nav.has_route and Vector2(nav.dest_x - float(item["x"]), nav.dest_z - float(item["z"])).length() < 60.0


## Starts guiding to what is picked, or stops when that is where it is guiding to.
func _accept() -> void:
	var it := selected
	if it.is_empty():
		return
	UiKit.sound("select")
	_select({})
	if _is_goal(it):
		nav.clear_route()
		return
	var data: Dictionary = it["data"]
	if it["what"] == "job" and _duty() != null:
		_take_job(data)
		return
	_fit = true
	match String(it["what"]):
		"place":
			if int(data.get("slot", 0)) == 0:
				nav.go_to(data["cell"], it["name"], int(data.get("type", 0)))
			else:
				_go_near(it, {}) # a further village in the same cell
		"site":
			var gate := data
			if not data.has("along"):
				gate = Navigator._gate(world.gen, data["key"], data)
			gate["name"] = it["name"]
			nav.go_to_landmark(gate)
		_:
			_go_near(it, data)


## Whoever gives out work, when this drive has any.
func _duty() -> Object:
	var d: Variant = acts.get("duty") if acts != null else null
	return d if d is Object and is_instance_valid(d) and (d as Object).has_method("start") and (d as Object).has_method("cannot") else null


## Why this work cannot be taken now, or "".
func _hindrance(item: Dictionary) -> String:
	var d := _duty()
	return String(d.call("cannot", item["data"])) if d != null and item["what"] == "job" else ""


## Closes the map and starts on the work once the drive goes on: it may put people and goods in the world.
func _take_job(offer: Dictionary) -> void:
	var duty := _duty()
	if _hindrance({"what": "job", "data": offer}) != "":
		return
	_start_later(get_tree(), duty, offer)
	close()


## Not a matter of the map's own, which is gone by then.
static func _start_later(tree: SceneTree, duty: Object, offer: Dictionary) -> void:
	await tree.process_frame
	while tree.paused:
		await tree.process_frame
	if is_instance_valid(duty):
		duty.call("start", offer)


## Guides to a spot that is no junction, or to the junction nearest to it.
func _go_near(it: Dictionary, data: Dictionary) -> void:
	if nav.has_method("go_to_point"):
		# In a sentence: "Arrive at the spot you picked".
		var to := {"x": it["x"], "z": it["z"], "name": it["name"] if it["name"] != "This spot" else "the spot you picked", "kind": data.get("kind", it["what"])}
		for part: String in ["road", "along", "side"]:
			if data.has(part):
				to[part] = data[part]
		nav.call("go_to_point", to)
		return
	var n := nav.nearest_node(float(it["x"]), float(it["z"]))
	if not n.is_empty():
		nav.go_to(n["cell"], it["name"], int(n["type"]))


# --- The list ---

func _find_facilities() -> void:
	var places: Object = world.get("places")
	if places == null or not places.has_method("facilities_near") or _found_task >= 0:
		return
	var me := _me()
	_found_task = WorkerThreadPool.add_task(func() -> void: _found_out = places.call("facilities_near", me.x, me.y, 9000.0, []))


## Fills the list again. With keep, the choice in it stays where it was.
func _fill(keep: bool = false) -> void:
	var kind := String(MapPanel.KINDS[panel.kind][0])
	var words := panel.field.text.strip_edges().to_lower()
	var out: Array[Dictionary] = []
	names.only = {"depot": "depot", "fuel": "fuel", "parking": "parking", "station": "station", "landmark": "landmark"}.get(kind, "") if words == "" else ""
	names.again()
	if words != "":
		out = _search(words)
		panel.note = "Nothing of that name is near here."
	elif kind == "places" or kind == "find":
		var there := {}
		for p: Dictionary in _places:
			there[p["cell"]] = true
			if kind == "places" or not acts.discovered(p["cell"]):
				out.append(_place_item(int(p["type"]), p["name"], float(p["x"]), float(p["z"]), p))
		if not _all_places:
			# Until the search is through, what the map has written on it already.
			for it in _labelled(["place"]):
				var data: Dictionary = it["data"]
				if int(data["slot"]) == 0 and Navigator.is_place(int(data["type"])) and not there.has(data["cell"]) and (kind == "places" or not acts.discovered(data["cell"])):
					out.append(it)
		if kind == "find":
			for s: Dictionary in _sites:
				if not acts.discovered_site(s["key"]):
					out.append(_sign_item("site", MapLabels.SITE_KINDS.get(int(s["kind"]), "landmark"), s["name"], float(s["x"]), float(s["z"]), s))
		panel.note = "Looking for places." if not _all_places else "You have been everywhere near here."
	elif kind == "jobs":
		if acts != null and acts.has_method("job_offers"):
			for j: Dictionary in acts.call("job_offers"):
				var start: Dictionary = j if j.has("x") and j.has("z") else j.get("from", {})
				if start.has("x") and start.has("z"):
					out.append(_item("job", String(j.get("title", "Work")), String(j.get("line", "")), String(j.get("icon", "box")), Color("c8641c"), float(start["x"]), float(start["z"]), j))
		panel.note = "There is no work waiting near here."
	elif kind == "landmark":
		for s: Dictionary in _sites:
			out.append(_sign_item("site", MapLabels.SITE_KINDS.get(int(s["kind"]), "landmark"), s["name"], float(s["x"]), float(s["z"]), s))
		out.append_array(_labelled(["landmark"]))
		panel.note = "None near here. Look further off on the map."
	else:
		var want: Array = {"fuel": ["fuel", "services"], "parking": ["parking", "services"], "depot": ["depot"], "station": ["station", "bus_depot", "bus_stop", "taxi_rank"]}[kind]
		out = _facilities(want)
		panel.note = "None near here. Look further off on the map."
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	panel.show_items(out.slice(0, 60), keep)


func _facilities(kinds: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for f: Dictionary in _found:
		if String(f.get("kind", "")) in kinds:
			seen["%.0f:%.0f" % [f["x"], f["z"]]] = true
			out.append(_sign_item("facility", f["kind"], String(f.get("name", "")), float(f["x"]), float(f["z"]), f))
	for cell: Vector2i in painter.store.labels:
		for l: Dictionary in painter.store.labels[cell]:
			if l["what"] == "facility" and String(l["kind"]) in kinds and not seen.has("%.0f:%.0f" % [l["x"], l["z"]]):
				out.append(_from_label(l))
	return out


func _labelled(whats: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cell: Vector2i in painter.store.labels:
		for l: Dictionary in painter.store.labels[cell]:
			if String(l["what"]) in whats:
				out.append(_from_label(l))
	return out


## Places, signs and streets whose name has the words in it; those that start with them come first.
func _search(words: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var streets := {}
	for p: Dictionary in _places:
		if String(p["name"]).to_lower().contains(words):
			out.append(_place_item(int(p["type"]), p["name"], float(p["x"]), float(p["z"]), p))
	for s: Dictionary in _sites:
		if String(s["name"]).to_lower().contains(words):
			out.append(_sign_item("site", MapLabels.SITE_KINDS.get(int(s["kind"]), "landmark"), s["name"], float(s["x"]), float(s["z"]), s))
	for f in _facilities(MapLabels.FACILITIES.keys()):
		if String(f["name"]).to_lower().contains(words) or String(f["line"]).to_lower().contains(words):
			out.append(f)
	for cell: Vector2i in painter.store.labels:
		for l: Dictionary in painter.store.labels[cell]:
			if l["what"] == "road" and String(l["text"]).to_lower().contains(words):
				var at := MapLabels._point(l, float(l["length"]) * 0.5)
				var town := String(nav.nearest_node(at.x, at.y).get("name", ""))
				var it := _item("spot", l["text"], "Street in %s" % town if town != "" else "Road", "route", Color("5b6673"), at.x, at.y, {})
				it["kind_of"] = "street"
				var id := "%s:%s" % [l["text"], town]
				if not streets.has(id) or float(it["dist"]) < float((streets[id] as Dictionary)["dist"]):
					streets[id] = it
	out.append_array(streets.values())
	for it in out:
		if not String(it["name"]).to_lower().begins_with(words):
			it["dist"] = float(it["dist"]) + 0.001
	return out


# --- The way ---

func _poll() -> void:
	if _found_task >= 0 and WorkerThreadPool.is_task_completed(_found_task):
		WorkerThreadPool.wait_for_task_completion(_found_task)
		_found_task = -1
		_found = _found_out
		_news = true
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_take_route(_made if nav.has_route and _made != null and _made.line.size() >= 4 else null)
		if route != null and is_same(_making, nav.route):
			NavRoute.share(_making, route)
		_making = []
	if _stale and _task < 0:
		_stale = false
		var ready: NavRoute = NavRoute.ready_for(nav.route) if nav.has_route else null
		if ready != null:
			_take_route(ready)
		elif nav.has_route and not nav.route.is_empty():
			_making = nav.route
			_task = WorkerThreadPool.add_task(NavFace.build_route(nav, func(r: NavRoute) -> void: _made = r))
		_say_hints()


func _take_route(r: NavRoute) -> void:
	route = r
	if r != null:
		painter.set_route(r.line, r.arrays)
	else:
		painter.set_route(PackedFloat64Array())
	_steps_from = 0.0
	_steps_to = 0.0
	if _fit and route != null:
		_fit = false
		_whole = true
		_show_route()
	_say_hints()


## Moves and zooms so that the whole way can be seen.
func _show_route() -> void:
	if route == null:
		return
	var open := _open()
	var box := route.box
	_go(box.get_center(), maxf(maxf(box.size.x / (open.size.x - 380.0), box.size.y / (open.size.y - 160.0)), 1.0))


# --- Cards and marks over the map ---

func _card_rect() -> Rect2:
	var w := minf(UiKit.px(350.0), size.x * 0.3)
	return Rect2(size.x - maxf(24.0, (size.x - 2300.0) * 0.5) - w, 24.0, w, 0.0)


func _on_card(at: Vector2) -> bool:
	return _card_box.has_point(at)


var _card_box := Rect2()
var _corner_box := Rect2()
var _pins: Array[Vector2] = [] # where pins stand; no name is written under them


func _click(at: Vector2) -> bool:
	for h: Array in _hot:
		if (h[0] as Rect2).has_point(at):
			(h[1] as Callable).call()
			return true
	return _on_card(at) or panel.get_rect().has_point(at)


func _draw_over() -> void:
	_hot.clear()
	_card_box = Rect2()
	_pins.clear()
	if nav.has_route:
		_pins.append(Vector2(nav.dest_x, nav.dest_z))
		if route != null:
			# The way ends on the road; what is left to a place beside it is dotted.
			var last := to_screen(route.at(route.length))
			var rest := to_screen(_pins[-1]) - last
			if rest.length() > 26.0:
				for k in range(1, int(rest.length() / 9.0)):
					_over.draw_circle(last + rest.normalized() * k * 9.0, 2.4, UiKit.ACCENT, true, -1.0, true)
		_pin(to_screen(_pins[-1]), UiKit.ACCENT)
	if not selected.is_empty() and not _is_goal(selected):
		_pins.append(Vector2(selected["x"], selected["z"]))
		_pin(to_screen(_pins[-1]), Color("2b333c") if painter.night < 0.5 else UiKit.PLATE)
	var card := NavFace.job_card(acts)
	var target: Variant = card.get("target")
	if target is Dictionary and (target as Dictionary).has("x"):
		_pins.append(Vector2(target["x"], target["z"]))
		_pin(to_screen(_pins[-1]), Color("8a4fb0"))
	if not _hover.is_empty() and _hover.has("x"):
		_over.draw_arc(to_screen(Vector2(_hover["x"], _hover["z"])), 17.0, 0.0, TAU, 40, UiKit.ACCENT, 2.5, true)
	_draw_me()
	if _aiming and not panel.active:
		_draw_cross(_cross())
	# A dark foot for the hints and the scale to stand on.
	_over.draw_rect(Rect2(0, size.y - 62.0, size.x, 62.0), Color(UiKit.INK, 0.9))
	_draw_scale(Vector2(panel.position.x, size.y - 30.0))
	if not selected.is_empty():
		_draw_card()
	elif nav.has_route or nav.planning or nav.failed != "":
		_draw_route_card()
	_draw_corner()
	if painter.store.pieces.is_empty():
		UiKit.write_mid(_over, "bold", _open().position.x, size.y * 0.5, "DRAWING THE MAP", UiKit.fs(16), Color("55606c"), HORIZONTAL_ALIGNMENT_CENTER, _open().size.x)


func _pin(at: Vector2, colour: Color) -> void:
	var r := 13.0
	var c := at + Vector2(0, -r * 1.9)
	_over.draw_circle(at, 4.0, Color(0, 0, 0, 0.3), true, -1.0, true)
	for pass_ in 2:
		var g := r + (2.5 if pass_ == 0 else 0.0)
		var col := Color.WHITE if pass_ == 0 else colour
		_over.draw_circle(c, g, col, true, -1.0, true)
		_over.draw_colored_polygon(PackedVector2Array([c + Vector2(-g * 0.86, g * 0.52), c + Vector2(g * 0.86, g * 0.52), at + Vector2(0, 2.0 if pass_ == 0 else -1.0)]), col)
	_over.draw_circle(c, r * 0.4, Color.WHITE, true, -1.0, true)


## The player's arrow, or at the edge of the map a small one pointing to where the player is.
func _draw_me() -> void:
	var at := to_screen(_me())
	var open := _open().grow(-30.0)
	var fwd := -vehicle.global_transform.basis.z
	if open.has_point(at):
		_over.draw_set_transform(at, atan2(fwd.x, -fwd.z), Vector2.ONE)
		NavFace.draw_arrow(_over, 15.0)
		_over.draw_set_transform(Vector2.ZERO)
		return
	var from := open.get_center()
	var way := at - from
	var t := minf(open.size.x * 0.5 / maxf(absf(way.x), 0.001), open.size.y * 0.5 / maxf(absf(way.y), 0.001))
	var edge_at := from + way * t
	_over.draw_circle(edge_at, 17.0, Color.WHITE, true, -1.0, true)
	_over.draw_circle(edge_at, 15.0, NavFace.BLUE, true, -1.0, true)
	var d := way.normalized()
	var n := d.orthogonal()
	_over.draw_colored_polygon(PackedVector2Array([edge_at + d * 9.0, edge_at - d * 5.0 + n * 7.0, edge_at - d * 5.0 - n * 7.0]), Color.WHITE)
	_hot.append([Rect2(edge_at - Vector2(18, 18), Vector2(36, 36)), func() -> void: _go(_me(), minf(mpp, 6.0))])


func _draw_cross(c: Vector2) -> void:
	for pass_ in 2:
		var col := Color(1, 1, 1, 0.9) if pass_ == 0 else UiKit.INK
		var w := 5.0 if pass_ == 0 else 2.2
		for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			_over.draw_line(c + d * 8.0, c + d * 22.0, col, w, true)


func _draw_scale(at: Vector2) -> void:
	var mph: bool = Settings.v("drive/units") == "mph"
	var metres := 20.0
	var text := ""
	for step: Array in ([[30.48, "100 ft"], [91.44, "100 yd"], [182.88, "200 yd"], [402.336, "¼ mi"], [804.67, "½ mi"], [1609.34, "1 mi"], [3218.7, "2 mi"], [8046.7, "5 mi"], [16093.4, "10 mi"]] if mph else [[20.0, "20 m"], [50.0, "50 m"], [100.0, "100 m"], [200.0, "200 m"], [500.0, "500 m"], [1000.0, "1 km"], [2000.0, "2 km"], [5000.0, "5 km"], [10000.0, "10 km"]]):
		metres = step[0]
		text = step[1]
		if metres / mpp > 72.0:
			break
	var w := metres / mpp
	_over.draw_polyline(PackedVector2Array([at + Vector2(0, -7), at, at + Vector2(w, 0), at + Vector2(w, -7)]), UiKit.TEXT, 2.5, true)
	UiKit.write_mid(_over, "strong", at.x + w + 10.0, at.y - 3.0, text, UiKit.fs(14), UiKit.TEXT)


func _box(r: Rect2) -> void:
	_card_box = r if _card_box.size == Vector2.ZERO else _card_box.merge(r)
	_over.draw_style_box(NavFace.plate(Color(UiKit.INK, 0.9), 12.0), r)


## A plate that does something when it is clicked, with the button for it on it.
func _press(r: Rect2, text: String, glyph: String, strong: bool, run: Callable) -> void:
	_over.draw_style_box(NavFace.plate(UiKit.ACCENT if strong else Color(1, 1, 1, 0.14), 8.0), r)
	var ink := UiKit.INK if strong else UiKit.TEXT
	var g := r.size.y * 0.5
	var w := UiKit.text_width("bold", text, UiKit.fs(15)) + (UiNav.glyph_width(glyph, g) + 10.0 if glyph != "" else 0.0)
	var x := r.get_center().x - w * 0.5
	if glyph != "":
		x += UiNav.draw_glyph(_over, x, r.get_center().y, glyph, g, UiKit.PLATE) + 10.0
	UiKit.write_mid(_over, "bold", x, r.get_center().y, text, UiKit.fs(15), ink)
	_hot.append([r, run])


func _draw_card() -> void:
	var it := selected
	var r := _card_rect()
	var pad := 18.0
	r.size.y = UiKit.px(176.0)
	_box(r)
	var mid := r.position.y + UiKit.px(38.0)
	MapLabels.draw_sign(_over, Vector2(r.position.x + pad + 16.0, mid), 18.0, it["icon"], it["colour"])
	var x := r.position.x + pad + 46.0
	var room := r.end.x - x - pad
	var px := UiKit.fs(20)
	while px > 13 and UiKit.text_width("strong", it["name"], px) > room:
		px -= 1
	UiKit.write_mid(_over, "strong", x, mid - UiKit.px(9.0), it["name"], px, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, room)
	var line := String(it["line"])
	if it["what"] == "job" and _duty() != null and _duty().get("career") != null and (it["data"] as Dictionary).has("pay"):
		line = "%s, %s" % [Economy.money(float(it["data"]["pay"])), line]
	UiKit.write_mid(_over, "body", x, mid + UiKit.px(14.0), line, UiKit.fs(14), UiKit.DIM, HORIZONTAL_ALIGNMENT_LEFT, room)
	var y := r.position.y + UiKit.px(92.0)
	var goal := _is_goal(it)
	var far := nav.remaining if goal else float(it["dist"])
	var secs := far / 16.0 if goal else far * 1.35 / 16.0
	UiKit.write_mid(_over, "strong", r.position.x + pad, y, "%s %s" % [Activities.distance_text(far), "to go" if goal else "away"], UiKit.fs(15), UiKit.TEXT)
	UiKit.write_mid(_over, "body", r.position.x + pad, y, "about %s" % NavFace.time_text(secs), UiKit.fs(15), UiKit.DIM, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - pad * 2.0)
	var b := Rect2(r.position.x + pad, r.end.y - UiKit.px(60.0), r.size.x - pad * 2.0, UiKit.px(44.0))
	var why := _hindrance(it)
	if why != "":
		UiKit.write_mid(_over, "body", b.position.x, b.get_center().y, why, UiKit.fs(15), UiKit.DIM, HORIZONTAL_ALIGNMENT_LEFT, b.size.x)
	elif it["what"] == "job" and _duty() != null:
		_press(b, "TAKE THE JOB", "accept", true, _accept)
	else:
		_press(b, "CLEAR ROUTE" if goal else "SET ROUTE", "accept", not goal, _accept)


func _draw_route_card() -> void:
	var r := _card_rect()
	var pad := 18.0
	if not nav.has_route:
		r.size.y = UiKit.px(56.0)
		_box(r)
		UiKit.write_mid(_over, "strong", r.position.x + pad, r.get_center().y, "Working out the way" if nav.planning else nav.failed, UiKit.fs(16), UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - pad * 2.0)
		return
	var step := UiKit.px(48.0)
	var turns: Array[Dictionary] = []
	var done := 0.0
	var secs := nav.remaining / 16.0
	if route != null:
		var me := _me()
		done = route.progress(me.x, me.y)
		secs = route.seconds * (1.0 - done / maxf(route.length, 1.0))
		for t in route.turns:
			if float(t["at"]) >= done:
				turns.append(t)
	var eta: Variant = nav.get("eta")
	if eta != null and float(eta) > 0.0:
		secs = float(eta)
	var head := UiKit.px(110.0)
	var foot := UiKit.px(64.0)
	var most := maxi(int((size.y - 62.0 - 24.0 - 120.0 - head - foot) / step), 1)
	var shown := mini(turns.size(), most)
	_steps_to = clampf(_steps_to, 0.0, float(turns.size() - shown))
	_steps_from = clampf(_steps_from, 0.0, float(turns.size() - shown))
	r.size.y = head + shown * step + foot
	_box(r)
	var x := r.position.x + pad
	var w := r.size.x - pad * 2.0
	UiKit.write_mid(_over, "bold", x, r.position.y + UiKit.px(24.0), "ON THE WAY TO", UiKit.fs(13), UiKit.ACCENT_HI)
	UiKit.write_mid(_over, "strong", x, r.position.y + UiKit.px(48.0), nav.dest_name.left(1).to_upper() + nav.dest_name.substr(1), UiKit.fs(20), UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, w)
	var line := r.position.y + UiKit.px(80.0)
	var clock := NavFace.arrival_text(world, secs)
	UiKit.write_units(_over, x, line, Activities.distance_text(nav.remaining), UiKit.fs(22), UiKit.TEXT)
	UiKit.write_mid(_over, "strong", x, line, NavFace.time_text(secs), UiKit.fs(16), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER if clock != "" else HORIZONTAL_ALIGNMENT_RIGHT, w)
	if clock != "":
		UiKit.write_mid(_over, "strong", x, line, "at %s" % clock, UiKit.fs(16), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, w)
	_over.draw_rect(Rect2(x, r.position.y + head - 3.0, w, 1.0), Color(1, 1, 1, 0.16))
	for i in range(int(_steps_from), mini(ceili(_steps_from + shown - 0.01), turns.size())):
		var t := turns[i]
		var row := i - _steps_from # rows from the top; one that is partly past the top or the foot fades
		var fade := clampf(1.0 - maxf(-row, row - shown + 1.0) * 2.2, 0.0, 1.0)
		if fade <= 0.0:
			continue
		var y := r.position.y + head + (row + 0.5) * step
		TurnSign.draw(_over, Vector2(x + step * 0.36, y), step * 0.66, t["sign"], Color(UiKit.ACCENT, fade), Color(UiKit.TEXT, 0.3 * fade))
		var far := Activities.distance_text(float(t["at"]) - done)
		var fw := UiKit.text_width("strong", far, UiKit.fs(14))
		var tx := x + step * 0.92
		var room := r.end.x - pad - tx - fw - 10.0
		var road := String(t.get("road", ""))
		UiKit.write_mid(_over, "strong", tx, y - (step * 0.17 if road != "" else 0.0), t["text"], UiKit.fs(15), Color(UiKit.TEXT, fade), HORIZONTAL_ALIGNMENT_LEFT, room)
		if road != "":
			UiKit.write_mid(_over, "body", tx, y + step * 0.2, road, UiKit.fs(13), Color(UiKit.DIM, UiKit.DIM.a * fade), HORIZONTAL_ALIGNMENT_LEFT, room)
		UiKit.write_mid(_over, "strong", r.end.x - pad - fw, y, far, UiKit.fs(14), Color(UiKit.DIM, UiKit.DIM.a * fade))
		if fade > 0.8:
			_hot.append([Rect2(x, y - step * 0.5, w, step), func() -> void: _go(route.at(float(t["at"])), 0.8)])
	_press(Rect2(x, r.end.y - foot + UiKit.px(8.0), w, UiKit.px(42.0)), "CLEAR ROUTE", "", false, func() -> void: nav.clear_route())


## North, the key to the colours, and light or dark, at the foot on the right.
func _draw_corner() -> void:
	var side := maxf(24.0, (size.x - 2300.0) * 0.5)
	var c := Vector2(size.x - side - 20.0, size.y - 62.0 - 34.0)
	_over.draw_circle(c, 20.0, Color(UiKit.INK, 0.86), true, -1.0, true)
	_over.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -15), c + Vector2(5, -3), c + Vector2(-5, -3)]), Color("ff4b3a"))
	UiKit.write_mid(_over, "bold", c.x - 20.0, c.y + 6.0, "N", 14, UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	var k := Rect2(c.x - 116.0, c.y - 20.0, 86.0, 40.0)
	_over.draw_style_box(NavFace.plate(UiKit.PLATE if _key else Color(UiKit.INK, 0.86), 20.0), k)
	UiKit.write_mid(_over, "bold", k.position.x, k.get_center().y, "KEY", 14, UiKit.INK if _key else UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, k.size.x)
	_hot.append([k, func() -> void: _key = not _key])
	_corner_box = Rect2(k.position, Vector2(c.x + 20.0 - k.position.x, 40.0)).grow(4.0)
	if not _key:
		return
	var rows := [["Motorway", 0], ["Main road", 2], ["Road", 3], ["Street", 4], ["Track", 6], ["Railway", 7], ["River", 8], ["Your route", 14], ["Drift zone", 15]]
	var grounds := [["Buildings", 0], ["Works", 2], ["Park", 3], ["Parking", 7], ["Farm", 11], ["Fuel", 13]]
	var row := UiKit.px(25.0)
	var box := Rect2(size.x - side - UiKit.px(300.0), c.y - 32.0 - row * rows.size() - 24.0, UiKit.px(300.0), row * rows.size() + 24.0)
	_over.draw_style_box(NavFace.plate(Color(UiKit.INK, 0.94), 12.0), box)
	_corner_box = _corner_box.merge(box)
	for i in rows.size():
		var y := box.position.y + 12.0 + row * (i + 0.5)
		var pair: Array = MapPainter.LINES[rows[i][1]]
		var fill := Color(String(pair[0][0])).lerp(Color(String(pair[1][0])), painter.night)
		var rim := Color(String(pair[0][1])).lerp(Color(String(pair[1][1])), painter.night)
		_over.draw_line(Vector2(box.position.x + 14.0, y), Vector2(box.position.x + 44.0, y), rim, 8.0, true)
		if rows[i][0] == "Railway": # light dashes on a dark line, as on the map
			for dash in 3:
				_over.draw_line(Vector2(box.position.x + 17.0 + dash * 9.0, y), Vector2(box.position.x + 22.0 + dash * 9.0, y), fill, 4.0, true)
		else:
			_over.draw_line(Vector2(box.position.x + 14.0, y), Vector2(box.position.x + 44.0, y), fill, 5.0, true)
		UiKit.write_mid(_over, "body", box.position.x + 54.0, y, rows[i][0], UiKit.fs(14), UiKit.TEXT)
	for i in grounds.size():
		var y := box.position.y + 12.0 + row * (i + 0.5)
		var pair: Array = MapPainter.GROUNDS[grounds[i][1]]
		var gx := box.position.x + box.size.x * 0.55
		_over.draw_rect(Rect2(gx, y - 7.0, 20.0, 14.0), Color(String(pair[0])).lerp(Color(String(pair[1])), painter.night))
		_over.draw_rect(Rect2(gx, y - 7.0, 20.0, 14.0), Color(1, 1, 1, 0.3), false, 1.0)
		UiKit.write_mid(_over, "body", gx + 30.0, y, grounds[i][0], UiKit.fs(14), UiKit.TEXT)
