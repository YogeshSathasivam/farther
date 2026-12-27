class_name NavFace
extends Control
## A sat-nav: the road ahead from above and behind, the way to go, the next turn, when one gets there,
## the limit and the name of the road. The car's own screen shows it with everything on it; in the corner of the
## display it is a round map, with the words beside it and a card over it when a turn is near.

const BLUE := Color("1f6fe0")
const ROUND := 208.0 # across the round one, 23 % of the height of the screen
const CARD := Vector2(252.0, 60.0) # the next turn over it
const LANES := 32.0 # as much higher with lanes on it
const BESIDE := 23.0 # one line next to it
const RIM := 17.0 # what the compass round the edge takes of the map

var world: World
var nav: Navigator
var acts: Activities
var vehicle: Vehicle
var u := 1.0 # size of words and signs
var is_round := false # the display's corner; set before setup
var words := 1.0 # size of the lines beside the round one
var card := Rect2() # where the round one has its next turn and its lines, from its own corner
var beside := Rect2()
var corner := 16.0
var show_turns := true
var show_limit := true
var show_clock := false # the car's screen has the time in it
var warn := Color(1.0, 0.2, 0.15)
var painter := MapPainter.new()
var route: NavRoute
var most_rate := 60.0 # pictures a second at most
var spent := 0.0 # milliseconds the last step took, for tests
var spent_on := PackedFloat32Array([0, 0, 0, 0]) # of which until the end of: where on the way, what to say, the map, the names
var _drawing := 0.0

var _pic := TextureRect.new()
var _pic_mat := ShaderMaterial.new()
var _names := MapLabels.new()
var _car := Control.new()
var _over := Control.new()
var _compass := Control.new()
var _arranged: Array = []
var _sharp := 1.0
var _task := -1
var _made: NavRoute
var _making: Array = [] # the navigator's legs that are being made into a line
var _stale := true
var _road := "" # what the road or the country here is called
var _road_key := Vector3i(0, 0, -2)
var _road_age := 0.0
var _road_task := -1
var _road_found := ""
var _heading := 0.0
var _mpp := 1.0
var _night := -1.0
var _wait := 0.0
var _owed := 0.0
var _says := {}
var _signature := 0
var _fresh := true
var _marked := Vector3i(0, 0, -1)
var _metres := 0.0 # along the route


func setup(in_world: World, with_nav: Navigator, with_acts: Activities) -> void:
	world = in_world
	nav = with_nav
	acts = with_acts
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = not is_round
	add_child(painter)
	painter.setup(MapStore.of(world), Vector2i(64, 64), true)
	_pic.texture = painter.view.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic_mat.shader = load("res://game/ui/shaders/nav_round.gdshader" if is_round else "res://game/ui/shaders/nav_panel.gdshader")
	_pic.material = _pic_mat
	_names.painter = painter
	_names.store = painter.store
	_names.most = 5 if is_round else 12
	_names.sign_words = not is_round
	_names.road_gap = 60.0 if is_round else 520.0
	_names.steady = 0.45
	_names.share_out = true
	_names.near_places = false
	_names.show_kinds = {"fuel": 1, "services": 1, "parking": 1, "hospital": 1, "station": 1, "depot": 1, "bus_depot": 1, "airfield": 1, "quarry": 1, "circuit": 1, "landmark": 1, "rail_crossing": 1}
	for c: Control in [_pic, _names, _car, _over, _compass]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
	_car.draw.connect(_draw_car)
	_over.draw.connect(_draw_over)
	_compass.draw.connect(_draw_compass)
	nav.route_changed.connect(func() -> void: _stale = true)
	resized.connect(arrange)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _road_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_road_task)
		_road_task = -1


## Says again where everything goes, after a change of size.
func arrange() -> void:
	if world == null or size.x < 8.0:
		return
	var sharp := get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 1.0
	_over.queue_redraw()
	_sharp = sharp
	var as_now := [size, u, sharp, corner, north_up()]
	if as_now == _arranged:
		return # only what stands round it has moved
	_arranged = as_now
	var pad := 16.0 * u if is_round else 0.0
	_pic.position = Vector2.ONE * -pad
	_pic.size = size + Vector2.ONE * pad * 2.0
	_names.scale = Vector2.ONE * u # the map and its names work in points of this size
	_names.size = size / u
	_over.size = size
	if is_round:
		_pic_mat.set_shader_parameter("across", size.x)
		_pic_mat.set_shader_parameter("pad", pad)
		_pic_mat.set_shader_parameter("one", u)
	else:
		_pic_mat.set_shader_parameter("box", size)
		_pic_mat.set_shader_parameter("radius", corner)
		_pic_mat.set_shader_parameter("edge", 1.4 * u if corner > 0.0 else 0.0)
	painter.resize(Vector2i((size * sharp).max(Vector2(16, 16)).min(Vector2(2048, 2048))), sharp * u)
	_place_map()
	_car.queue_redraw()
	_compass.queue_redraw()


