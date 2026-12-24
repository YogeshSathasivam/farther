class_name Navigator
extends Node
## Knows where the player is on the road network, finds routes to places and
## gives directions along them. Autodrive follows the route when there is one.

signal route_changed
signal arrived(place: String)
signal places_found(list: Array)
signal landmarks_found(list: Array)

const DI := [1, 0, 1, 1]
const DJ := [0, 1, 1, -1]
const MAX_VISITS := 2500

var world: World
var vehicle: Vehicle
var driver: PlayerDriver
var cursor := RoadCursor.new() # the player's place on the roads
var on_road := false
var route: Array = [] # legs: {key, forward, length, to}
var has_route := false
var planning := false
var failed := ""
var dest_cell := Vector2i.ZERO
var dest_name := ""
var dest_type := 0
var dest_x := 0.0
var dest_z := 0.0
var remaining := 0.0 # metres to go
var leg := -1
var turn := "" # what to do at the next junction
var turn_way := 0 # -1 left, 1 right, 0 on, 2 arrive, 3 turn round
var turn_dist := 0.0
var _timer := 0.0
var _off := 0.0
var _task := -1
var _result: Dictionary = {}
var _places_task := -1
var _places: Array = []
var _sites_task := -1
var _sites: Array = []
var _dest_gate: Dictionary = {} # when the destination is beside a road rather than at a junction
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
				var n := gen.get_node(cell.x, cell.y)
				if n.get("exists", false) and is_place(int(n["type"])) and _has_roads(gen, cell):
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


static func _has_roads(gen: WorldGen, cell: Vector2i) -> bool:
	for dir in 4:
		if gen.has_road(cell.x, cell.y, dir) or gen.has_road(cell.x - DI[dir], cell.y - DJ[dir], dir):
			return true
	return false


## The node nearest a world position, for choosing a destination on the map.
func nearest_node(wx: float, wz: float) -> Dictionary:
	var c := Vector2i(int(floor(wx / 3000.0)), int(floor(wz / 3000.0)))
	var best := {}
	var best_d := INF
	for j in range(-1, 2):
		for i in range(-1, 2):
			var cell := c + Vector2i(i, j)
			var n := world.gen.get_node(cell.x, cell.y)
			if n.get("exists", false) and _has_roads(world.gen, cell):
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
	leg = -1
	turn = ""
	remaining = 0.0
	route_changed.emit()


## Starts working out a route to the gate of an airfield, a quarry or a circuit, as given by find_landmarks.
func go_to_landmark(site: Dictionary) -> void:
	var key: Vector3i = site["key"]
	go_to(Vector2i(key.x, key.y), site["name"], 0, site)


## Starts working out a route to a node of the road network.
func go_to(cell: Vector2i, place_name: String = "", type: int = 0, gate: Dictionary = {}) -> void:
	if not on_road:
		failed = "Get onto a road first"
		route_changed.emit()
		return
	if _task >= 0:
		return
	dest_cell = cell
	dest_name = place_name if place_name != "" else PlaceNames.name_for(int(world.gen.get_seed()), cell)
	dest_type = type
	_dest_gate = gate
	failed = ""
	planning = true
	var gen := world.gen
	var key := cursor.key
	var forward := cursor.forward
	var done := cursor.along()
	var total := cursor.length()
	_result = {}
	# Autodrive does not turn round in the road, so its routes always lead on from here.
	var turn_cost := 1.0e7 if (driver != null and driver.autodrive_on) else 500.0
	_task = WorkerThreadPool.add_task(func() -> void: _result = _plan(gen, key, forward, done, total, cell, turn_cost) if gate.is_empty() else _plan_gate(gen, key, forward, done, total, gate, turn_cost))
	route_changed.emit()


static func _edge_length(gen: WorldGen, key: Vector3i, cache: Dictionary) -> Array:
	if cache.has(key):
		return cache[key]
	var r := gen.get_road(key.x, key.y, key.z)
	var out := [INF, 1]
	if r.get("exists", false):
		var pts: PackedFloat64Array = r["points"]
		var length := 0.0
		for i in range(1, pts.size() / 2):
			length += Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length()
		out = [length, int(r["cls"])]
	cache[key] = out
	return out


## The way to a gate part of the way along a road: to whichever end of that road is quicker, then along it.
static func _plan_gate(gen: WorldGen, key: Vector3i, forward: bool, done: float, total: float, gate: Dictionary, turn_cost: float) -> Dictionary:
	var road: Vector3i = gate["key"]
	var along := float(gate["along"])
	var length := float(gate["length"])
	var best := {}
	var best_far := INF
	if key == road and (along > done) == forward:
		best = {"legs": [{"key": road, "forward": forward, "length": length, "to": Vector2i(road.x, road.y)}]}
	else:
		for from_a: bool in [true, false]:
			var end := Vector2i(road.x, road.y) if from_a else Vector2i(road.x + DI[road.z], road.y + DJ[road.z])
			var way := _plan(gen, key, forward, done, total, end, turn_cost)
			if way.has("error"):
				continue
			var legs: Array = way["legs"]
			if legs[-1]["key"] != road or legs.size() == 1:
				legs.append({"key": road, "forward": from_a, "length": length, "to": Vector2i(road.x + DI[road.z], road.y + DJ[road.z]) if from_a else Vector2i(road.x, road.y)})
			var far := along if legs[-1]["forward"] else length - along
			for i in legs.size() - 1:
				far += float(legs[i]["length"])
			if legs[0]["forward"] != forward:
				far += turn_cost
			if far < best_far:
				best_far = far
				best = way
	if best.is_empty():
		return {"error": "No way through by road was found"}
	best["x"] = float(gate["x"])
	best["z"] = float(gate["z"])
	best["type"] = 0
	best["past"] = length - along if (best["legs"] as Array)[-1]["forward"] else along
	return best


