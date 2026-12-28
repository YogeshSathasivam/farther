class_name Rails
extends Node3D
## The railways round the player: tracks, their bridges and tunnels, and the level crossings with their lights,
## bells and barriers. The generator decides where the lines run (native/src/world/world_rails.cpp), RailTimes when
## the trains run, and Trains draws them. Where a train is, and so whether a crossing is shut, follows from the
## clock alone.

const LOOK := 6500.0 # lines this near are known, with their timetables
const AHEAD := 13000.0 # and this near it is worked out where they run
const PIECE := 20 # points of a line in one piece of track, 120 metres
const GROUP := 8 # pieces that are drawn as one further off
const NEAR := 170.0 # sleepers and all
const MIDDLE := 1100.0
const FAR := 4200.0
const GEAR := 900.0 # crossings this near have their posts and barriers
const KEEP := 1.12

# A crossing, in seconds before a train comes and after it has gone.
const LIGHTS := 30.0
const DROP := 25.0
const DROP_TIME := 8.0
const RISE_TIME := 6.0
const AGAIN := 40.0 # it stays shut between two trains that come closer together than this
const ROOM := 9.0 # a train this near to the middle of the road is on the crossing

## An opened line and all that belongs to it.
class Line:
	var key: Vector3i
	var data: Dictionary # as WorldGen.get_rail gives it
	var times: RailTimes
	var path: RailPath
	var box: Rect2
	var points: PackedFloat64Array
	var crossings := {} # id -> Crossing
	var groups: Array = [] # see _make_groups
	var structures := {} # Vector2i(first point, kind) -> node, or null while on its way

## A place where a road goes over the tracks on the level, or under them.
class Crossing:
	var id: Vector4i # the road and which of its crossings
	var line: Vector3i
	var level := true
	var at := 0.0 # metres along the road
	var rail_s := 0.0 # metres along the line
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var tx := 1.0 # the way the line runs
	var tz := 0.0
	var rx := 0.0 # the way the road runs
	var rz := 1.0
	var half_width := 3.0
	var reach := 6.0 # metres along the road from the middle of the crossing to where the tracks end
	var state := 0 # 0 open, 1 closing, 2 shut
	var arm := 0.0 # 0 up, 1 down
	var lights := false
	var checked := -1.0
	var gear: Node3D = null
	var passes: Array = [] # [kind, direction, second of the period when a train comes, when it has gone]

var world: World
var trains: Node3D # Trains
var lines := {} # Vector3i -> Line
var clock := 0.0 # seconds; trains go by it
var _asked := false
var _asked_at := Vector2(INF, INF)
var _roads := {} # road key -> its crossings
var _timer := 0.0
var _kit := BuildingKit.new()
var _lit: StandardMaterial3D
var _named := {} # cell of a station -> the line that put its boards up: two lengths may meet there
var _parts := {} # Vector2i(part, length in centimetres) -> mesh
var _closing := false


func _ready() -> void:
	KitLook.ready_up()
	var hours := float(world.atmosphere.get("time_hours")) if world.atmosphere != null else 12.0
	clock = hours * 300.0
	world.shifted.append(_on_shift)
	trains = load("res://game/world/rail/trains.gd").new()
	trains.name = "Trains"
	trains.set("world", world)
	trains.set("rails", self)
	add_child(trains)


func _exit_tree() -> void:
	_closing = true


func _process(dt: float) -> void:
	clock += dt
	_timer -= dt
	if _timer <= 0.0 or world.sync_loading:
		_timer = 0.3
		refresh()
	trains.call("work", dt)
	_work_crossings(dt)


## Looks what has come within reach and what has left it.
func refresh() -> void:
	var here := Vector2(world.focus_x, world.focus_z)
	if not _asked and here.distance_to(_asked_at) > 1200.0:
		_asked = true
		_asked_at = here
		var known := lines.keys()
		if world.sync_loading:
			_accept(_find(here, known))
		else:
			world.jobs.add(60.0, _find.bind(here, known), _accept)
			# And where the lines further on run, so that no road that is needed soon has to wait for that.
			world.jobs.add(600.0, func() -> int: return world.gen.get_rails_near(here.x - AHEAD, here.y - AHEAD, here.x + AHEAD, here.y + AHEAD).size(), func(_n: int) -> void: pass)
	_watch_roads()
	for key: Vector3i in lines:
		var line: Line = lines[key]
		_draw_track(line, here)
		_build_structures(line, here)
		for id: Vector4i in line.crossings:
			var c: Crossing = line.crossings[id]
			var d := here.distance_to(Vector2(c.x, c.z))
			if c.level and c.gear == null and d < GEAR:
				_put_gear(c)
			elif c.gear != null and d > GEAR * KEEP:
				c.gear.queue_free()
				c.gear = null
		_name_stations(line, here)