# --- Where things are ---

func _banner() -> Rect2:
	return Rect2(0, 0, size.x, 66.0 * u) if _says.has("turn") else Rect2()


func _lanes() -> Rect2:
	return Rect2(0, _banner().size.y, size.x, 34.0 * u) if _says.has("lanes") else Rect2()


func _strip() -> Rect2:
	return Rect2(0, size.y - 34.0 * u, size.x, 34.0 * u) if _says.has("left") or show_clock else Rect2(0, size.y, size.x, 0)


func _job() -> Rect2:
	return Rect2(0, _strip().position.y - 30.0 * u, size.x, 30.0 * u) if _says.has("job") else Rect2(0, _strip().position.y, size.x, 0)


## The part of the map that nothing lies over.
func _open() -> Rect2:
	if is_round:
		return Rect2(Vector2.ZERO, size).grow(-RIM * u)
	var top := _banner().size.y + _lanes().size.y
	return Rect2(0, top, size.x, _job().position.y - top)


func _place_map() -> void:
	var open := _open()
	painter.low = (open.position.y + open.size.y * (0.68 if is_round else 0.74)) / size.y if painter.tilted and not north_up() else (open.position.y + open.size.y * (0.5 if is_round else 0.55)) / size.y
	painter.moved = true
	_compass.position = size * 0.5 if is_round else Vector2(size.x - 26.0 * u, open.position.y + 26.0 * u)
	_names.bounds = Rect2(open.position / u, open.size / u).grow(0.0 if is_round else -6.0)
	_names.ball = _names.bounds.size.x * 0.5 if is_round else 0.0
	_names.again()


func north_up() -> bool:
	return bool(Settings.v("ui/nav_north_up"))


# --- Every frame ---

func step(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle) or size.x < 8.0:
		return
	var from := Time.get_ticks_usec()
	_owed += dt
	if _owed < 1.0 / most_rate - 0.002:
		return
	dt = minf(_owed, 0.1)
	_owed = 0.0
	_follow_route()
	var xf := vehicle.get_global_transform_interpolated()
	var x := xf.origin.x + world.origin_x
	var z := xf.origin.z + world.origin_z
	var ahead := atan2(-xf.basis.z.x, xf.basis.z.z)
	if route != null:
		_metres = route.progress(x, z)
		painter.set_progress(_metres)
	_find_road(dt)
	spent_on[0] = (Time.get_ticks_usec() - from) / 1000.0
	_wait -= dt
	if _wait <= 0.0:
		_wait = 0.1
		if not is_equal_approx(get_viewport().get_final_transform().get_scale().x, _sharp):
			arrange() # the window has another size, and the map wants as many points
		_read()
		_mark_zone()
	spent_on[1] = (Time.get_ticks_usec() - from) / 1000.0
	# It turns with the car, a little behind it so that small corrections do not shake it.
	var want := 0.0 if north_up() else ahead
	_heading = want if _fresh else _heading + angle_difference(_heading, want) * (1.0 - exp(-dt * 7.0))
	var close := _want_mpp()
	_mpp = close if _fresh else _mpp * pow(close / _mpp, 1.0 - exp(-dt * 1.1))
	_fresh = false
	painter.pitch = 62.0 if north_up() else 47.0
	painter.look(x, z, _mpp, _heading)
	painter.set_night(night_of(world))
	painter.step(dt)
	spent_on[2] = (Time.get_ticks_usec() - from) / 1000.0
	_names.step(dt)
	spent_on[3] = (Time.get_ticks_usec() - from) / 1000.0
	_car.position = painter.to_screen(x, z) * u
	_car.rotation = angle_difference(_heading, ahead)
	_compass.rotation = -_heading
	spent = (Time.get_ticks_usec() - from) / 1000.0


## The drift zone on this road, if it has one, is purple.
func _mark_zone() -> void:
	var key := nav.cursor.key if nav.on_road and nav.cursor.valid() else Vector3i(0, 0, -1)
	if key == _marked or acts == null:
		return
	_marked = key
	var line := PackedFloat64Array()
	var zone: Array = acts.zone_of(key) if key.z >= 0 else []
	if zone.size() >= 2:
		var pts: PackedFloat64Array = nav.cursor.data()["points"]
		line = pts.slice(int(zone[0]) * 2, mini(int(zone[1]) + 1, pts.size() / 2) * 2)
	painter.set_mark(line)


