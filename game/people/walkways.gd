class_name Walkways
extends RefCounted
## Where people can walk: the pavements of the streets near the player, joined at corners and crossings into one net.
## Everything is in world coordinates. A way is a line from one join to another; from a join, others lead on.
## The lines follow the same rules as the kerbs and zebra crossings in native/src/world/world_streets.cpp.

enum Kind { STREET, LINK, CORNER, CROSSING }

const LOAD := 340.0
const DROP := 440.0
const KERB := 0.12
const ACROSS := 2.5 # metres from the mouth of a street to the middle of its crossing
const LOOK := 4.0 # metres of pavement searched at once
const GRID := 0.32
const LIVELY := [0.15, 0.3, 1.1, 1.7, 1.2, 0.8, 0.35, 0.25, 0.1] # how many are about, by district


class Way:
	var id := 0
	var kind := Kind.STREET
	var points := PackedFloat64Array() # x, y, z
	var length := 0.0
	var from: Array = [] # joins at its two ends
	var to: Array = []
	var room_left := 0.25 # how far people may stray from the line, walking from start to end
	var room_right := 0.25
	var kerb_right := true # on which side the road lies
	var lively := 1.0
	var district := 2
	var node := Vector3i.ZERO # the junction, for corners and crossings
	var road := Vector3i.ZERO # the road beside it, or the one that is crossed
	var starts := true # for crossings: whether the road starts at the junction
	var mid := Vector2.ZERO
	var looked := 0 # how often it was searched for things that stand on it
	var look_at := 0 # how far the search has come, in pieces of LOOK metres
	var posts := PackedFloat64Array()


var world: World
var ways := {} # id -> Way
var joins := {} # join -> [[way id, true when the way starts here], ...]
var version := 0 # goes up whenever a way comes or goes
var _pieces := {} # what was built -> [way ids], or null while it is being made
var _next := 1
var _mids := {} # road key -> [middle, half its length], or null for one without pavements


var _queue: Array[Way] = []
var _part := 0
var _again := 0
var _gone := PackedInt32Array() # ways whose posts can be forgotten
var _box := BoxShape3D.new()
var _ball := SphereShape3D.new()
var _ask := PhysicsShapeQueryParameters3D.new()


func _init(w: World) -> void:
	world = w
	_ball.radius = GRID * 0.6
	_ask.collision_mask = 1


## Looks which streets and junctions have come near or gone. Call now and then.
func update(px: float, pz: float, all: bool = true) -> void:
	var here := Vector2(px, pz)
	_part = (_part + 1) % 3
	if all or _part == 0:
		_find_streets(here)
	if all or _part == 1:
		_find_corners(here)
	if all or _part == 2:
		_forget(here)


func _find_streets(here: Vector2) -> void:
	for key: Vector3i in world.roads.roads:
		if not _mids.has(key):
			var d: Dictionary = world.roads.get_data(key)
			var pts: PackedFloat64Array = d.get("points", PackedFloat64Array())
			if not d.get("in_town", false) or float(d.get("pave", 0.0)) < 1.2 or pts.size() < 4:
				_mids[key] = null
			else:
				var m := pts.size() / 4 * 2
				_mids[key] = [Vector2(pts[m], pts[m + 1]), float(d["length"]) * 0.5]
		if _mids[key] == null or _pieces.has(["street", key]):
			continue
		var dist := here.distance_to(_mids[key][0]) - float(_mids[key][1])
		if dist < LOAD:
			_pieces[["street", key]] = null
			world.jobs.add(maxf(dist, 0.0) + 300.0, _street.bind(world.roads.get_data(key), key), _accept.bind(["street", key]))


func _find_corners(here: Vector2) -> void:
	for id: Vector3i in world.roads.nodes:
		var info: Dictionary = world.roads.nodes[id]
		var dist := here.distance_to(Vector2(float(info["x"]), float(info["z"])))
		if dist > LOAD or _pieces.has(["node", id]):
			continue
		var arms: Array = []
		for arm: Array in world.roads.roads_at(id):
			arms.append([world.roads.get_data(arm[0]), arm[1], arm[0]])
		if arms.size() < (info["arms"] as Array).size() or arms.is_empty():
			continue
		_pieces[["node", id]] = null
		world.jobs.add(dist + 300.0, _corner_ways.bind(info, arms), _accept.bind(["node", id]))