## Shortest way by time over the network of nodes. Runs on a worker thread.
static func _plan(gen: WorldGen, key: Vector3i, forward: bool, done: float, total: float, goal: Vector2i, turn_cost: float) -> Dictionary:
	var goal_node := gen.get_node(goal.x, goal.y)
	if not goal_node.get("exists", false):
		return {"error": "There is no road to that place"}
	var gx := float(goal_node["x"])
	var gz := float(goal_node["z"])
	var a_cell := Vector2i(key.x, key.y)
	var b_cell := Vector2i(key.x + DI[key.z], key.y + DJ[key.z])
	var ahead := b_cell if forward else a_cell
	var behind := a_cell if forward else b_cell
	var to_ahead := (total - done) if forward else done
	var cache := {}
	var first := _edge_length(gen, key, cache)
	var pace: Array = [1.0, 1.25, 2.2] # time per metre against a main road
	var first_pace: float = pace[clampi(int(first[1]), 0, 2)]
	# cost so far, how we got there (cell came from, edge used, direction)
	var cost := {ahead: to_ahead * first_pace, behind: (total - to_ahead) * first_pace + turn_cost}
	var came := {ahead: [null, key, forward], behind: [null, key, not forward]}
	var open: Array = [ahead, behind]
	var closed := {}
	var pos_cache := {}
	var visits := 0
	while not open.is_empty() and visits < MAX_VISITS:
		# Small open lists: a plain scan for the best is quick enough.
		var best_i := 0
		var best_f := INF
		for i in open.size():
			var c: Vector2i = open[i]
			if not pos_cache.has(c):
				var n := gen.get_node(c.x, c.y)
				pos_cache[c] = Vector2(float(n.get("x", 0.0)), float(n.get("z", 0.0)))
			var f: float = float(cost[c]) + (pos_cache[c] as Vector2).distance_to(Vector2(gx, gz))
			if f < best_f:
				best_f = f
				best_i = i
		var cell: Vector2i = open[best_i]
		open.remove_at(best_i)
		if cell == goal:
			break
		if closed.has(cell):
			continue
		closed[cell] = true
		visits += 1
		for dir in 4:
			for outward: bool in [true, false]:
				var from := cell if outward else Vector2i(cell.x - DI[dir], cell.y - DJ[dir])
				if not gen.has_road(from.x, from.y, dir):
					continue
				var k := Vector3i(from.x, from.y, dir)
				var next := Vector2i(cell.x + DI[dir], cell.y + DJ[dir]) if outward else from
				if closed.has(next):
					continue
				var e := _edge_length(gen, k, cache)
				if is_inf(float(e[0])):
					continue
				var c2: float = float(cost[cell]) + float(e[0]) * float(pace[clampi(int(e[1]), 0, 2)])
				if not cost.has(next) or c2 < float(cost[next]):
					cost[next] = c2
					came[next] = [cell, k, outward]
					open.append(next)
	if not came.has(goal):
		return {"error": "No way through by road was found"}
	var legs: Array = []
	var at: Variant = goal
	while at != null:
		var step: Array = came[at]
		legs.push_front({"key": step[1], "forward": step[2], "length": float(_edge_length(gen, step[1], cache)[0]), "to": at})
		at = step[0]
	return {"legs": legs, "x": gx, "z": gz, "type": int(goal_node["type"])}


func _accept(result: Dictionary) -> void:
	if result.has("error") or not result.has("legs"):
		failed = String(result.get("error", "No route found"))
		has_route = false
		route_changed.emit()
		return
	route = result["legs"]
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
	if to_dest < (55.0 if _dest_gate.is_empty() else 30.0):
		var place := dest_name
		clear_route()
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
		if along < 45.0 or cursor.length() - along < 45.0:
			return
		_off += dt
		turn = "Finding a new way"
		turn_way = 0
		if _off > 2.0 and _task < 0:
			_off = 0.0
			replans += 1
			replan_reason = "left the route onto road %s at %d m" % [cursor.key, int(cursor.along())]
			go_to(dest_cell, dest_name, dest_type, _dest_gate)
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
			go_to(dest_cell, dest_name, dest_type, _dest_gate)
		return
	_off = 0.0
	var here := cursor.to_junction()
	remaining = here
	for i in range(found + 1, route.size()):
		remaining += float(route[i]["length"])
	remaining = maxf(remaining - _past, 0.0)
	turn_dist = here
	if found == route.size() - 1:
		turn_dist = maxf(here - _past, 0.0)
		turn = "Arrive at " + dest_name
		turn_way = 2
		return
	var next: Dictionary = route[found + 1]
	if not world.roads.roads.has(next["key"]):
		turn = "Carry on"
		turn_way = 0
		return
	var end := cursor.copy()
	end.idx = float(end.count() - 2) if end.forward else 1.0
	var probe := RoadCursor.new()
	probe.roads = world.roads
	probe.key = next["key"]
	probe.forward = next["forward"]
	probe.idx = 4.0 if probe.forward else float(probe.count()) - 5.0
	var a := end.tangent()
	var b := probe.tangent()
	var angle := rad_to_deg(atan2(a.x * b.z - a.z * b.x, a.dot(b))) # positive is to the right
	var side := "right" if angle > 0.0 else "left"
	turn_way = 1 if angle > 0.0 else -1
	if absf(angle) < 22.0:
		turn = "Straight on"
		turn_way = 0
	elif absf(angle) < 55.0:
		turn = "Bear " + side
	elif absf(angle) < 130.0:
		turn = "Turn " + side
	else:
		turn = "Sharp " + side