## How dark the map is drawn, 0 day to 1 night. It goes dark in tunnels too.
static func night_of(w: Node) -> float:
	match String(Settings.v("ui/map_colours")):
		"day":
			return 0.0
		"night":
			return 1.0
	var a: Atmosphere = w.get("atmosphere")
	if a == null:
		return 0.0
	return snappedf(maxf(1.0 - smoothstep(0.22, 0.5, a.daylight), smoothstep(0.5, 0.9, a.enclosed)), 0.02)


## Close in towns and before a turn, wider at speed. Metres in a point, at the car.
func _want_mpp() -> float:
	var open := _open().size.y / u
	var calm := 0.85 if _says.get("built", false) else 1.1
	var wide := calm + minf(absf(vehicle.speed), 45.0) * (0.022 if _says.get("built", false) else 0.032)
	var out := wide
	if _says.has("turn") and int(_says["way"]) != 2:
		var d := float(_says["far"])
		if d < 420.0:
			# The junction stays well inside the frame on the way up to it.
			# With north up there is only half the map ahead, so it opens a little wider for it.
			out = clampf((d + 30.0) / (open * 0.95), 0.62, wide) if not north_up() else clampf((d + 30.0) / (open * 0.5), 0.62, wide * 1.7)
	return out


func _follow_route() -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_take_route(_made if nav.has_route and _made != null and _made.line.size() >= 4 else null)
		if route != null and is_same(_making, nav.route):
			NavRoute.share(_making, route)
		_making = []
	if not _stale or _task >= 0:
		return
	_stale = false
	if not nav.has_route or nav.route.is_empty():
		_take_route(null)
		return
	var ready := NavRoute.ready_for(nav.route)
	if ready != null:
		_take_route(ready)
		return
	_making = nav.route
	_task = WorkerThreadPool.add_task(build_route(nav, func(r: NavRoute) -> void: _made = r))


func _take_route(r: NavRoute) -> void:
	route = r
	if r != null:
		painter.set_route(r.line, r.arrays)
	else:
		painter.set_route(PackedFloat64Array())
	_wait = 0.0


## The work of making the line of the way the navigator has chosen, for a background thread.
static func build_route(n: Navigator, done: Callable) -> Callable:
	var gen := n.world.gen
	var places: Object = n.world.get("places")
	var legs := n.route.duplicate()
	var along := n.cursor.along() if n.cursor.valid() and n.cursor.key == legs[0]["key"] else (0.0 if legs[0]["forward"] else INF)
	var dest := Vector2(n.dest_x, n.dest_z)
	var side := RoadCursor.side
	return func() -> void: done.call(NavRoute.make(gen, legs, along, dest, side, places))


## What there is to say, a few times a second; drawn again only when it is something else.
func _read() -> void:
	var s := {}
	var cursor := nav.cursor
	var known := nav.on_road and cursor.valid()
	s["built"] = known and cursor.built_up()
	if show_turns:
		_read_turn(s)
		if is_round and s.has("turn"):
			_keep_near(s)
	if show_limit and known:
		var limit := cursor.speed_limit()
		var mph: bool = Settings.v("drive/units") == "mph"
		s["limit"] = int(round(limit * 0.621371 / 5.0)) * 5 if mph else int(round(limit / 10.0)) * 10
		s["over"] = vehicle.speed_kmh() > limit * 1.06 + 3.0
	s["road"] = _road
	var job := job_card(acts)
	if not job.is_empty():
		s["job"] = job
	if show_clock and world.atmosphere != null:
		s["clock"] = world.atmosphere.clock()
		var t: float = world.atmosphere.temperature
		s["outside"] = "%d°F" % roundi(t * 1.8 + 32.0) if Settings.v("drive/units") == "mph" else "%d°C" % roundi(t)
	var sig := hash([s.get("turn"), s.get("dist"), s.get("onto"), s.get("arrive"), s.get("left"), s.get("distance"), s.get("limit"), s.get("over"), s["road"], str(s.get("job")), s.get("clock"), str(s.get("lanes")), s.get("then"), s.get("at")])
	var shape := [_says.has("turn"), _says.has("lanes"), _says.has("left"), _says.has("job")]
	_says = s
	if shape != [s.has("turn"), s.has("lanes"), s.has("left"), s.has("job")]:
		_place_map()
	if sig != _signature:
		_signature = sig
		_over.queue_redraw()
		_names.kept_clear.clear()
		for r in _signs():
			_names.kept_clear.append(Rect2(r.position / u, r.size / u))