func _forget(here: Vector2) -> void:
	for piece: Array in _pieces.keys():
		if _pieces[piece] == null:
			continue
		var gone := false
		if piece[0] == "street":
			gone = not world.roads.roads.has(piece[1]) or here.distance_to(_mids[piece[1]][0]) - float(_mids[piece[1]][1]) > DROP
		else:
			var info: Dictionary = world.roads.nodes.get(piece[1], {})
			gone = info.is_empty() or here.distance_to(Vector2(float(info["x"]), float(info["z"]))) > DROP
		if gone:
			for id: int in _pieces[piece]:
				_remove(id)
			_pieces.erase(piece)
	if _mids.size() > 6000:
		for key: Vector3i in _mids.keys():
			if not world.roads.roads.has(key):
				_mids.erase(key)


func _accept(found: Array, piece: Array) -> void:
	if not _pieces.has(piece):
		return
	var ids: Array[int] = []
	for w: Way in found:
		if w.kind == Kind.STREET:
			_keep_off_roads(w)
		w.id = _next
		_next += 1
		ways[w.id] = w
		ids.append(w.id)
		for e: Array in [[w.from, true], [w.to, false]]:
			if not (e[0] as Array).is_empty():
				if not joins.has(e[0]):
					joins[e[0]] = []
				(joins[e[0]] as Array).append([w.id, e[1]])
	_pieces[piece] = ids
	version += 1


## Where two streets meet at a narrow angle, the pavement between them runs out before the junction: it ends there.
func _keep_off_roads(w: Way) -> void:
	for end in 2:
		var cut := 0.0
		while cut < w.length * 0.4:
			var s := spot(w, cut if end == 0 else w.length - cut)
			var g: PackedFloat32Array = world.gen.surface_at(s[0], s[2])
			if g[1] < 0.0 or g[4] > 1e5 or g[10] >= 0.0 or g[3] <= g[4]:
				break
			cut += 1.0
		if cut <= 0.0:
			continue
		var from := cut if end == 0 else 0.0
		var to := w.length if end == 0 else w.length - cut
		var line := spot(w, from).slice(0, 3)
		var gone := 0.0
		for i in range(1, w.points.size() / 3 - 1):
			gone += Vector2(w.points[i * 3] - w.points[i * 3 - 3], w.points[i * 3 + 2] - w.points[i * 3 - 1]).length()
			if gone > from + 0.1 and gone < to - 0.1:
				line.append_array(w.points.slice(i * 3, i * 3 + 3))
		line.append_array(spot(w, to).slice(0, 3))
		w.points = line
		_finish(w)


func _remove(id: int) -> void:
	var w: Way = ways[id]
	ways.erase(id)
	_gone.append(id)
	version += 1
	for join: Array in [w.from, w.to]:
		if joins.has(join):
			joins[join] = (joins[join] as Array).filter(func(e: Array) -> bool: return e[0] != id)
			if (joins[join] as Array).is_empty():
				joins.erase(join)


static func _finish(w: Way) -> Way:
	var p := w.points
	var n := p.size() / 3
	w.length = 0.0
	for i in n - 1:
		w.length += Vector2(p[i * 3 + 3] - p[i * 3], p[i * 3 + 5] - p[i * 3 + 2]).length()
	var m := spot(w, w.length * 0.5)
	w.mid = Vector2(m[0], m[2])
	return w


## Where on a pavement people walk: metres from the kerb to the line, and the room beside it. Lamps and trees stand
## near the kerb, walls and fences begin at the back.
static func _track(pave: float) -> Vector2:
	var near := 1.15 if pave > 2.4 else minf(0.8, pave * 0.5)
	var far := maxf(pave - 0.32, near)
	return Vector2((near + far) * 0.5, (far - near) * 0.5)