## Asks for the lines round a place that the player is about to come to.
func ask(wx: float, wz: float) -> void:
	_asked = true
	_asked_at = Vector2(wx, wz)
	world.jobs.add(-1.5e8, _find.bind(_asked_at, lines.keys()), _accept)


## Whether they are known, and the tracks close by lie there.
func has_near(wx: float, wz: float) -> bool:
	if _asked:
		return false
	var here := Vector2(wx, wz)
	if _asked_at.distance_to(here) > 1200.0:
		ask(wx, wz)
		return false
	refresh()
	for key: Vector3i in lines:
		for g: Dictionary in (lines[key] as Line).groups:
			if _to_box(g["box"], here) > NEAR or g["node"] != null:
				continue
			for p: Dictionary in g["pieces"]:
				if p["node"] == null and _to_box(p["box"], here) < NEAR:
					return false
	return true


# --- Which lines there are ----------------------------------------------------

## Runs on a worker thread.
func _find(here: Vector2, known: Array) -> Dictionary:
	var gen := world.gen
	var found := {}
	var keys: Array = gen.get_rails_near(here.x - LOOK, here.y - LOOK, here.x + LOOK, here.y + LOOK)
	for key: Vector3i in keys:
		if key in known:
			found[key] = null
			continue
		var line := Line.new()
		line.key = key
		line.data = gen.get_rail(key.x, key.y, key.z)
		line.times = RailTimes.new(line.data)
		line.path = gen.make_rail_path(key.x, key.y, key.z)
		line.points = line.data["points"]
		_as_road(line.data)
		line.box = Rect2(line.points[0], line.points[1], 0.0, 0.0)
		for i in range(0, line.points.size(), 2):
			line.box = line.box.expand(Vector2(line.points[i], line.points[i + 1]))
		_make_groups(line)
		found[key] = line
	return found


func _accept(found: Dictionary) -> void:
	_asked = false
	if _closing:
		return
	for key: Vector3i in lines.keys():
		if not found.has(key):
			_forget(lines[key])
			lines.erase(key)
	for key: Vector3i in found:
		if found[key] != null and not lines.has(key):
			lines[key] = found[key]
			_roads.clear() # their crossings with it have not been noted yet
	_timer = 0.0


## What bridges and tunnels ask of a road.
static func _as_road(d: Dictionary) -> void:
	var y: PackedFloat32Array = (d["y"] as PackedFloat32Array).duplicate()
	for i in y.size():
		y[i] -= 0.2 # the top of the stones
	var bank := PackedFloat32Array()
	bank.resize(y.size())
	d["road"] = {"points": d["points"], "y": y, "bank": bank, "half_width": 3.4, "kind": 0, "cls": 1, "bridge": d["bridge"], "tunnel": d["tunnel"], "rail": true}


func _forget(line: Line) -> void:
	for g: Dictionary in line.groups:
		_drop(g)
		for p: Dictionary in g["pieces"]:
			_drop(p)
	for id: Vector2i in line.structures:
		if line.structures[id] != null:
			(line.structures[id] as Node).queue_free()
	for id: Vector4i in line.crossings:
		if (line.crossings[id] as Crossing).gear != null:
			(line.crossings[id] as Crossing).gear.queue_free()
	for at: Dictionary in line.data["calls"]:
		if at.has("boards"):
			(at["boards"] as Node).queue_free()
			_named.erase(at["cell"])


# --- Tracks -------------------------------------------------------------------

func _make_groups(line: Line) -> void:
	var n := line.points.size() / 2
	for a in range(0, n - 1, PIECE * GROUP):
		var b := mini(a + PIECE * GROUP, n - 1)
		var group := _strip(line, a, b)
		group["pieces"] = []
		for c in range(a, b, PIECE):
			(group["pieces"] as Array).append(_strip(line, c, mini(c + PIECE, b)))
		line.groups.append(group)


func _strip(line: Line, a: int, b: int) -> Dictionary:
	var box := Rect2(line.points[a * 2], line.points[a * 2 + 1], 0.0, 0.0)
	for i in range(a, b + 1):
		box = box.expand(Vector2(line.points[i * 2], line.points[i * 2 + 1]))
	return {"a": a, "b": b, "box": box, "node": null, "lod": -1, "asked": -1}


static func _to_box(box: Rect2, p: Vector2) -> float:
	return Vector2(maxf(maxf(box.position.x - p.x, p.x - box.end.x), 0.0), maxf(maxf(box.position.y - p.y, p.y - box.end.y), 0.0)).length()


