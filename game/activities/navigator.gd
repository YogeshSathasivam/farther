class_name Navigator
extends Node
## Knows where the player is on the road network, finds routes to places and
## gives directions along them. Autodrive follows the route when there is one.

signal route_changed
signal arrived(place: String)
signal stop_reached(index: int, point: Dictionary) # each place of a line given to go_to_line
signal places_found(list: Array)
signal landmarks_found(list: Array)

const PROFILES := {"car": 0, "bus": 1, "truck": 2}

var world: World
var vehicle: Vehicle
var driver: PlayerDriver
var cursor := RoadCursor.new() # the player's place on the roads
var on_road := false
var route: Array = [] # legs: {key, forward, length, to}
var has_route := false
var planning := false
var failed := ""
var dest_node := Vector3i.ZERO
var dest_name := ""
var dest_type := 0
var dest_x := 0.0
var dest_z := 0.0
var remaining := 0.0 # metres to go
var leg := -1
var turn := "" # what to do at the next junction
var turn_way := 0 # -1 left, 1 right, 0 on, 2 arrive, 3 turn round
var turn_dist := 0.0
var eta := 0.0 # seconds to go, as the road usually runs
var exit_number := 0 # which exit to take when the next thing to do is a roundabout, otherwise 0
var lanes_hint := PackedByteArray() # the lanes of this road from the middle outwards: 1 for those that lead the right way
var steps: Array = [] # what is to be done on the way: {leg, text, way, exit, name, at (metres from the start), dist (metres from here)}
var stops: Array = [] # the places of a line being followed, in turn
var stop_index := 0
var _timer := 0.0
var _off := 0.0
var _task := -1
var _result: Dictionary = {}
var _places_task := -1
var _places: Array = []
var _sites_task := -1
var _sites: Array = []
var _dest: Dictionary = {} # what was asked for: see _go
var _line := PackedVector2Array()
var _line_base := Vector2i.ZERO
var _past := 0.0 # metres of the last road that lie beyond the destination
var _plan_for_autodrive: Dictionary = {}
var replans := 0 # times a new way had to be found after leaving the route
var replan_reason := ""


## Villages, towns and cities are places; plain junctions and waypoints are not.
static func is_place(type: int) -> bool:
	return type >= 1 and type <= 3


func _ready() -> void:
	# Keeps answering while the drive stands still behind the map or a menu.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		planning = false
		_accept(_result)
	if _places_task >= 0 and WorkerThreadPool.is_task_completed(_places_task):
		WorkerThreadPool.wait_for_task_completion(_places_task)
		_places_task = -1
		places_found.emit(_places)
	if _sites_task >= 0 and WorkerThreadPool.is_task_completed(_sites_task):
		WorkerThreadPool.wait_for_task_completion(_sites_task)
		_sites_task = -1
		landmarks_found.emit(_sites)
	if vehicle == null or not is_instance_valid(vehicle) or world == null:
		return
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 0.2
	_locate()
	if has_route:
		_guide(0.2)


func _exit_tree() -> void:
	for t in [_task, _places_task, _sites_task]:
		if t >= 0:
			WorkerThreadPool.wait_for_task_completion(t)


func _locate() -> void:
	cursor.roads = world.roads
	var pos := vehicle.global_position
	var fwd := -vehicle.global_transform.basis.z
	var lateral := cursor.follow(pos) if cursor.valid() else INF
	if is_inf(lateral) or absf(lateral) > 25.0:
		cursor.seat(pos, fwd, 60.0)
		lateral = cursor.follow(pos) if cursor.valid() else INF
	on_road = not is_inf(lateral) and absf(lateral) < 25.0
	if on_road:
		# The way the car points is the way it is taken to be going, even while it rolls back.
		if cursor.tangent().dot(fwd) < -0.2:
			cursor.forward = not cursor.forward


# --- Finding places ---