## How far from its end a road gives way to its junction, as in WorldGen::mouth_at.
static func _mouth(d: Dictionary, start: bool, info: Dictionary = {}) -> float:
	var m := float(d["a_radius"] if start else d["b_radius"])
	if info.get("dead_end", false):
		var half := float(d["half_width"]) + float(d["park"])
		m = sqrt(maxf(m * m - half * half, 4.0))
	return minf(m, float(d["length"]) * 0.45)


## The middle of a road at point f (a fraction means between two): x, y, z, its direction x and z, and its bank.
static func _road_at(d: Dictionary, f: float) -> PackedFloat64Array:
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	var banks: PackedFloat32Array = d["bank"]
	var n := pts.size() / 2
	f = clampf(f, 0.0, n - 1.001)
	var i := int(f)
	var t := f - i
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 2, n - 1)
	var dir := Vector2(pts[i1 * 2] - pts[i0 * 2], pts[i1 * 2 + 1] - pts[i0 * 2 + 1]).normalized()
	return PackedFloat64Array([lerpf(pts[i * 2], pts[i * 2 + 2], t), lerpf(ys[i], ys[i + 1], t), lerpf(pts[i * 2 + 1], pts[i * 2 + 3], t), dir.x, dir.y, lerpf(banks[i], banks[i + 1], t)])


## A point beside a road: metres from its start, metres to the right. x, y, z and the direction of the road.
static func _beside(d: Dictionary, along: float, lat: float, up: float) -> PackedFloat64Array:
	var n := (d["points"] as PackedFloat64Array).size() / 2
	var r := _road_at(d, along / float(d["length"]) * (n - 1))
	return PackedFloat64Array([r[0] - r[4] * lat, r[1] + r[5] * lat + up, r[2] + r[3] * lat, r[3], r[4]])


## Whether nothing is still being worked out.
func settled() -> bool:
	return not _pieces.values().has(null)


## Searches the pavements near the player for what stands on them (lamps, benches, shelters, bollards), so that people
## go round it. Takes at most so many microseconds; call every frame.
func search(sim: PeopleSim, here: Vector2, most: int) -> void:
	var from := Time.get_ticks_usec()
	for id in _gone:
		sim.drop_posts(id)
	_gone.clear()
	if _queue.is_empty():
		if Time.get_ticks_msec() < _again:
			return
		_again = Time.get_ticks_msec() + 700
		for id: int in ways:
			var w: Way = ways[id]
			if w.kind == Kind.CROSSING or w.looked >= 2:
				continue
			# Once when it comes near, and again close by, when everything there has surely been built.
			var d := w.mid.distance_to(here) - w.length * 0.5
			if d < (210.0 if w.looked == 0 else 80.0):
				_queue.append(w)
	var space := world.get_world_3d().direct_space_state
	while not _queue.is_empty() and Time.get_ticks_usec() - from < most:
		var w: Way = _queue[-1]
		if not ways.has(w.id) or w.look_at * LOOK >= w.length:
			_queue.pop_back()
			if ways.has(w.id):
				w.looked += 1
				w.look_at = 0
				sim.drop_posts(w.id)
				sim.add_posts(w.id, w.posts)
				w.posts = PackedFloat64Array()
			continue
		_search_piece(space, w, w.look_at * LOOK)
		w.look_at += 1


func _search_piece(space: PhysicsDirectSpaceState3D, w: Way, from: float) -> void:
	var a := spot(w, from)
	var b := spot(w, minf(from + LOOK, w.length))
	var pa := world.to_local_pos(a[0], a[1], a[2])
	var pb := world.to_local_pos(b[0], b[1], b[2])
	var l := pa.distance_to(pb)
	if l < 0.05:
		return
	var way := (pb - pa) / l
	var right := way.cross(Vector3.UP).normalized()
	var wide := w.room_left + w.room_right + 0.9
	var side := (w.room_right - w.room_left) * 0.5
	_box.size = Vector3(wide, 1.1, l + 0.3)
	_ask.shape = _box
	_ask.transform = Transform3D(Basis(right, right.cross(way), -way), (pa + pb) * 0.5 + right * side + Vector3.UP * 0.95)
	if space.intersect_shape(_ask, 1).is_empty():
		return
	_ask.shape = _ball
	var across := ceili(wide / GRID)
	for i in ceili(l / GRID) + 1:
		var along := minf(i * GRID, l)
		var s := spot(w, from + along)
		var p := world.to_local_pos(s[0], s[1], s[2])
		var r := Vector3(-s[4], 0.0, s[3])
		for k in across + 1:
			var u := side - wide * 0.5 + wide * k / across
			_ask.transform = Transform3D(Basis.IDENTITY, p + r * u + Vector3.UP * 0.8)
			if not space.intersect_shape(_ask, 1).is_empty():
				w.posts.append_array(PackedFloat64Array([s[0] + r.x * u, s[2] + r.z * u, GRID * 0.55]))