func _draw_track(line: Line, here: Vector2) -> void:
	if _to_box(line.box, here) > FAR * KEEP:
		return
	for g: Dictionary in line.groups:
		var d := _to_box(g["box"], here)
		var whole := d > MIDDLE * (KEEP if int(g["lod"]) < 0 and _any(g) else 1.0)
		if d > FAR * (KEEP if g["node"] != null else 1.0):
			_drop(g)
			for p: Dictionary in g["pieces"]:
				_drop(p)
			continue
		if whole:
			_want(line, g, 2, d)
			if g["node"] != null:
				for p: Dictionary in g["pieces"]:
					_drop(p)
			continue
		var complete := true
		for p: Dictionary in g["pieces"]:
			var e := _to_box(p["box"], here)
			var fine := e < NEAR * (KEEP if int(p["lod"]) == 0 else 1.0)
			_want(line, p, 0 if fine else 1, e)
			complete = complete and p["node"] != null
		if complete:
			_drop(g)


func _any(g: Dictionary) -> bool:
	for p: Dictionary in g["pieces"]:
		if p["node"] != null:
			return true
	return false


func _want(line: Line, strip: Dictionary, lod: int, d: float) -> void:
	if int(strip["lod"]) == lod or int(strip["asked"]) == lod:
		return
	strip["asked"] = lod
	var over := PackedFloat32Array()
	for id: Vector4i in line.crossings:
		var c: Crossing = line.crossings[id]
		if c.level:
			# How far along the tracks the road lies over them.
			var sine := maxf(absf(c.rx * c.tz - c.rz * c.tx), 0.3)
			var half := (c.half_width + 0.9 + 3.0 * sqrt(1.0 - sine * sine)) / sine
			over.append_array([c.rail_s - half, c.rail_s + half])
	if world.sync_loading or (lod == 0 and d < 40.0):
		_lay(_make(line.data, strip["a"], strip["b"], lod, over), strip, lod)
	else:
		world.jobs.add(d * 0.4, _make.bind(line.data, int(strip["a"]), int(strip["b"]), lod, over), _lay.bind(strip, lod))


func _make(data: Dictionary, a: int, b: int, lod: int, over: PackedFloat32Array) -> Dictionary:
	var pts: PackedFloat64Array = data["points"]
	var out := _kit.build_track(data, a, b, lod, pts[a * 2], pts[a * 2 + 1], over)
	out["ox"] = pts[a * 2]
	out["oz"] = pts[a * 2 + 1]
	if lod == 0 and not (out["faces"] as PackedVector3Array).is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(out["faces"])
		out["shape"] = shape
	return out


func _lay(result: Dictionary, strip: Dictionary, lod: int) -> void:
	if _closing or int(strip["asked"]) != lod:
		return
	var old: Node3D = strip["node"]
	var mi := MeshInstance3D.new()
	mi.mesh = result["solid"]
	mi.material_override = KitLook.solid
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_place(mi, result["ox"], result["oz"])
	if result.has("shape"):
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("surface", 1) # gravel
		var col := CollisionShape3D.new()
		col.shape = result["shape"]
		body.add_child(col)
		mi.add_child(body)
	add_child(mi)
	if old != null:
		old.queue_free()
	else:
		Fades.arrive(mi)
	strip["node"] = mi
	strip["lod"] = lod
	strip["asked"] = -1


func _drop(strip: Dictionary) -> void:
	if strip["node"] != null:
		(strip["node"] as Node).queue_free()
	strip["node"] = null
	strip["lod"] = -1
	strip["asked"] = -1


## Everything here keeps its own place in the world, so that it can be put right when the origin moves.
func _place(node: Node3D, wx: float, wz: float) -> void:
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.set_meta("wx", wx)
	node.set_meta("wz", wz)
	node.position = Vector3(wx - world.origin_x, 0.0, wz - world.origin_z)


func _on_shift(_delta: Vector3) -> void:
	for node in get_children():
		if node.has_meta("wx"):
			(node as Node3D).position = Vector3(float(node.get_meta("wx")) - world.origin_x, 0.0, float(node.get_meta("wz")) - world.origin_z)


# --- Bridges and tunnels ------------------------------------------------------