## Looks for settlements near the player. The answer comes through places_found:
## [{cell, type, name, x, z, dist}, ...] nearest first.
func find_places(reach_cells: int = 7) -> void:
	if _places_task >= 0 or vehicle == null:
		return
	var wx := vehicle.global_position.x + world.origin_x
	var wz := vehicle.global_position.z + world.origin_z
	var gen := world.gen
	_places_task = WorkerThreadPool.add_task(func() -> void:
		var out: Array = []
		var c := Vector2i(int(floor(wx / 3000.0)), int(floor(wz / 3000.0)))
		var world_seed := int(gen.get_seed())
		for j in range(-reach_cells, reach_cells + 1):
			for i in range(-reach_cells, reach_cells + 1):
				var cell := c + Vector2i(i, j)
				var n := gen.get_place(cell.x, cell.y)
				if not n.is_empty() and is_place(int(n["type"])):
					out.append({"cell": cell, "type": int(n["type"]), "name": PlaceNames.name_for(world_seed, cell), "x": float(n["x"]), "z": float(n["z"]), "dist": Vector2(float(n["x"]) - wx, float(n["z"]) - wz).length()})
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
		_places = out)


## Looks for airfields, quarries and circuits. The answer comes through landmarks_found:
## [{key, kind, name, x, z (the gate), along, dist}, ...] nearest first.
func find_landmarks(reach_cells: int = 6) -> void:
	if _sites_task >= 0 or vehicle == null:
		return
	var wx := vehicle.global_position.x + world.origin_x
	var wz := vehicle.global_position.z + world.origin_z
	var gen := world.gen
	_sites_task = WorkerThreadPool.add_task(func() -> void:
		var out: Array = []
		var c := Vector2i(int(floor(wx / 3000.0)), int(floor(wz / 3000.0)))
		var world_seed := int(gen.get_seed())
		for j in range(-reach_cells, reach_cells + 1):
			for i in range(-reach_cells, reach_cells + 1):
				for dir in 4:
					var key := Vector3i(c.x + i, c.y + j, dir)
					if not gen.has_road(key.x, key.y, dir):
						continue
					var s := gen.get_site(key.x, key.y, dir)
					if s.is_empty():
						continue
					var g := _gate(gen, key, s)
					g["dist"] = Vector2(float(g["x"]) - wx, float(g["z"]) - wz).length()
					g["name"] = PlaceNames.landmark(world_seed, key, int(s["kind"]))
					out.append(g)
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
		_sites = out)


## Where the way into a site leaves its road, and how far along the road that is.
static func _gate(gen: WorldGen, key: Vector3i, s: Dictionary) -> Dictionary:
	var at := Vector2(float(s["x"]) + float(s["vx"]) * float(s["road_v"]), float(s["z"]) + float(s["vz"]) * float(s["road_v"]))
	var pts: PackedFloat64Array = gen.get_road(key.x, key.y, key.z)["points"]
	var best := INF
	var along := 0.0
	var gone := 0.0
	for i in pts.size() / 2:
		var p := Vector2(pts[i * 2], pts[i * 2 + 1])
		if i > 0:
			gone += p.distance_to(Vector2(pts[i * 2 - 2], pts[i * 2 - 1]))
		var d := p.distance_squared_to(at)
		if d < best:
			best = d
			along = gone
	return {"key": key, "kind": int(s["kind"]), "x": at.x, "z": at.y, "along": along, "length": gone}


## The node nearest a world position, for choosing a destination on the map.
func nearest_node(wx: float, wz: float) -> Dictionary:
	var c := Vector2i(int(floor(wx / 3000.0)), int(floor(wz / 3000.0)))
	var best := {}
	var best_d := INF
	for j in range(-1, 2):
		for i in range(-1, 2):
			var cell := c + Vector2i(i, j)
			var n := world.gen.get_node(cell.x, cell.y)
			if n.get("exists", false) and not (n["arms"] as Array).is_empty():
				var d := Vector2(float(n["x"]) - wx, float(n["z"]) - wz).length()
				if d < best_d:
					best_d = d
					best = {"cell": cell, "type": int(n["type"]), "x": float(n["x"]), "z": float(n["z"]), "name": PlaceNames.name_for(int(world.gen.get_seed()), cell)}
	return best


# --- Routes ---