## From where to where the pavements of a street count as its own: the crossings and corners take over there.
static func _ends(d: Dictionary) -> Vector2:
	var length := float(d["length"])
	var from := _mouth(d, true) + ACROSS
	var to := length - _mouth(d, false) - ACROSS
	if to - from < 1.0:
		var m := (from + to) * 0.5
		return Vector2(m - 0.5, m + 0.5)
	return Vector2(from, to)


## The two pavements of one street, from crossing to crossing.
static func _street(d: Dictionary, key: Vector3i) -> Array:
	var out: Array = []
	var ends := _ends(d)
	var from := ends.x
	var to := ends.y
	var track := _track(float(d["pave"]))
	var edge := float(d["half_width"]) + float(d["park"])
	var steps := maxi(1, ceili((to - from) / 5.0))
	for side: float in [-1.0, 1.0]:
		var w := Way.new()
		for i in steps + 1:
			w.points.append_array(_beside(d, lerpf(from, to, float(i) / steps), side * (edge + track.x), KERB).slice(0, 3))
		w.district = int(d["district"])
		w.lively = LIVELY[clampi(w.district, 0, LIVELY.size() - 1)]
		w.road = key
		w.kerb_right = side < 0.0
		w.room_left = track.y
		w.room_right = track.y
		w.from = ["mouth", key, true, side]
		w.to = ["mouth", key, false, side]
		out.append(_finish(w))
	return out


## Whether a street has a zebra crossing at one end; the rule by which it is painted.
static func _zebra(d: Dictionary, key: Vector3i, start: bool, info: Dictionary, arms: int) -> bool:
	if float(d["pave"]) <= 1.5 or arms < 3 or float(d["length"]) - _mouth(d, true) - _mouth(d, false) < 26.0:
		return false
	var control := int(info["control"])
	var centre := int(d["district"]) >= 2 and int(d["district"]) <= 5
	return control == 2 or control == 3 and centre or centre and (key.z * 7 + (0 if start else 1)) % 5 < 2


