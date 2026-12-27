class_name Navigator
extends Node
## Knows where the player is on the road network, finds routes to places and
## gives directions along them. Autodrive follows the route when there is one.

signal route_changed
signal arrived(place: String)
signal stop_reached(index: int, point: Dictionary) # each place of a line given to go_to_line
signal places_found(list: Array)
signal places_so_far(list: Array) # the nearest ones, while find_places is still looking further out
signal landmarks_found(list: Array)

const SHARP := 112.0 # degrees, the most that something long is asked to turn at a junction if it can be helped
const SNUG := 0.05 # least room to a kerb that will do for something long, metres
const PROFILES := {"car": 0, "bus": 1, "truck": 2}

var world: World
var vehicle: Vehicle
var driver: PlayerDriver
var cursor := RoadCursor.new() # the player's place on the roads
var on_road := false
var route: Array = [] # legs: {key, forward, length, to}
var has_route := false
var planning := false
var _next: Dictionary = {} # chosen while another route was still being worked out: its turn comes right after
var _next_yard: Dictionary = {}
var _dropped := false # the route being worked out is not wanted any more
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
var lanes_hint: Array = [] # the lanes here from left to right, {ways: [-1, 0, 1] it leads, good: right for the route}; empty when any will do
var steps: Array = [] # what is to be done on the way: {leg, text, way, exit, name, at (metres from the start), dist (metres from here)}
var stops: Array = [] # the places of a line being followed, in turn
var stop_index := 0
var _timer := 0.0
var _off := 0.0
var _task := -1
var _result: Dictionary = {}
var _places_task := -1
var _places: Array = []
var _places_near: Array = [] # found by the search so far, not told yet
var _places_lock := Mutex.new()
var _warm_task := -1
var _warm_cell := Vector2i(1 << 30, 0)
var _sites_task := -1
var _sites: Array = []
var _dest: Dictionary = {} # what was asked for: see _go
var _line := PackedVector2Array()
var _line_base := Vector2i.ZERO
var _past := 0.0 # metres of the last road that lie beyond the destination
var _plan_for_autodrive: Dictionary = {}
var _told_back := "" # the place whose way was said to begin by turning round
var _leads_on := false # the route was asked for with autodrive on, so it does not begin by turning round
var yard: Dictionary = {} # {road, along} of the gate, when the next route begins inside a depot; used once
var _came_from: Dictionary = {} # the same for the route being followed, until it is on the road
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
		var dropped := _dropped
		_dropped = false
		if not _next.is_empty():
			var to := _next
			_next = {}
			yard = _next_yard
			_go(to)
		elif not dropped:
			_accept(_result)
	if _places_task >= 0:
		_places_lock.lock()
		var near := _places_near
		_places_near = []
		_places_lock.unlock()
		if not near.is_empty() and not WorkerThreadPool.is_task_completed(_places_task):
			places_so_far.emit(near)
	if _warm_task >= 0 and WorkerThreadPool.is_task_completed(_warm_task):
		WorkerThreadPool.wait_for_task_completion(_warm_task)
		_warm_task = -1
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
	_look_ahead()
	if has_route:
		_guide(0.2)


func _exit_tree() -> void:
	for t in [_task, _places_task, _sites_task, _warm_task]:
		if t >= 0:
			WorkerThreadPool.wait_for_task_completion(t)