func clear_route() -> void:
	_plan_for_autodrive = {}
	if driver != null and driver.autodrive != null:
		driver.autodrive.cursor.plan = _plan_for_autodrive
	has_route = false
	route = []
	steps = []
	_line = PackedVector2Array()
	exit_number = 0
	eta = 0.0
	lanes_hint = PackedByteArray()
	leg = -1
	turn = ""
	remaining = 0.0
	route_changed.emit()


## Starts working out a route to the gate of an airfield, a quarry or a circuit, as given by find_landmarks.
func go_to_landmark(site: Dictionary) -> void:
	stops = []
	_go({"node": Vector3i(0, 0, -1), "road": site["key"], "along": float(site["along"]), "side": 0, "x": float(site["x"]), "z": float(site["z"]), "name": String(site["name"]), "type": 0, "reach": 30.0, "profile": "car"})


## Starts working out a route to the middle of a cell's place, or to its main junction.
func go_to(cell: Vector2i, place_name: String = "", type: int = 0) -> void:
	stops = []
	_go({"node": Vector3i(cell.x, cell.y, 0), "road": Vector3i.ZERO, "along": 0.0, "side": 0, "name": place_name if place_name != "" else PlaceNames.name_for(int(world.gen.get_seed()), cell), "type": type, "reach": 55.0, "profile": "car"})


## Starts working out a route to any point: {x, z} and, where known, name, kind, road, along,
## side (1 or -1 to arrive on that side of the road, for stops), reach (metres that count as
## there) and profile ("car", "bus" or "truck"; the last two keep off lanes, tracks and tight streets).
func go_to_point(point: Dictionary) -> void:
	stops = []
	_go(_as_dest(point))


## Visits the points in turn, as a bus does its stops. stop_reached tells of each, arrived of the last.
func go_to_line(points: Array) -> void:
	if points.is_empty():
		return
	stops = points.duplicate()
	stop_index = 0
	_go(_as_dest(stops[0]))


func _as_dest(point: Dictionary) -> Dictionary:
	var d := {"node": Vector3i(0, 0, -1), "x": float(point["x"]), "z": float(point["z"]), "name": String(point.get("name", "the place you chose")), "type": 0, "side": int(point.get("side", 0)), "reach": float(point.get("reach", 30.0)), "profile": String(point.get("profile", "car"))}
	if d["profile"] == "car" and not point.has("side"):
		d["side"] = 0
	d["side"] = int(d["side"]) * int(RoadCursor.side) # the way to face so that the kerb there is this one
	if point.has("road") and point.has("along"):
		d["road"] = point["road"]
		d["along"] = float(point["along"])
	else:
		var hit := world.gen.nearest_road(float(d["x"]), float(d["z"]), 3000.0)
		if not hit.get("found", false):
			d["road"] = Vector3i(0, 0, -1)
			d["along"] = 0.0
			return d
		d["road"] = hit["key"]
		var pts: PackedFloat64Array = world.gen.get_road(d["road"].x, d["road"].y, d["road"].z)["points"]
		var gone := 0.0
		for i in int(hit["index"]):
			gone += Vector2(pts[i * 2 + 2] - pts[i * 2], pts[i * 2 + 3] - pts[i * 2 + 1]).length()
		d["along"] = gone + float(hit["t"]) * 6.0
	return d


func _go(dest: Dictionary) -> void:
	if not on_road:
		failed = "Get onto a road first"
		route_changed.emit()
		return
	if _task >= 0:
		return
	_dest = dest
	dest_node = dest["node"]
	dest_name = dest["name"]
	dest_type = int(dest["type"])
	failed = ""
	planning = true
	var gen := world.gen
	var places := world.places
	var key := cursor.key
	var forward := cursor.forward
	var at := cursor.along()
	_result = {}
	# Autodrive does not turn round in the road, so its routes always lead on from here.
	var turn_cost := 1.0e6 if (driver != null and driver.autodrive_on) else 45.0
	var profile: int = PROFILES.get(dest["profile"], 0)
	var side := RoadCursor.side
	_task = WorkerThreadPool.add_task(func() -> void: _result = _plan(gen, places, key, at, forward, dest, profile, turn_cost, side))
	route_changed.emit()