func _build_structures(line: Line, here: Vector2) -> void:
	if world.bridges == null or world.tunnels == null or _to_box(line.box, here) > Bridges.REACH + 300.0:
		return
	if not line.data.has("runs"):
		var runs: Array = [] # first and last point, kind (0 bridge, 1 tunnel, 2 over a road), stretches to keep free of piers
		for r: Array in Bridges.runs(line.data["road"]):
			runs.append([r[0], r[1], 0])
		for r: Array in Tunnels.runs(line.data["road"]):
			runs.append([r[0], r[1], 1])
		line.data["runs"] = runs
	var all: Array = (line.data["runs"] as Array).duplicate()
	for id: Vector4i in line.crossings:
		var c: Crossing = line.crossings[id]
		if not c.level and not _on_bridge(line, c.rail_s):
			var half := _span(c) * 0.5 + 2.2
			all.append([maxi(int((c.rail_s - half) / 6.0) + 1, 1), mini(int((c.rail_s + half) / 6.0), line.points.size() / 2 - 2), 2])
	var wanted := {}
	for r: Array in all:
		var d := INF
		for i: int in [r[0], (int(r[0]) + int(r[1])) / 2, r[1]]:
			d = minf(d, here.distance_to(Vector2(line.points[i * 2], line.points[i * 2 + 1])))
		var reach := Tunnels.REACH if int(r[2]) == 1 else Bridges.REACH
		var id := Vector2i(r[0], r[2])
		if d < reach * KEEP:
			wanted[id] = true
		if d < reach and not line.structures.has(id):
			line.structures[id] = null
			var road: Dictionary = line.data["road"]
			var work := _raise.bind(road, int(r[0]), int(r[1]), int(r[2]), _roads_under(line, r))
			if world.sync_loading or d < 200.0:
				_stand(work.call(), line, id)
			else:
				world.jobs.add(d * 0.4, work, _stand.bind(line, id))
	for id: Vector2i in line.structures.keys():
		if not wanted.has(id):
			if line.structures[id] != null:
				(line.structures[id] as Node).queue_free()
			line.structures.erase(id)


func _on_bridge(line: Line, s: float) -> bool:
	var b: PackedByteArray = line.data["bridge"]
	var i := clampi(int(s / 6.0), 0, b.size() - 2)
	return b[i] == 1 or b[i + 1] == 1


## Metres of a line that lie over a road under it.
static func _span(c: Crossing) -> float:
	var sine := maxf(absf(c.rx * c.tz - c.rz * c.tx), 0.3)
	return 2.0 * (c.half_width + 1.9 + 5.4 * sqrt(1.0 - sine * sine)) / sine


## Where roads pass under a bridge: [from, to] in metres along it, by turns, and how low the ground is there.
func _roads_under(line: Line, r: Array) -> Dictionary:
	var out := {"free": PackedFloat32Array(), "low": INF}
	for id: Vector4i in line.crossings:
		var c: Crossing = line.crossings[id]
		if c.level or c.rail_s < int(r[0]) * 6.0 - 12.0 or c.rail_s > int(r[1]) * 6.0 + 12.0:
			continue
		var mid := c.rail_s - (int(r[0]) - 1.2) * 6.0
		(out["free"] as PackedFloat32Array).append_array([mid - _span(c) * 0.5, mid + _span(c) * 0.5])
		out["low"] = minf(out["low"], c.y - 8.0)
	return out


## Runs on a worker thread.
func _raise(road: Dictionary, a: int, b: int, kind: int, under: Dictionary) -> Dictionary:
	var d := road.duplicate()
	d.merge(under, true)
	if kind == 1:
		d["half_width"] = 5.0
		return (world.tunnels as Tunnels).call("_work", d, a, b)
	if kind == 2 or not (under["free"] as PackedFloat32Array).is_empty():
		d["cls"] = 0
	return (world.bridges as Bridges).call("_work", d, a, b)


func _stand(result: Dictionary, line: Line, id: Vector2i) -> void:
	if _closing or lines.get(line.key) != line or not line.structures.has(id) or line.structures[id] != null:
		return
	var node := MeshInstance3D.new()
	node.mesh = result["mesh"]
	node.material_override = (world.bridges if id.y != 1 else world.tunnels).get("_material")
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	_place(node, result["ox"], result["oz"])
	var shapes: Array = result["shapes"] if result.has("shapes") else [result["shape"]]
	for k in shapes.size():
		var body := StaticBody3D.new()
		body.collision_layer = 1 if k == 0 else 4
		body.collision_mask = 0
		body.set_meta("surface", 0)
		var col := CollisionShape3D.new()
		col.shape = shapes[k]
		body.add_child(col)
		node.add_child(body)
	add_child(node)
	Fades.arrive(node)
	line.structures[id] = node


# --- The names of stations ------------------------------------------------------

func _name_stations(line: Line, here: Vector2) -> void:
	for call: Dictionary in line.data["calls"]:
		if not call["station"]:
			continue
		var d := here.distance_to(Vector2(call["x"], call["z"]))
		if call.has("boards"):
			if d > 420.0:
				(call["boards"] as Node).queue_free()
				call.erase("boards")
				_named.erase(call["cell"])
		elif d < 380.0 and not _named.has(call["cell"]):
			_named[call["cell"]] = line.key
			call["boards"] = _boards(call, line)
		if call.has("boards") and clock >= float(call.get("told", 0.0)):
			call["told"] = clock + 2.0
			_tell(call, line)