func _locate() -> void:
	cursor.roads = world.roads
	var pos := vehicle.global_position
	var fwd := -vehicle.global_transform.basis.z
	# Where a slip road leaves a motorway the two lie on top of each other: it is taken to go the way the route does.
	cursor.plan = _plan_for_autodrive if has_route and cursor.valid() and cursor.joins_ahead() else {}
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
## [{cell, type, name, x, z, dist}, ...] nearest first. What is near is told at once through
## places_so_far when the rest takes a while.
func find_places(reach_cells: int = 7) -> void:
	if _places_task >= 0 or vehicle == null:
		return
	var wx := vehicle.global_position.x + world.origin_x
	var wz := vehicle.global_position.z + world.origin_z
	var gen := world.gen
	_places_near = []
	_places_task = WorkerThreadPool.add_task(func() -> void:
		var out: Array = []
		var world_seed := int(gen.get_seed())
		var told := Time.get_ticks_msec()
		for ring in reach_cells + 1:
			for cell in _ring(Vector2i(int(floor(wx / 3000.0)), int(floor(wz / 3000.0))), ring):
				var n := gen.get_place(cell.x, cell.y)
				if not n.is_empty() and is_place(int(n["type"])):
					out.append({"cell": cell, "type": int(n["type"]), "name": PlaceNames.name_for(world_seed, cell), "x": float(n["x"]), "z": float(n["z"]), "dist": Vector2(float(n["x"]) - wx, float(n["z"]) - wz).length()})
			if Time.get_ticks_msec() - told > 60 or ring == reach_cells:
				told = Time.get_ticks_msec()
				out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
				_places_lock.lock()
				_places_near = out.duplicate()
				_places_lock.unlock()
		_places = out)