## Runs on a worker thread: the way there, and what to say on the way.
static func _plan(gen: WorldGen, places: Places, key: Vector3i, at: float, forward: bool, dest: Dictionary, profile: int, turn_cost: float, side: float) -> Dictionary:
	var way := gen.plan_route(key, at, forward, dest["road"], float(dest["along"]), int(dest["side"]), dest["node"], profile, turn_cost, side)
	if way.has("error"):
		return way
	if dest.has("x"):
		way["x"] = dest["x"]
		way["z"] = dest["z"]
	way["type"] = dest["type"]
	var legs: Array = way["legs"]
	var out: Array = []
	for leg: Dictionary in legs:
		leg["name"] = places.name_of(leg["key"], leg)
	for i in legs.size() - 1:
		var leg: Dictionary = legs[i]
		var next: Dictionary = legs[i + 1]
		var angle := float(leg["angle"])
		var onto := String(next["name"])
		var step := {"leg": i, "way": 1 if angle > 0.0 else -1, "exit": 0, "name": onto, "angle": angle}
		var hand := "right" if angle > 0.0 else "left"
		if leg["key"] == next["key"]:
			step["text"] = "Turn round"
			step["way"] = 3
		elif leg.has("exit"):
			var n := int(leg["exit"])
			step["exit"] = n
			step["text"] = "At the roundabout take the %s exit" % ["first", "second", "third", "fourth", "fifth", "sixth", "seventh"][clampi(n - 1, 0, 6)]
			if absf(angle) < 35.0:
				step["way"] = 0
		elif int(leg["arms"]) < 3 or absf(angle) < 24.0:
			continue
		elif absf(angle) < 55.0:
			step["text"] = "Bear " + hand
		elif absf(angle) < 130.0:
			step["text"] = "Turn " + hand
		else:
			step["text"] = "Sharp " + hand
		out.append(step)
	out.append({"leg": legs.size() - 1, "way": 2, "exit": 0, "name": "", "angle": 0.0, "text": "Arrive at " + String(dest["name"])})
	way["steps"] = out
	# The line on the map, from where the route begins to where it ends.
	var line := PackedVector2Array()
	for i in legs.size():
		var leg: Dictionary = legs[i]
		var k: Vector3i = leg["key"]
		var pts := gen.road_line(k.x, k.y, k.z)
		var n := pts.size() / 2
		var base := pts_base(way)
		leg["line_from"] = line.size()
		for j in range(0, n, 2):
			var q := j if leg["forward"] else n - 1 - j
			line.append(Vector2(pts[q * 2] - base.x, pts[q * 2 + 1] - base.y))
	way["line"] = line
	return way


## The route's line is kept as metres from its end, so that small numbers will do far from the world's middle.
static func pts_base(way: Dictionary) -> Vector2i:
	return Vector2i(int(way["x"]), int(way["z"]))


## World points of the way ahead, x and z in turn, for drawing.
func line() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if not has_route or _line.is_empty():
		return out
	var from := int(route[maxi(leg, 0)]["line_from"])
	if leg >= 0 and on_road and route[leg]["key"] == cursor.key:
		# Leave out what lies behind.
		var n := cursor.count()
		var done := int(cursor.idx if route[leg]["forward"] else n - 1.0 - cursor.idx)
		from = mini(from + done / 2 + 1, _line.size() - 1)
		out.append(vehicle.global_position.x + world.origin_x)
		out.append(vehicle.global_position.z + world.origin_z)
	for i in range(from, _line.size()):
		out.append(_line[i].x + _line_base.x)
		out.append(_line[i].y + _line_base.y)
	return out


func _accept(result: Dictionary) -> void:
	if result.has("error") or not result.has("legs"):
		failed = String(result.get("error", "No route found"))
		has_route = false
		route_changed.emit()
		return
	route = result["legs"]
	steps = result["steps"]
	_line = result["line"]
	_line_base = pts_base(result)
	dest_x = result["x"]
	dest_z = result["z"]
	dest_type = result["type"]
	_past = float(result.get("past", 0.0))
	has_route = true
	leg = -1
	_off = 0.0
	_plan_for_autodrive = {}
	for i in range(0, route.size() - 1):
		_plan_for_autodrive[route[i]["to"]] = [route[i + 1]["key"], route[i + 1]["forward"]]
	_guide(0.0)
	route_changed.emit()