## What the screens on the platforms say: how long until the next passenger train.
func _tell(call: Dictionary, line: Line) -> void:
	for screen: Array in call["screens"]:
		var dir: int = screen[1]
		var phase := RailTimes.phase(RailTimes.PASSENGER, clock)
		var due := line.times.when(RailTimes.PASSENGER, dir, call["s"])
		if due == INF:
			due = 0.0
		due += float(trains.call("late", line.key, RailTimes.PASSENGER, dir, int(phase.x)))
		var wait := due - phase.y
		if wait < -RailTimes.CALL:
			wait += RailTimes.PERIOD
		var words := "Train at platform" if wait <= 0.0 else ("Train arriving" if wait < 45.0 else "Next train %d min" % ceili(wait / 60.0))
		var label: Label3D = screen[0]
		if label.text != words:
			label.text = words


## Two boards on each platform, with the name on both sides, and the words on its screens.
func _boards(call: Dictionary, line: Line) -> Node3D:
	var root := Node3D.new()
	_place(root, call["x"], call["z"])
	root.position.y = float(call["y"]) + 0.76
	add_child(root)
	var along := Vector3(call["tx"], 0.0, call["tz"])
	var words := Places.place_name(world.gen.get_seed(), call["cell"], 0)
	if not _parts.has(Vector2i(100, 0)):
		var st := SurfaceTool.new()
		for box: Array in [[Vector3(2.9, 0.62, 0.05), Vector3(0.0, 1.95, 0.0)], [Vector3(0.07, 1.7, 0.07), Vector3(-1.2, 0.85, -0.05)], [Vector3(0.07, 1.7, 0.07), Vector3(1.2, 0.85, -0.05)]]:
			var part := BoxMesh.new()
			part.size = box[0]
			st.append_from(part, 0, Transform3D(Basis.IDENTITY, box[1]))
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color(0.03, 0.09, 0.2)
		paint.roughness = 0.4
		var made := st.commit()
		made.surface_set_material(0, paint)
		_parts[Vector2i(100, 0)] = made
	var screens: Array = []
	for side: float in [-1.0, 1.0]:
		var out := Vector3(-along.z, 0.0, along.x) * side
		var up_line := line.path.pose(call["s"], 1, 2.0, world.origin_x, world.origin_z).origin
		var dir := 1 if (up_line - world.to_local_pos(call["x"], 0.0, call["z"])).dot(out) > 0.0 else -1
		for u: float in [-26.0, 26.0]: # where build_platforms in kit_rail.cpp puts them up
			var words_there := _words("", 0.0016, 760.0, Color(0.02, 0.05, 0.12))
			words_there.transform = Transform3D(Basis.looking_at(out, Vector3.UP), out * 7.35 + along * u + Vector3.UP * 2.61)
			Fades.far(words_there, 70.0)
			root.add_child(words_there)
			screens.append([words_there, dir])
		var tickets := _words("Tickets", 0.0016, 560.0, Color(0.95, 0.95, 0.92)) # on the machine
		tickets.transform = Transform3D(Basis.looking_at(out, Vector3.UP), out * 7.38 + Vector3.UP.cross(out) * -27.5 + Vector3.UP * 1.5)
		Fades.far(tickets, 40.0)
		root.add_child(tickets)
		for u: float in [-31.0, 31.0]:
			var board := MeshInstance3D.new()
			board.mesh = _parts[Vector2i(100, 0)]
			board.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			board.transform = Transform3D(Basis.looking_at(out, Vector3.UP), out * 7.6 + along * u)
			Fades.far(board, 320.0)
			root.add_child(board)
			for back: float in [0.0, PI]:
				var label := _words(words, 0.0036, 760.0, Color(0.95, 0.95, 0.92))
				label.transform = Transform3D(Basis(Vector3.UP, back), Vector3(0.0, 1.95, 0.0) + Basis(Vector3.UP, back).z * 0.03)
				Fades.far(label, 160.0)
				board.add_child(label)
	call["screens"] = screens
	return root