## In the corner only what matters now is shown: the next turn once it is near.
func _keep_near(s: Dictionary) -> void:
	var near := 600.0 if s.has("lanes") else clampf(absf(vehicle.speed) * 16.0, 420.0, 800.0)
	if _says.has("turn"):
		near *= 1.25 # so that slowing down for it does not take it away again
	if int(s["way"]) in [3, 9] or float(s["far"]) < near:
		return
	for key: String in ["turn", "dist", "onto", "then", "lanes"]:
		s.erase(key)


## For the display, which finds the room: 1 with a turn to show, 2 with lanes as well.
func turn_part() -> int:
	return (2 if _says.has("lanes") else 1) if _says.has("turn") else 0


## And how many lines stand next to it.
func beside_parts() -> int:
	return int(_says.has("job")) + int(_says.has("left")) + int(String(_says.get("road", "")) != "")


## How wide the lines beside the round map are: all of their room with a job or a way, otherwise the name of the place.
func beside_width() -> float:
	if not is_round or not beside.has_area():
		return 0.0
	if _says.has("job") or _says.has("left"):
		return beside.size.x
	return minf(UiKit.text_width("strong", String(_says.get("road", "")), int(16.0 * words)), beside.size.x)


func _read_turn(s: Dictionary) -> void:
	if nav.planning and not nav.has_route:
		s["turn"] = "Working out the way"
		s["way"] = 9
		s["far"] = 9999.0
		return
	if not nav.has_route:
		return
	s["turn"] = nav.turn
	s["way"] = nav.turn_way
	s["far"] = nav.turn_dist
	s["sign"] = {"way": nav.turn_way, "side": RoadCursor.side}
	var there := route.turn_after(_metres) if route != null else {}
	if route != null and nav.on_road and nav.turn_way != 3 and not there.is_empty():
		# The line knows the junctions as they are; a road running on into the next is not a turn.
		s["far"] = maxf(float(there["at"]) - _metres, 0.0)
		s["sign"] = there["sign"]
		s["at"] = there["at"]
		s["way"] = there["way"]
		s["turn"] = String(there["text"]) if int(there["way"]) != 2 else "Arrive at " + nav.dest_name
		s["onto"] = String(there["road"])
		var after := route.turn_after(_metres, 1)
		if not after.is_empty() and int(there["way"]) != 2 and float(after["at"]) - float(there["at"]) < 160.0:
			s["then"] = after["sign"]
	if int(s["way"]) != 3 and float(s["far"]) > 12.0:
		s["dist"] = Activities.distance_text(float(s["far"]))
	var hint: Variant = nav.get("lanes_hint")
	if hint is Array and not (hint as Array).is_empty() and float(s["far"]) < 600.0:
		s["lanes"] = hint
	var left: Variant = nav.get("eta")
	var secs := float(left) if left != null and float(left) > 0.0 else (route.seconds * (1.0 - _metres / maxf(route.length, 1.0)) if route != null else nav.remaining / 16.0)
	s["left"] = time_text(secs)
	s["distance"] = Activities.distance_text(nav.remaining)
	var clock := arrival_text(world, secs)
	if clock != "":
		s["arrive"] = clock


## The time of arrival, but only where a day lasts a real day, else "". With a faster clock "12:31, 15 min" at 09:32
## would look like a mistake.
static func arrival_text(w: Node, seconds: float) -> String:
	var a: Atmosphere = w.get("atmosphere")
	if a == null or not is_equal_approx(a.time_speed, 1.0):
		return ""
	return UiKit.clock_text(a.time_hours + seconds / 3600.0)


static func time_text(seconds: float) -> String:
	var m := maxi(roundi(seconds / 60.0), 1)
	return "%d min" % m if m < 60 else "%d h %02d min" % [m / 60, m % 60]


## Asks what the road is called when it is another one, and now and then on a road without a name. The
## answer comes from a background thread, since it may have to wait for country that is being made.
func _find_road(dt: float) -> void:
	_road_age += dt
	if _road_task >= 0:
		if not WorkerThreadPool.is_task_completed(_road_task):
			return
		WorkerThreadPool.wait_for_task_completion(_road_task)
		_road_task = -1
		if _road_found != _road:
			_road = _road_found
			_names.leave_out = _road
			_wait = 0.0
	var key := nav.cursor.key if nav.on_road and nav.cursor.valid() else Vector3i(0, 0, -1)
	if key == _road_key and _road_age < 2.0:
		return
	_road_key = key
	_road_age = 0.0
	var data := nav.cursor.data() if key.z >= 0 else {}
	var built := key.z >= 0 and nav.cursor.built_up()
	var at := vehicle.global_position
	_road_task = WorkerThreadPool.add_task(func() -> void: _road_found = _road_name(world, nav, key, data, built, at), false, "Naming the road")