## Total length of the route from where it was planned, in metres.
func route_length() -> float:
	var total := 0.0
	for l: Dictionary in route:
		total += float(l["length"])
	return total


func _guide(dt: float) -> void:
	var pos := vehicle.global_position
	var to_dest := Vector2(dest_x - world.origin_x - pos.x, dest_z - world.origin_z - pos.z).length()
	if to_dest < float(_dest["reach"]) or (leg == route.size() - 1 and on_road and cursor.key == route[leg]["key"] and remaining < 8.0 and _dest["node"].z < 0):
		var place := dest_name
		if stop_index < stops.size() - 1:
			var was := stop_index
			stop_index += 1
			stop_reached.emit(was, stops[was])
			_go(_as_dest(stops[stop_index]))
			return
		var last := stops.size() - 1
		clear_route()
		if last >= 0:
			stop_reached.emit(last, stops[last])
			stops = []
		arrived.emit(place)
		return
	if driver != null and driver.autodrive != null:
		driver.autodrive.cursor.plan = _plan_for_autodrive
	if not on_road:
		_off += dt
		turn = "Go back to the road"
		turn_way = 0
		turn_dist = 0.0
		return
	var found := -1
	for i in route.size():
		if route[i]["key"] == cursor.key:
			found = i
			break
	if found < 0:
		# In the middle of a junction the nearest road is anybody's guess: wait until clear of it.
		var along := cursor.along()
		var edge := minf(45.0, cursor.length() * 0.35)
		if along < edge or cursor.length() - along < edge:
			return
		_off += dt
		turn = "Finding a new way"
		turn_way = 0
		if _off > 2.0 and _task < 0:
			_off = 0.0
			replans += 1
			replan_reason = "left the route onto road %s at %d m" % [cursor.key, int(cursor.along())]
			_go(_dest)
		return
	leg = found
	if bool(route[found]["forward"]) != cursor.forward:
		_off += dt
		turn = "Turn round when you can"
		turn_way = 3
		turn_dist = 0.0
		remaining = cursor.along() if cursor.forward else cursor.length() - cursor.along()
		for i in range(found, route.size()):
			remaining += float(route[i]["length"])
		if _off > 10.0 and _task < 0:
			# Going the other way for a while: there may be a better route from here.
			_off = 0.0
			replans += 1
			replan_reason = "going the wrong way on road %s" % cursor.key
			_go(_dest)
		return
	_off = 0.0
	var here := cursor.to_junction()
	remaining = here
	for i in range(found + 1, route.size()):
		remaining += float(route[i]["length"])
	remaining = maxf(remaining - _past, 0.0)
	var leg_length := maxf(cursor.length(), 1.0)
	eta = maxf(float(route[-1]["time"]) - float(route[found]["time"]) + here / leg_length * (float(route[found]["time"]) - (float(route[found - 1]["time"]) if found > 0 else 0.0)), 0.0)
	# The next thing to do, however many junctions are driven straight across before it.
	exit_number = 0
	lanes_hint = PackedByteArray()
	var gone := here
	var next := {}
	var k := found
	for step: Dictionary in steps:
		var at := int(step["leg"])
		if at < found:
			continue
		while k < at:
			k += 1
			gone += float(route[k]["length"])
		step["dist"] = gone
		if next.is_empty():
			next = step
	if next.is_empty():
		return
	turn_dist = float(next["dist"])
	turn_way = int(next["way"])
	turn = String(next["text"])
	exit_number = int(next["exit"])
	if turn_way == 2:
		turn_dist = remaining
	elif String(next["name"]) != "":
		turn += " onto " + String(next["name"])
	var lanes := int(route[found]["lanes"])
	if lanes > 1 and int(next["leg"]) == found:
		for i in lanes:
			var outer := i == lanes - 1
			var inner := i == 0
			var toward := turn_way * RoadCursor.side
			lanes_hint.append(1 if turn_way in [0, 2, 3] or (toward > 0.0 and outer) or (toward < 0.0 and inner) else 0)