## The cells a number of steps away from one.
static func _ring(c: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for j in range(-r, r + 1):
		for i in range(-r, r + 1):
			if maxi(absi(i), absi(j)) == r:
				out.append(c + Vector2i(i, j))
	return out


## Where the villages and towns lie takes working out the first time. Done quietly on the way,
## a little further than any list asks for, so that the map can show them the moment it opens.
func _look_ahead() -> void:
	var cell := Vector2i(int(floor((vehicle.global_position.x + world.origin_x) / 3000.0)), int(floor((vehicle.global_position.z + world.origin_z) / 3000.0)))
	if cell == _warm_cell or _warm_task >= 0 or _places_task >= 0:
		return
	_warm_cell = cell
	var gen := world.gen
	_warm_task = WorkerThreadPool.add_task(func() -> void:
		for ring in 11:
			for c in _ring(cell, ring):
				gen.get_place(c.x, c.y), false, "Looking for places ahead")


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
			if not world.gen.has_cell(cell.x, cell.y):
				continue # not known yet, and nobody waits for it here
			var n := world.gen.get_node(cell.x, cell.y)
			if n.get("exists", false) and not (n["arms"] as Array).is_empty():
				var d := Vector2(float(n["x"]) - wx, float(n["z"]) - wz).length()
				if d < best_d:
					best_d = d
					best = {"cell": cell, "type": int(n["type"]), "x": float(n["x"]), "z": float(n["z"]), "name": PlaceNames.name_for(int(world.gen.get_seed()), cell)}
	return best


# --- Routes ---

func clear_route() -> void:
	_next = {}
	if _task >= 0:
		_dropped = true
		planning = false
	_plan_for_autodrive = {}
	if driver != null and driver.autodrive != null:
		driver.autodrive.cursor.plan = _plan_for_autodrive
	_told_back = ""
	has_route = false
	route = []
	steps = []
	_line = PackedVector2Array()
	exit_number = 0
	eta = 0.0
	lanes_hint = []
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
	return d


## The road nearest to where a route is to end. It may be a place nobody has been to yet, whose roads take a moment to
## lay out, so this runs on the worker thread.
static func _find_road(gen: WorldGen, dest: Dictionary) -> Dictionary:
	var d := dest.duplicate()
	d["road"] = Vector3i(0, 0, -1)
	d["along"] = 0.0
	var hit := gen.nearest_road(float(d["x"]), float(d["z"]), 3000.0)
	if not hit.get("found", false):
		return d
	var key: Vector3i = hit["key"]
	var pts: PackedFloat64Array = gen.get_road(key.x, key.y, key.z)["points"]
	var gone := 0.0
	for i in int(hit["index"]):
		gone += Vector2(pts[i * 2 + 2] - pts[i * 2], pts[i * 2 + 3] - pts[i * 2 + 1]).length()
	d["road"] = key
	d["along"] = gone + float(hit["t"]) * 6.0
	return d


func _go(dest: Dictionary) -> void:
	var begin: Dictionary = yard
	yard = {}
	if begin.is_empty() and not on_road:
		failed = "Get onto a road first"
		route_changed.emit()
		return
	if _task >= 0:
		if dest == _dest and begin.is_empty() and not _dropped:
			return # that is the one being worked out
		_next = dest
		_next_yard = begin
	_dest = dest
	dest_node = dest["node"]
	dest_name = dest["name"]
	dest_type = int(dest["type"])
	failed = ""
	planning = true
	if _task >= 0:
		route_changed.emit()
		return
	var gen := world.gen
	var places := world.places
	var key := cursor.key
	var forward := cursor.forward
	var at := cursor.along()
	_result = {}
	_came_from = begin
	if not begin.is_empty():
		key = begin["road"]
		at = float(begin["along"])
	# Autodrive does not turn round in the road, so its routes always lead on from here. Something long can hardly do it.
	var turn_cost: float = 1.0e6 if (driver != null and driver.autodrive_on) else (45.0 if String(dest["profile"]) == "car" else 600.0)
	if not begin.is_empty():
		turn_cost = 0.0 # out of a gate one may turn either way
	_leads_on = driver != null and driver.autodrive_on
	var profile: int = PROFILES.get(dest["profile"], 0)
	var side := RoadCursor.side
	var body := {}
	if vehicle != null and (is_instance_valid(vehicle.trailer) or float(vehicle.spec["length"]) > 8.0):
		var behind: Trailer = vehicle.trailer if is_instance_valid(vehicle.trailer) else null
		body = TurnWay.body_of(vehicle.spec) if behind == null else TurnWay.body_of(vehicle.spec, behind.reach(), behind.overhang(), float(behind.spec["width"]))
	_task = WorkerThreadPool.add_task(func() -> void: _result = _plan(gen, places, key, at, forward, dest, profile, turn_cost, side, body))
	route_changed.emit()


## Runs on a worker thread: the way there, and what to say on the way.
static func _plan(gen: WorldGen, places: Places, key: Vector3i, at: float, forward: bool, dest: Dictionary, profile: int, turn_cost: float, side: float, body: Dictionary = {}) -> Dictionary:
	if not dest.has("road"):
		dest = _find_road(gen, dest)
	var way := {}
	var tight: Array = []
	for attempt in 5 if not body.is_empty() else 1:
		way = gen.plan_route(key, at, forward, dest["road"], float(dest["along"]), int(dest["side"]), dest["node"], profile, turn_cost, side, tight)
		if way.has("error") or body.is_empty() or _tight_turns(gen, way["legs"], body, side, tight) == 0:
			break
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
		elif int(next["kind"]) == 3 and int(leg["kind"]) == 2:
			step["text"] = "Take the exit"
			step["way"] = int(side)
		elif int(next["kind"]) == 2 and int(leg["kind"]) == 3:
			step["text"] = "Join the motorway"
			step["way"] = 0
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
		if int(leg["lanes"]) > 1:
			var open := _open_ways(gen, leg, 35.0 if leg.has("exit") else 24.0, side)
			step["lanes"] = lane_advice(int(leg["lanes"]), open, int(step["way"]), side)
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
	if not body.is_empty():
		way["free"] = keep_free(way)
	return way


## Adds the turns of a route that a long vehicle could not make without touching a kerb to a list for
## WorldGen.plan_route, and says how many were new.
static func _tight_turns(gen: WorldGen, legs: Array, body: Dictionary, side: float, tight: Array) -> int:
	var found := 0
	for i in legs.size() - 1:
		var a: Dictionary = legs[i]
		var b: Dictionary = legs[i + 1]
		if int(a["arms"]) < 3 or int(a["control"]) == RoadStreamer.MERGE or a["key"] == b["key"]:
			continue
		var turn := [a["key"], a["forward"], b["key"], b["forward"]]
		if tight.has(turn):
			continue
		# From the outer lane, as anything long takes its turns.
		var ka: Vector3i = a["key"]
		var kb: Vector3i = b["key"]
		var plan := gen.plan_turn(ka, a["forward"], kb, b["forward"], RoadCursor.lane_of(gen.get_road(ka.x, ka.y, ka.z)), RoadCursor.lane_of(gen.get_road(kb.x, kb.y, kb.z)), body, side)
		# Nor round a corner sharper than a bus line has, where there is another way: it can be done, but it is no pleasure.
		var sharp: bool = absf(float(a["angle"])) > SHARP and not plan.get("round", false)
		if not plan.is_empty() and (float(plan["clear"]) < SNUG or sharp):
			tight.append(turn)
			found += 1
	return found


const FREE := 4.0 # the squares that a long vehicle's way is noted down in, metres


## Where nobody may park along a route, for something long: beside a narrow street, and wider at every turn, where it
## swings out, and where it stops. The squares are the keys. Runs on a worker thread.
static func keep_free(way: Dictionary) -> Dictionary:
	var out := {}
	var pts: PackedVector2Array = way.get("line", PackedVector2Array())
	var legs: Array = way.get("legs", [])
	if pts.is_empty():
		return out
	var base := pts_base(way)
	var goal := Vector2(float(way.get("x", INF)), float(way.get("z", INF))) - Vector2(base.x, base.y)
	for l in legs.size():
		var leg: Dictionary = legs[l]
		var from := int(leg["line_from"])
		var to := int(legs[l + 1]["line_from"]) if l + 1 < legs.size() else pts.size()
		var bends_in := l > 0 and absf(float(legs[l - 1].get("angle", 0.0))) > 24.0
		var bends_out := l + 1 < legs.size() and absf(float(leg.get("angle", 0.0))) > 24.0
		for i in range(from, to):
			var p := pts[i] + Vector2(base.x, base.y)
			var near := bends_in and pts[i].distance_to(pts[from]) < 32.0 or bends_out and pts[i].distance_to(pts[to - 1]) < 32.0
			near = near or pts[i].distance_to(goal) < 52.0 # it pulls in to the kerb there, and out again
			var reach := 7.5 if near else 4.6
			var till := pts[i + 1] + Vector2(base.x, base.y) if i + 1 < pts.size() else p
			for s in ceili(maxf(p.distance_to(till), 1.0) / FREE):
				var q := p.move_toward(till, s * FREE)
				for x in range(floori((q.x - reach) / FREE), floori((q.x + reach) / FREE) + 1):
					for z in range(floori((q.y - reach) / FREE), floori((q.y + reach) / FREE) + 1):
						if ((Vector2(x, z) + Vector2(0.5, 0.5)) * FREE).distance_to(q) < reach:
							out[Vector2i(x, z)] = true
	return out


## The same for a whole line of a bus, before it sets off: [{road, along, side, x, z}, ...]. Runs on a worker thread.
static func free_for_line(gen: WorldGen, places: Places, points: Array, body: Dictionary) -> Dictionary:
	var out := {}
	for i in points.size() - 1:
		var a: Dictionary = points[i]
		var b: Dictionary = points[i + 1]
		var dest := {"node": Vector3i(0, 0, -1), "road": b["road"], "along": float(b["along"]), "side": int(b["side"]) * int(RoadCursor.side), "x": b["x"], "z": b["z"], "name": "", "type": 0, "profile": "bus"}
		var way := _plan(gen, places, a["road"], float(a["along"]), int(a["side"]) * RoadCursor.side > 0.0, dest, PROFILES["bus"], 600.0, RoadCursor.side, body)
		if not way.has("error"):
			out.merge(way.get("free", {}))
	return out


## The ways there are out of the junction at the end of a leg: -1 left, 0 straight on, 1 right.
static func _open_ways(gen: WorldGen, leg: Dictionary, straight: float, side: float) -> Array:
	var key: Vector3i = leg["key"]
	var to: Vector3i = leg["to"]
	var into := -_way_out(gen, key, not leg["forward"])
	var out: Array = []
	for arm: Array in gen.get_node(to.x, to.y, to.z).get("arms", []):
		var k: Vector3i = arm[0]
		if k == key:
			continue
		var d := gen.get_road(k.x, k.y, k.z)
		if bool(d["one_way"]) and bool(arm[1]) != (side > 0.0):
			continue
		var angle := rad_to_deg(into.angle_to(_way_out(gen, k, arm[1])))
		var way := 0 if absf(angle) < straight else (1 if angle > 0.0 else -1)
		if int(d["kind"]) == 3 and int(leg["kind"]) == 2:
			way = int(side) # slip roads leave a motorway on the outside, however gently
		if not out.has(way):
			out.append(way)
	return out


## The direction in which a road leads away from one of its ends.
static func _way_out(gen: WorldGen, key: Vector3i, starts: bool) -> Vector2:
	var pts := gen.road_line(key.x, key.y, key.z)
	var n := pts.size() / 2
	if n < 2:
		return Vector2.RIGHT
	var i := 0 if starts else n - 1
	var j := mini(4, n - 1) if starts else maxi(n - 5, 0)
	return Vector2(pts[j * 2] - pts[i * 2], pts[j * 2 + 1] - pts[i * 2 + 1]).normalized()


## What each lane of a road is for at the junction ahead, from left to right as the driver sees
## them, and which are right for going way (-1 left, 0 straight on, 1 right, 3 back again).
## open: the ways there are. Turns are made from the lane on that side, as RoadCursor drives
## them; empty when any lane will do.
static func lane_advice(count: int, open: Array, way: int, side: float) -> Array:
	var outside := int(side)
	var out: Array = []
	var bad := 0
	for i in count: # from the middle of the road outwards
		var ways: Array = []
		for w: int in [-1, 0, 1]:
			var here := w == 0 or (w == outside and i == count - 1) or (w == -outside and i == 0)
			if here and (open.has(w) or w == way):
				ways.append(w)
		if ways.is_empty():
			# Between the two, where there is no going straight on.
			ways.append(outside if open.has(outside) and (i * 2 >= count or not open.has(-outside)) else -outside)
		var good := i == 0 if way == 3 else ways.has(way)
		bad += 0 if good else 1
		out.append({"ways": ways, "good": good})
	if bad == 0:
		return []
	if side < 0.0:
		out.reverse()
	return out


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
	if world.towns != null:
		(world.towns as Towns).free_route = result.get("free", {})
	_line_base = pts_base(result)
	dest_x = result["x"]
	dest_z = result["z"]
	dest_type = result["type"]
	_past = float(result.get("past", 0.0))
	has_route = true
	leg = -1
	_off = 0.0
	if not _came_from.is_empty() and not route.is_empty():
		var first: Dictionary = route[0]
		remaining = maxf(route_length() - _past - (float(_came_from["along"]) if first["forward"] else float(first["length"]) - float(_came_from["along"])), 0.0)
	_plan_for_autodrive = {}
	for i in range(0, route.size() - 1):
		_plan_for_autodrive[route[i]["to"]] = [route[i + 1]["key"], route[i + 1]["forward"]]
	_guide(0.0)
	route_changed.emit()
	_tell_if_back()


## Says so at once if the way there begins by turning round, before the driver sets off the wrong way.
func _tell_if_back() -> void:
	if driver == null or not _came_from.is_empty() or route.is_empty() or _told_back == dest_name:
		return
	if route[0]["key"] == cursor.key and bool(route[0]["forward"]) != cursor.forward:
		_told_back = dest_name
		driver.message.emit("The way to %s is behind you: turn round when you can" % dest_name)
	elif route.size() > 1 and route[0]["key"] == route[1]["key"]:
		_told_back = dest_name
		driver.message.emit("The way to %s turns round at the end of this road" % dest_name)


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
	if on_road and leg >= 0 and absf(cursor.tangent().dot(-vehicle.global_transform.basis.z)) > 0.8:
		_came_from = {}
	if not on_road:
		_off = 0.0
		turn = "Go back to the road" if _came_from.is_empty() else "Drive out of the gate"
		turn_way = 0
		turn_dist = 0.0
		return
	var found := -1
	for i in route.size():
		if route[i]["key"] != cursor.key:
			continue
		if found < 0:
			found = i
		if i >= leg and bool(route[i]["forward"]) == cursor.forward:
			found = i # a route that turns round somewhere has the same road twice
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
		if driver != null and driver.autodrive_on and not _leads_on and _task < 0:
			_go(_dest) # planned for somebody who would turn round here; autodrive does not
			return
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
	lanes_hint = []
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
	if int(next["leg"]) == found:
		lanes_hint = next.get("lanes", [])