## The road under the wheels, or else the place one is in, or the kind of country. On any thread.
static func _road_name(w: World, n: Navigator, key: Vector3i, data: Dictionary, built: bool, at: Vector3) -> String:
	var out := ""
	if key.z >= 0:
		var places: Object = w.get("places")
		out = String(places.call("name_of", key, data)) if places != null and places.has_method("name_of") else String(data.get("name", ""))
		if out == "" and built:
			var near := n.nearest_node(at.x + w.origin_x, at.z + w.origin_z)
			if Navigator.is_place(int(near.get("type", 0))):
				out = near["name"]
	return out if out != "" else w.describe(at)


## The job being done, when there is one: title, line, time, ... See Activities.
static func job_card(a: Activities) -> Dictionary:
	if a == null:
		return {}
	var job: Variant = a.get("job")
	if job is Object and is_instance_valid(job) and (job as Object).has_method("card"):
		var c: Variant = (job as Object).call("card")
		return c if c is Dictionary else {}
	return {}


# --- Drawing ---

func _draw_car() -> void:
	_car.scale = Vector2(1.0, 0.86) if painter.tilted else Vector2.ONE
	var s := 15.0 * u
	draw_arrow(_car, s)


## The player's own arrow, pointing up.
static func draw_arrow(ci: CanvasItem, s: float) -> void:
	var p := PackedVector2Array([Vector2(0, -1.05), Vector2(0.78, 0.85), Vector2(0, 0.45), Vector2(-0.78, 0.85)])
	var big := PackedVector2Array()
	var small := PackedVector2Array()
	for q in p:
		big.append(q * s)
		small.append((q + Vector2(0, -0.02)) * s * 0.76)
	big.append(big[0])
	ci.draw_circle(Vector2(0, s * 0.1), s * 1.42, Color(BLUE, 0.18), true, -1.0, true)
	ci.draw_colored_polygon(big.slice(0, 4), Color.WHITE)
	ci.draw_polyline(big, Color.WHITE, s * 0.2, true)
	ci.draw_colored_polygon(small, BLUE)


func _draw_compass() -> void:
	if is_round:
		_draw_bezel()
		return
	var r := 14.0 * u
	_compass.draw_circle(Vector2.ZERO, r, Color(UiKit.INK, 0.72), true, -1.0, true)
	_compass.draw_colored_polygon(PackedVector2Array([Vector2(0, -r * 0.78), Vector2(r * 0.34, 0), Vector2(-r * 0.34, 0)]), Color("ff4b3a"))
	_compass.draw_colored_polygon(PackedVector2Array([Vector2(0, r * 0.78), Vector2(r * 0.34, 0), Vector2(-r * 0.34, 0)]), Color(0.9, 0.91, 0.92))


## Marks round the edge that turn with the map; the red one is north.
func _draw_bezel() -> void:
	var r := size.x * 0.5 - 4.6 * u
	for i in range(1, 16):
		var way := Vector2.from_angle(TAU * i / 16.0 - PI * 0.5)
		var long := (6.0 if i % 4 == 0 else 3.4) * u
		_compass.draw_line(way * r, way * (r - long), Color(1, 1, 1, 0.8 if i % 4 == 0 else 0.45), (1.8 if i % 4 == 0 else 1.2) * u, true)
	_compass.draw_colored_polygon(PackedVector2Array([Vector2(0, -r + 2.4 * u), Vector2(5.4 * u, -r + 10.0 * u), Vector2(-5.4 * u, -r + 10.0 * u)]), Color("ff4b3a"))
	var px := int(12.5 * u)
	_compass.draw_string_outline(UiKit.font("bold"), Vector2(-10.0 * u, -r + 20.4 * u), "N", HORIZONTAL_ALIGNMENT_CENTER, 20.0 * u, px, int(3.0 * u), Color(UiKit.INK, 0.8))
	_compass.draw_string(UiKit.font("bold"), Vector2(-10.0 * u, -r + 20.4 * u), "N", HORIZONTAL_ALIGNMENT_CENTER, 20.0 * u, px, Color.WHITE)


## Where the signs lie over the map, so that no name is written under them.
func _signs() -> Array[Rect2]:
	var open := _open()
	if is_round:
		var here := size * Vector2(0.5, painter.low)
		return [Rect2(here - Vector2(18, 18) * u, Vector2(36, 36) * u)]
	var out: Array[Rect2] = [Rect2(Vector2(size.x - 46.0 * u, open.position.y), Vector2(46.0, 46.0) * u)]
	var car := size * Vector2(0.5, painter.low)
	out.append(Rect2(car - Vector2(24, 24) * u, Vector2(48, 48) * u))
	if _says.has("limit"):
		out.append(Rect2(0, open.end.y - 56.0 * u, 56.0 * u, 56.0 * u))
	out.append(_pill())
	return out