func _words(text: String, size: float, width: float, ink: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = size
	label.width = width
	label.modulate = ink
	label.outline_size = 0
	label.shaded = true
	label.double_sided = false
	return label


# --- Crossings ----------------------------------------------------------------

## Notes where the roads that have been loaded get across a line.
func _watch_roads() -> void:
	for key: Vector3i in _roads.keys():
		if not world.roads.roads.has(key):
			for c: Crossing in _roads[key]:
				if lines.has(c.line):
					(lines[c.line] as Line).crossings.erase(c.id)
				if c.gear != null:
					c.gear.queue_free()
			_roads.erase(key)
	for key: Vector3i in world.roads.roads:
		if _roads.has(key):
			continue
		var list: Array = []
		var d := world.roads.get_data(key)
		for q: Dictionary in d.get("rail_crosses", []):
			if int(q["kind"]) == 1 or not lines.has(q["rail"]):
				continue
			var line: Line = lines[q["rail"]]
			var id := Vector4i(key.x, key.y, key.z, list.size())
			if line.crossings.has(id):
				list.append(line.crossings[id])
				continue
			var c := Crossing.new()
			c.id = id
			c.line = q["rail"]
			c.level = int(q["kind"]) == 0
			c.at = q["at"]
			c.rail_s = q["rail_s"]
			c.x = q["x"]
			c.y = q["y"]
			c.z = q["z"]
			c.tx = q["tx"]
			c.tz = q["tz"]
			c.half_width = d["half_width"]
			var spot := _along(d["points"], c.at)
			c.rx = spot.x
			c.rz = spot.y
			var sine := maxf(absf(c.rx * c.tz - c.rz * c.tx), 0.4)
			c.reach = (3.6 + c.half_width * sqrt(1.0 - sine * sine)) / sine
			line.crossings[id] = c
			list.append(c)
		_roads[key] = list


## The way a road runs at a place along it.
static func _along(pts: PackedFloat64Array, at: float) -> Vector2:
	var gone := 0.0
	for i in range(2, pts.size(), 2):
		var step := Vector2(pts[i] - pts[i - 2], pts[i + 1] - pts[i - 1])
		gone += step.length()
		if gone >= at:
			return step.normalized()
	return Vector2(1.0, 0.0)


## Seconds until the next train is on a crossing (0 while one is, INF when none comes within `ahead` seconds) and
## seconds since the last one left it (INF when that is longer ago than `back`).
func next_train(c: Crossing, ahead: float = 60.0, back: float = 20.0) -> Vector2:
	var line: Line = lines.get(c.line)
	var out := Vector2(INF, INF)
	if line == null:
		return out
	if c.passes.is_empty():
		_know_passes(c, line)
	for pass_: Array in c.passes:
		var phase := RailTimes.phase(pass_[0], clock)
		for turn: int in [-1, 0, 1]:
			var late := float(trains.call("late", c.line, pass_[0], pass_[1], int(phase.x) + turn))
			var now := phase.y - turn * RailTimes.PERIOD - late
			if now < float(pass_[2]):
				if float(pass_[2]) - now < ahead:
					out.x = minf(out.x, float(pass_[2]) - now)
			elif now <= float(pass_[3]):
				out.x = 0.0
			elif now - float(pass_[3]) < back:
				out.y = minf(out.y, now - float(pass_[3]))
	return out


## The level crossings beside a station within reach of a place, where people may stand and wait.
func gates_near(here: Vector2, reach: float) -> Array[Crossing]:
	var out: Array[Crossing] = []
	for key: Vector3i in lines:
		var line: Line = lines[key]
		for id: Vector4i in line.crossings:
			var c: Crossing = line.crossings[id]
			if not c.level or c.gear == null or here.distance_to(Vector2(c.x, c.z)) > reach:
				continue
			for call: Dictionary in line.data["calls"]:
				if call["station"] and absf(float(call["s"]) - c.rail_s) < 260.0:
					out.append(c)
					break
	return out


## When in each period a train is on a crossing.
func _know_passes(c: Crossing, line: Line) -> void:
	for kind in 2:
		var half := 46.0 if kind == RailTimes.PASSENGER else float(trains.get("freight_half"))
		for dir: int in [1, -1]:
			# When the middle of a train is at the crossing, and how long its ends are off.
			var mid := line.times.when(kind, dir, c.rail_s)
			if mid == INF:
				mid = 0.0 if (c.rail_s < line.times.from) == (dir > 0) else RailTimes.PERIOD
			var reach := half + ROOM
			var enter := line.times.when(kind, dir, clampf(c.rail_s - dir * reach, line.times.from, line.times.to))
			var leave := line.times.when(kind, dir, clampf(c.rail_s + dir * reach, line.times.from, line.times.to))
			var pace := maxf(line.times.speed[Vector2i(kind, dir)], 8.0)
			if absf(c.rail_s - dir * reach - clampf(c.rail_s - dir * reach, line.times.from, line.times.to)) > 1.0:
				enter = minf(enter, mid - reach / pace)
			if absf(c.rail_s + dir * reach - clampf(c.rail_s + dir * reach, line.times.from, line.times.to)) > 1.0:
				leave = maxf(leave, mid + reach / pace)
			c.passes.append([kind, dir, enter, leave])


func _work_crossings(dt: float) -> void:
	for key: Vector3i in lines:
		var line: Line = lines[key]
		for id: Vector4i in line.crossings:
			var c: Crossing = line.crossings[id]
			if not c.level:
				continue
			c.checked -= dt
			if c.checked <= 0.0:
				# Often while it moves, now and then while nothing comes.
				_judge(c)
				var idle := c.arm <= 0.0 and not c.lights
				c.checked = 0.5 if idle else (0.0 if c.gear != null else 0.2)
			if c.gear != null:
				_move_gear(c)


## Whether a crossing is open, from the clock alone: the same whoever asks and whenever it was last looked at.
func _judge(c: Crossing) -> void:
	var t := next_train(c)
	var arm := 0.0
	if t.x < DROP:
		arm = clampf((DROP - t.x) / DROP_TIME, 0.0, 1.0)
	c.lights = t.x < LIGHTS
	var rising := false
	if t.y < INF:
		if t.y + t.x < AGAIN:
			arm = 1.0 # the next one is nearly here
			c.lights = true
		elif 1.0 - t.y / RISE_TIME > arm:
			arm = 1.0 - t.y / RISE_TIME
			rising = true
	c.arm = arm
	if arm > (0.45 if rising else 0.12):
		c.state = 2
	else:
		c.state = 1 if c.lights else 0


## For whoever drives: the next level crossing ahead of a RoadCursor, within reach metres on its road or the one
## after. Empty when there is none, or that road is not there. Else [metres to where the tracks begin, metres to
## where they end, state], both along the road from the cursor's own place. state: 0 open, 1 closing (red lights),
## 2 shut. The first number is where to stand; below zero one is on the tracks and must drive on.
func crossing_ahead(cursor: RoadCursor, reach: float) -> Array:
	if lines.is_empty() or not cursor.valid():
		return []
	var here := cursor.along()
	var found := _on_road(cursor.key, cursor.forward, here, reach)
	if not found.is_empty():
		return found
	var left := cursor.to_junction()
	if left > reach:
		return []
	var next := cursor.copy()
	next.choices = cursor.choices.duplicate() # looking ahead decides nothing
	if not next.advance(left + 0.5) or next.key == cursor.key or not next.valid():
		return []
	found = _on_road(next.key, next.forward, next.along(), reach - left)
	if not found.is_empty():
		found[0] += left + 0.5
		found[1] += left + 0.5
	return found


const STAND := 4.2 # metres from the tracks to the line where one waits, behind the barrier

func _on_road(key: Vector3i, forward: bool, here: float, reach: float) -> Array:
	var best: Array = []
	for c: Crossing in _roads.get(key, []):
		if not c.level:
			continue
		var mid := c.at - here if forward else here - c.at
		var to_line := mid - c.reach - STAND
		var to_clear := mid + c.reach + 0.5
		if to_clear < 0.0 or to_line > reach:
			continue
		if best.is_empty() or to_line < float(best[0]):
			best = [to_line, to_clear, c.state]
	return best


# --- What stands at a crossing ------------------------------------------------

func _part(part: int, length: float) -> ArrayMesh:
	var key := Vector2i(part, roundi(length * 4.0))
	if not _parts.has(key):
		_parts[key] = _kit.build_crossing_part(part, length)["solid"]
	return _parts[key]


## A post with its barrier on each side of the tracks, on the driver's own side of the road. On a narrow road the
## arm closes all of it.
func _put_gear(c: Crossing) -> void:
	var root := Node3D.new()
	_place(root, c.x, c.z)
	root.position.y = c.y
	var road := Vector3(c.rx, 0.0, c.rz)
	var narrow := c.half_width < 3.2
	var arms: Array = []
	var lamps: Array = []
	for way: float in [1.0, -1.0]:
		# Where the traffic that goes `way` along the road must stop.
		var go := road * way
		var right := Vector3(-go.z, 0.0, go.x) * RoadCursor.side
		var off := c.half_width + 1.0
		# On a slant the post on the near side stands further back.
		var rail := Vector3(c.tx, 0.0, c.tz)
		var normal := Vector3(-rail.z, 0.0, rail.x)
		if normal.dot(go) < 0.0:
			normal = -normal
		var want := 4.6 # metres from the middle of the line, square to it
		var back := (want + right.dot(normal) * off) / maxf(go.dot(normal), 0.3)
		back = maxf(back, (want - right.dot(normal) * 0.4) / maxf(go.dot(normal), 0.3))
		var post := Node3D.new()
		post.transform = Transform3D(Basis(Vector3.UP.cross(-go), Vector3.UP, -go), right * off - go * back)
		root.add_child(post)
		_show_part(post, _part(0, 1.0), true)
		for k in 2:
			var lamp := _show_part(post, _part(2 + k, 1.0), false)
			lamp.visible = false
			lamp.material_override = _red()
			lamps.append(lamp)
		var length := (c.half_width * 2.0 + 0.6) if narrow else c.half_width + 0.5
		var hinge := Node3D.new()
		hinge.position = Vector3(0.0, 0.98, -0.02)
		# The arm reaches over the road: to the left of whoever comes, when posts stand on the right.
		if post.transform.basis.x.dot(right) > 0.0:
			hinge.rotation.y = PI
		post.add_child(hinge)
		var arm := Node3D.new()
		hinge.add_child(arm)
		_show_part(arm, _part(1, length), true)
		var tips := _show_part(arm, _part(4, length), false)
		tips.visible = false
		tips.material_override = _red()
		arms.append([arm, tips, _barrier_body(arm, length)])
	c.gear = root
	root.set_meta("arms", arms)
	root.set_meta("lamps", lamps)
	root.set_meta("shown", -1.0)
	var bell := AudioStreamPlayer3D.new()
	bell.name = "Bell"
	bell.position = Vector3(0.0, 3.2, 0.0)
	bell.unit_size = 9.0
	bell.max_distance = 260.0
	bell.bus = "Traffic" if AudioServer.get_bus_index("Traffic") >= 0 else "Master"
	root.add_child(bell)
	add_child(root)
	_judge(c)
	_move_gear(c)


func _show_part(parent: Node3D, mesh: ArrayMesh, shadow: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = KitLook.solid
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	Fades.far(mi, GEAR * 0.95)
	parent.add_child(mi)
	return mi


## Lit lamps are bright by day too, unlike those of houses and streets.
func _red() -> StandardMaterial3D:
	if _lit == null:
		_lit = StandardMaterial3D.new()
		_lit.albedo_color = Color(0.5, 0.0, 0.0)
		_lit.emission_enabled = true
		_lit.emission = Color(1.0, 0.02, 0.01)
		_lit.emission_energy_multiplier = 2.6
	return _lit


## The arm of a barrier stops a car, but only while it is down.
func _barrier_body(arm: Node3D, length: float) -> CollisionShape3D:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	body.collision_layer = TownPieces.SOLID_LAYER
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(length, 0.3, 0.1)
	col.shape = box
	col.position = Vector3(length * 0.5, 0.0, 0.0)
	body.add_child(col)
	arm.add_child(body)
	return col


## Whether any part of the player's vehicle or of a trailer is between the barriers, or below one that comes down.
func _between(c: Crossing) -> bool:
	if world.player == null or not is_instance_valid(world.player):
		return false
	var frame := Transform3D(Basis(Vector3(-c.tz, 0.0, c.tx), Vector3.UP, Vector3(-c.tx, 0.0, -c.tz)), c.gear.position)
	for unit: Array in trains.call("_units"):
		for p: WheeledBody in unit:
			if p.global_position.distance_squared_to(frame.origin) < 900.0 and Shunt.inside(Shunt.corners(p, frame), 4.5).x < INF:
				return true
	return false


func _move_gear(c: Crossing) -> void:
	var gear := c.gear
	# Whoever is caught between the barriers can always drive out through them.
	var here := Vector2(world.focus_x, world.focus_z)
	var away := here.distance_to(Vector2(c.x, c.z))
	var caught: bool = (c.arm > 0.0 and _between(c)) or (away < 40.0 and trains.call("struck_lately")) # or a train has just pushed them against one
	if caught != bool(gear.get_meta("caught", false)):
		gear.set_meta("caught", caught)
		gear.set_meta("shown", -1.0)
	if c.arm != float(gear.get_meta("shown")):
		gear.set_meta("shown", c.arm)
		# Gently away and gently home.
		var u := smoothstep(0.0, 1.0, c.arm)
		for a: Array in gear.get_meta("arms"):
			(a[0] as Node3D).rotation.z = lerpf(deg_to_rad(84.0), 0.0, u)
			(a[2] as CollisionShape3D).disabled = u < 0.8 or caught
	var blink := c.lights and fposmod(clock, 1.0) < 0.5
	var lamps: Array = gear.get_meta("lamps")
	for i in lamps.size():
		(lamps[i] as Node3D).visible = c.lights and (blink == (i % 2 == 0))
	for a: Array in gear.get_meta("arms"):
		(a[1] as Node3D).visible = c.lights and c.arm > 0.05
	trains.call("ring", gear.get_node("Bell"), c.lights and c.arm < 1.0)