## Corners between neighbouring streets round a junction, and the crossings over each.
static func _corner_ways(info: Dictionary, arms: Array) -> Array:
	var out: Array = []
	var node: Vector3i = info["id"]
	var list: Array[Dictionary] = []
	for arm: Array in arms:
		var d: Dictionary = arm[0]
		var starts: bool = arm[1]
		var m := _mouth(d, starts, info)
		var half := float(d["half_width"]) + (float(d["park"]) if d["in_town"] else 0.0)
		var at := m if starts else float(d["length"]) - m
		var c := _beside(d, at, 0.0, 0.0)
		var way := 1.0 if starts else -1.0
		list.append({"d": d, "key": arm[2], "starts": starts, "x": c[0], "z": c[2], "y": c[1], "ax": c[3] * way, "az": c[4] * way, "half": half,
			"pave": float(d["pave"]) if d["in_town"] else 0.0, "at": at, "way": way, "join": _ends(d).x if starts else _ends(d).y, "angle": atan2(c[2] - float(info["z"]), c[0] - float(info["x"]))})
	list.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return float(p["angle"]) < float(q["angle"]))
	var round_ := int(info["control"]) == 3 and float(info["ring"]) > 0.0
	for e in list:
		e["line"] = _reach_of(e["d"], e["starts"])
	for k in list.size():
		var a := list[k]
		var b := list[(k + 1) % list.size()]
		if float(a["pave"]) < 1.2:
			continue
		var side_a := float(a["way"]) # to the right of the way out, seen along the road
		var ta := _track(float(a["pave"]))
		if _zebra(a["d"], a["key"], a["starts"], info, (info["arms"] as Array).size()):
			var line := PackedFloat64Array()
			var at := float(a["join"])
			var reach := float(a["half"]) + ta.x
			for l: Array in [[-reach, KERB], [-float(a["half"]) - 0.12, KERB], [-float(a["half"]) + 0.15, 0.03], [0.0, 0.03], [float(a["half"]) - 0.15, 0.03], [float(a["half"]) + 0.12, KERB], [reach, KERB]]:
				line.append_array(_beside(a["d"], at, float(l[0]) * side_a, l[1]).slice(0, 3))
			var w := _made(out, line, Kind.CROSSING, a["d"], ["mouth", a["key"], a["starts"], -side_a], ["mouth", a["key"], a["starts"], side_a], node, a["key"], 1.0)
			w.starts = a["starts"]
		if float(b["pave"]) < 1.2:
			_over_lane(out, info, a, b, list[(k + 2) % list.size()], ta)
			continue
		var tb := _track(float(b["pave"]))
		var rim := _rim(info, a, b, list.size(), round_)
		var line := PackedFloat64Array()
		line.append_array(_beside(a["d"], a["join"], side_a * (float(a["half"]) + ta.x), KERB).slice(0, 3))
		var total := 0.0
		for i in rim.size() - 1:
			total += rim[i].distance_to(rim[i + 1])
		var ya := float(a["y"]) + _bank(a) * (float(a["half"]) + ta.x)
		var yb := float(b["y"]) - _bank(b) * (float(b["half"]) + tb.x)
		var gone := 0.0
		var tight := 9.0
		for i in rim.size():
			if i > 0:
				gone += rim[i].distance_to(rim[i - 1])
			var way := Vector2(-float(a["ax"]), -float(a["az"])) if i == 0 else (Vector2(float(b["ax"]), float(b["az"])) if i == rim.size() - 1 else ((rim[i] - rim[i - 1]).normalized() + (rim[i + 1] - rim[i]).normalized()).normalized())
			var out_ := Vector2(way.y, -way.x)
			# Away from the carriageway: at the first point that is to the right of the way out.
			if i == 0 and out_.dot(Vector2(-float(a["az"]), float(a["ax"]))) < 0.0 or i == rim.size() - 1 and out_.dot(Vector2(float(b["az"]), -float(b["ax"]))) < 0.0:
				out_ = -out_
			var f := gone / maxf(total, 0.01)
			var beside := lerpf(ta.x, tb.x, f)
			if not info["dead_end"]:
				var room := _room_for(rim[i], out_, lerpf(float(a["pave"]), float(b["pave"]), smoothstep(0.0, 1.0, f)), list, a if i == 0 else (b if i == rim.size() - 1 else {}))
				beside = clampf(room * 0.55, 0.3, beside)
				tight = minf(tight, room)
			var p := rim[i] + out_ * beside
			# On a tight inner bend neighbouring points may cross over: leave those out.
			var n := line.size()
			if n >= 3 and i > 0 and Vector2(p.x - line[n - 3], p.y - line[n - 1]).dot(way) < 0.02:
				continue
			line.append_array(PackedFloat64Array([p.x, KERB + (ya if i == 0 else (yb if i == rim.size() - 1 else float(info["y"]) + float(info.get("gx", 0.0)) * (p.x - float(info["x"])) + float(info.get("gz", 0.0)) * (p.y - float(info["z"])))), p.y]))
		if tight < 0.5: # the pavement ends in a point: nobody can walk round here
			continue
		line.append_array(_beside(b["d"], b["join"], -float(b["way"]) * (float(b["half"]) + tb.x), KERB).slice(0, 3))
		_made(out, line, Kind.CORNER, a["d"], ["mouth", a["key"], a["starts"], side_a], ["mouth", b["key"], b["starts"], -float(b["way"])], node, a["key"], minf(minf(ta.y, tb.y), maxf(tight * 0.45 - 0.25, 0.0)))
	return out