func _pill() -> Rect2:
	var text := String(_says.get("road", ""))
	if text == "":
		return Rect2()
	var w := minf(UiKit.text_width("strong", text, int(14.0 * u)) + 24.0 * u, size.x - 128.0 * u)
	var open := _open()
	return Rect2((size.x - w) * 0.5, open.end.y - 32.0 * u, w, 25.0 * u)


static var _boxes: Dictionary = {}


static func plate(colour: Color, radius: float, top: bool = true, bottom: bool = true) -> StyleBoxFlat:
	var key := [colour, int(radius), top, bottom]
	if not _boxes.has(key):
		if _boxes.size() > 60:
			_boxes.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = colour
		sb.corner_radius_top_left = int(radius) if top else 0
		sb.corner_radius_top_right = int(radius) if top else 0
		sb.corner_radius_bottom_left = int(radius) if bottom else 0
		sb.corner_radius_bottom_right = int(radius) if bottom else 0
		_boxes[key] = sb
	return _boxes[key]


func _draw_over() -> void:
	var from := Time.get_ticks_usec()
	_draw_signs()
	_drawing += (Time.get_ticks_usec() - from) / 1000.0


## Milliseconds spent writing names and signs since this was last asked, for tests.
func drawn() -> float:
	var out := _drawing + _names.cost
	_drawing = 0.0
	_names.cost = 0.0
	return out


func _draw_signs() -> void:
	if _says.is_empty():
		return
	if is_round:
		_draw_round()
		return
	if _says.has("turn"):
		_draw_banner(_banner(), u)
	if _says.has("lanes"):
		_draw_lanes(_lanes(), _says["lanes"], u)
	if _says.has("job"):
		_draw_job(_job(), _says["job"])
	var strip := _strip()
	if strip.size.y > 0.0:
		_draw_strip(strip)
	var pill := _pill()
	if pill.size.x > 0.0:
		_over.draw_style_box(plate(Color(UiKit.INK, 0.78), pill.size.y * 0.5), pill)
		UiKit.write_mid(_over, "strong", pill.position.x + 8.0 * u, pill.get_center().y, String(_says["road"]), int(14.0 * u), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, pill.size.x - 16.0 * u)
	if _says.has("limit"):
		draw_limit(_over, Vector2(31.0 * u, _open().end.y - 31.0 * u), 20.0 * u, int(_says["limit"]), bool(_says["over"]), warn)


## The round one: the limit hangs on the rim, the turn stands over it and the rest beside it.
func _draw_round() -> void:
	if _says.has("turn") and card.has_area():
		var lanes := _says.has("lanes")
		var k := card.size.y / (CARD.y + (LANES if lanes else 0.0))
		_over.draw_style_box(plate(Color(UiKit.INK, 0.9), 12.0 * k), card)
		_draw_banner(Rect2(card.position, Vector2(card.size.x, CARD.y * k)), k)
		if lanes:
			_draw_lanes(Rect2(card.position + Vector2(0.0, CARD.y * k), Vector2(card.size.x, LANES * k)), _says["lanes"], k)
	if _says.has("limit"):
		var out := (size.x * 0.5 + 11.0 * u) * sqrt(0.5)
		draw_limit(_over, size * 0.5 + Vector2(out, -out), 17.0 * u, int(_says["limit"]), bool(_says["over"]), warn)
	if not beside.has_area():
		return
	var y := beside.position.y + BESIDE * words * 0.5
	var x := beside.position.x
	if _says.has("job"):
		var job: Dictionary = _says["job"]
		var figure := _job_figure(job)
		var w := UiKit.text_width("num", figure, int(16.0 * words)) + 8.0 * words if figure != "" else 0.0
		UiIcons.draw(_over, String(job.get("icon", "box")), Vector2(x + 8.0 * words, y), 16.0 * words, UiKit.ACCENT_HI)
		_say("strong", x + 22.0 * words, y, String(job.get("line", job.get("title", ""))), 15.0, UiKit.TEXT, beside.size.x - 22.0 * words - w)
		_say("num", beside.end.x - w + 8.0 * words, y, figure, 16.0, _job_colour(job), w)
		y += BESIDE * words
	if _says.has("left"):
		UiIcons.draw(_over, "pin", Vector2(x + 8.0 * words, y), 15.0 * words, UiKit.ACCENT_HI)
		var after := x + 22.0 * words
		if _says.has("arrive"):
			var clock := String(_says["arrive"])
			_say("num", after, y, clock, 17.0, UiKit.TEXT, 70.0 * words)
			after += 10.0 * words + UiKit.text_width("num", clock, int(17.0 * words))
		_say("strong", after, y, "%s   %s" % [_says["left"], _says["distance"]], 15.0, Color(UiKit.TEXT, 0.9), beside.end.x - after)
		y += BESIDE * words
	if String(_says.get("road", "")) != "":
		_say("strong", x, y, String(_says["road"]), 16.0, UiKit.TEXT, beside.size.x)


## Words straight on the picture of the road, with a dark edge; smaller when they need to be.
func _say(kind: String, x: float, y: float, text: String, px: float, colour: Color, room: float) -> void:
	var s := _size_for(kind, text, px * words, room)
	var f := UiKit.font(kind)
	var at := Vector2(x, y + s * 0.36)
	if UiKit.text_width(kind, text, s) > room:
		while text.length() > 1 and UiKit.text_width(kind, text + "…", s) > room:
			text = text.left(-1).strip_edges(false, true)
		text += "…"
	_over.draw_string_outline(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, room, s, int(maxf(3.0, 5.0 * words)), Color(UiKit.INK, 0.55 * colour.a))
	_over.draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, room, s, colour)


static func _size_for(kind: String, text: String, px: float, room: float) -> int:
	var s := int(px)
	while s > int(px * 0.86) and UiKit.text_width(kind, text, s) > room:
		s -= 1
	return s


## The limit as the sign at the roadside shows it, with a ring round it when going too fast.
static func draw_limit(ci: CanvasItem, at: Vector2, r: float, limit: int, over: bool, warn_colour: Color) -> void:
	if over:
		ci.draw_circle(at, r * 1.34, Color(warn_colour, 0.92), true, -1.0, true)
	else:
		ci.draw_circle(at, r * 1.1, Color(0, 0, 0, 0.28), true, -1.0, true)
	ci.draw_circle(at, r, Color(0.98, 0.98, 0.97), true, -1.0, true)
	ci.draw_arc(at, r * 0.87, 0.0, TAU, 48, Color(0.82, 0.07, 0.08), r * 0.2, true)
	UiKit.write_mid(ci, "bold", at.x - r, at.y, str(limit), int(r * (0.92 if limit < 100 else 0.72)), UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)


func _draw_banner(b: Rect2, k: float) -> void:
	if not is_round:
		_over.draw_style_box(plate(Color(UiKit.INK, 0.93), corner, true, false), b)
	var at := b.position
	var sq := b.size.y
	var ink := UiKit.TEXT
	if int(_says["way"]) == 9:
		UiIcons.draw(_over, "route", at + Vector2(sq * 0.5, sq * 0.5), sq * 0.5, UiKit.ACCENT_HI)
	else:
		TurnSign.draw(_over, at + Vector2(sq * 0.54, sq * 0.5), sq * 0.76, _says.get("sign", TurnSign.STRAIGHT), UiKit.ACCENT, Color(ink, 0.34))
	var x := at.x + sq + 10.0 * k
	var room := b.end.x - x - 14.0 * k
	if _says.has("then"):
		# What comes straight after it, small at the right.
		var c := Vector2(b.end.x - 28.0 * k, at.y + sq * 0.5)
		UiKit.write_mid(_over, "body", c.x - 20.0 * k, at.y + sq * 0.2, "then", int(11.0 * k), UiKit.DIM, HORIZONTAL_ALIGNMENT_CENTER, 40.0 * k)
		TurnSign.draw(_over, c + Vector2(0, 8.0 * k), 30.0 * k, _says["then"], ink, Color(ink, 0.3))
		room -= 48.0 * k
	var onto := String(_says.get("onto", ""))
	var text := String(_says["turn"])
	if _says.has("dist"):
		UiKit.write_units(_over, x, at.y + sq * 0.34, _says["dist"], int(29.0 * k), ink)
		_fit("strong", x, at.y + sq * 0.74, onto if onto != "" else text, 16.0, Color(ink, 0.92), room, k)
	else:
		_fit("strong", x, at.y + sq * (0.36 if onto != "" else 0.5), text, 18.0, ink, room, k)
		if onto != "":
			_fit("body", x, at.y + sq * 0.72, onto, 15.0, UiKit.DIM, room, k)


## Words made as small as they need to be, down to a point, to fit.
func _fit(kind: String, x: float, y: float, text: String, px: float, colour: Color, room: float, k: float) -> void:
	var s := _size_for(kind, text, px * k, room)
	var f := UiKit.font(kind)
	_over.draw_string(f, Vector2(x, y + s * 0.363), text, HORIZONTAL_ALIGNMENT_LEFT, room, s, colour, TextServer.JUSTIFICATION_NONE)