## Over the mouth of a lane without pavements, from the pavement before it to the one after it.
static func _over_lane(out: Array, info: Dictionary, a: Dictionary, lane: Dictionary, b: Dictionary, ta: Vector2) -> void:
	if a == b or a == lane or b == lane or float(b["pave"]) < 1.2:
		return
	var turn := fposmod(float(b["angle"]) - float(a["angle"]), TAU)
	if turn < 1.9 or turn > 4.3: # only where the pavement goes on much the same way
		return
	var tb := _track(float(b["pave"]))
	var line := _beside(a["d"], a["join"], float(a["way"]) * (float(a["half"]) + ta.x), KERB).slice(0, 3)
	var last := _beside(b["d"], b["join"], -float(b["way"]) * (float(b["half"]) + tb.x), KERB).slice(0, 3)
	var long := Vector2(last[0] - line[0], last[2] - line[2]).length()
	var first := line.duplicate()
	if long < 4.0 or long > 34.0:
		return
	var steps := ceili(long / 2.0)
	for i in range(1, steps):
		var f := float(i) / steps
		var x := lerpf(first[0], last[0], f)
		var z := lerpf(first[2], last[2], f)
		line.append_array(PackedFloat64Array([x, float(info["y"]) + float(info.get("gx", 0.0)) * (x - float(info["x"])) + float(info.get("gz", 0.0)) * (z - float(info["z"])) + 0.02, z]))
	line.append_array(last)
	var w := _made(out, line, Kind.CROSSING, lane["d"], ["mouth", a["key"], a["starts"], float(a["way"])], ["mouth", b["key"], b["starts"], -float(b["way"])], info["id"], lane["key"], 0.6)
	w.starts = lane["starts"]


## The middle of a road for the first 60 metres from a junction.
static func _reach_of(d: Dictionary, starts: bool) -> PackedVector2Array:
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	var out := PackedVector2Array()
	var gone := 0.0
	for i in n:
		var k := i if starts else n - 1 - i
		var p := Vector2(pts[k * 2], pts[k * 2 + 1])
		if i > 0:
			gone += p.distance_to(out[-1])
		out.append(p)
		if gone > 60.0:
			break
	return out


## How wide the pavement is at p, on the kerb: where two roads part at a sharp angle it ends in a point (room_for in world_streets.cpp).
static func _room_for(p: Vector2, out: Vector2, want: float, arms: Array[Dictionary], own: Dictionary) -> float:
	var w := 0.0
	while w < want:
		var next := minf(w + 0.25, want)
		var q := p + out * next
		for e in arms:
			if is_same(e, own):
				continue
			var line: PackedVector2Array = e["line"]
			var far := 1e9
			for i in line.size() - 1:
				far = minf(far, q.distance_to(Geometry2D.get_closest_point_to_segment(q, line[i], line[i + 1])))
			if far - float(e["half"]) - (next * 0.96 - 0.2 if float(e["pave"]) > 0.05 else -0.08) < 0.0:
				return w
		w = next
	return want


static func _bank(e: Dictionary) -> float:
	var d: Dictionary = e["d"]
	var n := (d["points"] as PackedFloat64Array).size() / 2
	return _road_at(d, float(e["at"]) / float(d["length"]) * (n - 1))[5] * float(e["way"])