## Lane advice: one arrow a lane, the good ones bright. Each is {ways: [-1, 0, 1, ...], good}.
func _draw_lanes(r: Rect2, lanes: Array, k: float) -> void:
	if is_round:
		_over.draw_line(r.position + Vector2(12.0 * k, 0.0), Vector2(r.end.x - 12.0 * k, r.position.y), Color(1, 1, 1, 0.12), 1.0)
	else:
		_over.draw_rect(r, Color(UiKit.INK, 0.86))
	var each := minf(38.0 * k, r.size.x / maxf(lanes.size(), 1.0))
	var x := r.position.x + (r.size.x - each * lanes.size()) * 0.5
	for i in lanes.size():
		var l: Variant = lanes[i]
		var good := bool((l as Dictionary).get("good", false)) if l is Dictionary else bool(l)
		var ways: Array = (l as Dictionary).get("ways", [0]) if l is Dictionary else [0]
		var c := UiKit.TEXT if good else Color(UiKit.TEXT, 0.28)
		var arms := PackedFloat32Array()
		for w: Variant in ways.slice(1):
			arms.append(float(w) * PI * 0.5)
		TurnSign.draw(_over, Vector2(x + each * (i + 0.5), r.get_center().y), r.size.y * 0.78, {"way": 0, "out": float(ways[0]) * PI * 0.5 if not ways.is_empty() else 0.0, "arms": arms}, c, Color(c, c.a * 0.5))
		if i > 0:
			_over.draw_line(Vector2(x + each * i, r.position.y + 7.0 * k), Vector2(x + each * i, r.end.y - 7.0 * k), Color(1, 1, 1, 0.18), 1.0)


func _draw_job(r: Rect2, job: Dictionary) -> void:
	_over.draw_rect(r, Color(UiKit.INK, 0.86))
	UiIcons.draw(_over, String(job.get("icon", "box")), Vector2(r.position.x + 20.0 * u, r.get_center().y), 17.0 * u, UiKit.ACCENT_HI)
	var figure := _job_figure(job)
	var w := UiKit.text_width("num", figure, int(17.0 * u)) if figure != "" else 0.0
	var line := String(job.get("line", job.get("title", "")))
	UiKit.write_mid(_over, "strong", r.position.x + 38.0 * u, r.get_center().y, line, int(14.0 * u), UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 62.0 * u - w)
	UiKit.write_mid(_over, "num", r.end.x - w - 14.0 * u, r.get_center().y, figure, int(17.0 * u), _job_colour(job))


static func _job_figure(job: Dictionary) -> String:
	var left: Variant = job.get("time_left", job.get("time"))
	if left is String:
		return left
	return "%d:%02d" % [int(left) / 60, int(left) % 60] if left != null else ""


func _job_colour(job: Dictionary) -> Color:
	var left: Variant = job.get("time_left", job.get("time"))
	return UiKit.TEXT if left is String or left == null or float(left) > 30.0 else warn


## Along the foot: time and distance (and arrival, see arrival_text) on the way somewhere, otherwise the time and the weather.
func _draw_strip(r: Rect2) -> void:
	_over.draw_style_box(plate(Color(UiKit.INK, 0.93), corner, false, true), r)
	var y := r.get_center().y
	var parts: Array = []
	if _says.has("left"):
		parts = [[String(_says["left"]), "strong"], [String(_says["distance"]), "strong"]]
		if _says.has("arrive"):
			parts.push_front([String(_says["arrive"]), "num"])
	elif _says.has("clock"):
		parts = [[String(_says["clock"]), "num"], [String(_says["outside"]), "strong"]]
	var each := r.size.x / maxf(parts.size(), 1.0)
	for i in parts.size():
		if i == 0 and _says.has("left"):
			UiIcons.draw(_over, "pin", Vector2(r.position.x + 22.0 * u, y), 15.0 * u, UiKit.ACCENT_HI)
			UiKit.write_mid(_over, parts[0][1], r.position.x + 36.0 * u, y, parts[0][0], int((16.0 if parts[0][1] == "strong" else 18.0) * u), UiKit.TEXT)
			continue
		var align := HORIZONTAL_ALIGNMENT_CENTER if i < parts.size() - 1 and i > 0 else (HORIZONTAL_ALIGNMENT_RIGHT if i > 0 else HORIZONTAL_ALIGNMENT_LEFT)
		UiKit.write_mid(_over, parts[i][1], r.position.x + each * i + 14.0 * u, y, parts[i][0], int((16.0 if parts[i][1] == "strong" else 18.0) * u), UiKit.TEXT, align, each - 28.0 * u)