## The kerb from the right side of one arm to the left side of the next, as Tile lays it.
static func _rim(info: Dictionary, a: Dictionary, b: Dictionary, count: int, round_: bool) -> PackedVector2Array:
	var away_a := Vector2(a["ax"], a["az"])
	var away_b := Vector2(b["ax"], b["az"])
	var p0 := Vector2(a["x"], a["z"]) + Vector2(-away_a.y, away_a.x) * float(a["half"])
	var p1 := Vector2(b["x"], b["z"]) - Vector2(-away_b.y, away_b.x) * float(b["half"])
	var line := PackedVector2Array([p0])
	var turn := float(b["angle"]) - float(a["angle"])
	while turn <= 1e-6:
		turn += TAU
	if round_ or info["dead_end"] and count == 1:
		var c := Vector2(float(info["x"]), float(info["z"]))
		var outer := float(info["ring"]) + 3.8 if round_ else float(info["radius"])
		var more := 3.0 if round_ else 0.0
		var t0 := float(a["angle"]) + asin(minf(0.95, (float(a["half"]) + more) / outer))
		var t1 := float(a["angle"]) + turn - asin(minf(0.95, (float(b["half"]) + more) / outer))
		if t1 > t0 + 0.02:
			var parts := maxi(2, ceili((t1 - t0) * outer / 2.5))
			var arc := PackedVector2Array()
			for k in parts + 1:
				arc.append(c + Vector2.from_angle(lerpf(t0, t1, float(k) / parts)) * outer)
			if round_:
				line.append((p0 + arc[0]) * 0.5 + (c - (p0 + arc[0]) * 0.5) * 0.06)
			line.append_array(arc)
			if round_:
				line.append((p1 + arc[-1]) * 0.5 + (c - (p1 + arc[-1]) * 0.5) * 0.06)
	else:
		var k := away_a.cross(away_b)
		var u := 0.0
		var v := 0.0
		var meet := absf(k) > 0.12 and turn < 2.9
		if meet:
			u = (p0 - p1).cross(away_b) / k
			v = (p0 - p1).cross(away_a) / k
			meet = u > 0.05 and v > 0.05
		if meet:
			var x := p0 - away_a * u
			var cut := minf(minf(u, v), 9.0 / maxf(tan(turn * 0.5), 0.3))
			var q0 := x + away_a * cut
			var q1 := x + away_b * cut
			if u - cut > 0.4:
				line.append(q0)
			for e in range(1, 8):
				var f := e / 8.0
				line.append(q0 * (1.0 - f) * (1.0 - f) + x * 2.0 * f * (1.0 - f) + q1 * f * f)
			if v - cut > 0.4:
				line.append(q1)
		else:
			var l := p0.distance_to(p1) * 0.8
			for e in range(1, 8):
				var f := e / 8.0
				var f2 := f * f
				var f3 := f2 * f
				line.append(p0 * (2.0 * f3 - 3.0 * f2 + 1.0) - away_a * l * (f3 - 2.0 * f2 + f) + p1 * (3.0 * f2 - 2.0 * f3) + away_b * l * (f3 - f2))
	line.append(p1)
	# Points on top of each other have no direction to step aside from.
	var out := PackedVector2Array([line[0]])
	for i in range(1, line.size() - 1):
		if line[i].distance_to(out[-1]) > 0.25 and line[i].distance_to(p1) > 0.25:
			out.append(line[i])
	out.append(p1)
	return out


static func _made(out: Array, line: PackedFloat64Array, what: Kind, d: Dictionary, from: Array, to: Array, node: Vector3i, road: Vector3i, room: float) -> Way:
	var w := Way.new()
	w.kind = what
	w.points = line
	w.from = from
	w.to = to
	w.district = int(d["district"])
	w.lively = LIVELY[clampi(w.district, 0, LIVELY.size() - 1)]
	w.node = node
	w.road = road
	w.room_left = room
	w.room_right = room
	out.append(_finish(w))
	return w


## The points of a way from one end to the other, or turned round.
static func line(w: Way, forward: bool) -> PackedFloat64Array:
	if forward:
		return w.points
	var out := PackedFloat64Array()
	for i in range(w.points.size() - 3, -1, -3):
		out.append_array(w.points.slice(i, i + 3))
	return out


## Where a way is at a distance from its start: [x, y, z, direction x, direction z].
static func spot(w: Way, along: float) -> PackedFloat64Array:
	var p := w.points
	var left := along
	var n := p.size() / 3
	for i in n - 1:
		var dx := p[i * 3 + 3] - p[i * 3]
		var dz := p[i * 3 + 5] - p[i * 3 + 2]
		var l := sqrt(dx * dx + dz * dz)
		if left <= l or i == n - 2:
			var t := clampf(left / maxf(l, 0.001), 0.0, 1.0)
			return PackedFloat64Array([p[i * 3] + dx * t, lerpf(p[i * 3 + 1], p[i * 3 + 4], t), p[i * 3 + 2] + dz * t, dx / maxf(l, 0.001), dz / maxf(l, 0.001)])
		left -= l
	return PackedFloat64Array()
