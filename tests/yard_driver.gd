extends RefCounted
## Somebody who can manoeuvre, for tests: finds out how to get from where the vehicle stands into a bay, tail first,
## with a trailer or without, and does it with the wheel and the pedals. It thinks backwards, from the bay to where it
## is now, because pulling a trailer out of a place is easy; then it drives the same line the other way.

const GRID := 1.0 # metres between the points of the yard that are looked at
const MOVE := 1.25 # metres of one move
const TURNS := 30 # directions that count as different
const MOST := 110000 # moves looked at before it gives up

## How far the trailer folds with a key held down, in PlayerDriver._steer_trailer.
const FOLD := 0.62
const BACK := 7.5 # metres over which a trailer is brought back onto its line

var said := ""
var path: Array = [] # what to drive: [rear axle x, z, heading, trailer's heading, 1 ahead or -1 back]
var done := false
var touching := "" # what stood in the way when no line was found

var session: DriveSession
var _wb := 3.0
var _rear := 1.5 # from the middle of the vehicle back to its rear axle
var _still := 0.0
var _owed := 0.0 # of the wheel: what was wanted and not yet pressed
var _pressed := Vector2.ZERO
var _press_left := 0.0
var _away := 0.0
var _away_to := 1
var _hitch := 0.0 # from the rear axle ahead to where the trailer is held
var _axle := 8.0 # from there back to the trailer's wheels
var _tight := 0.1 # the sharpest bend, one over metres
var _lock := 0.7
var _with: Trailer
var _hull: PackedVector2Array # points round the outside: ahead of the rear axle, to the right
var _box: PackedVector2Array # the same for the trailer, from its wheels
var _blocked := {}
var _under := {} # below the front of a trailer that waits: only straight in
var _straight := 0.0
var _from := Vector2.ZERO
var _to := Vector2.ZERO

var _seg := 0 # where the part begins that is driven now
var _seg_end := 0
var _near := 0
var _pedal := 0.0
var _speed := 0.0
var _pull := 0.0
var _rest := 0.0
var _time := 0.0


func _init(s: DriveSession) -> void:
	session = s


static func ahead(h: float) -> Vector2:
	return Vector2(sin(h), -cos(h))


static func right(h: float) -> Vector2:
	return Vector2(cos(h), sin(h))


static func _heading(b: Basis) -> float:
	return atan2(-b.z.x, b.z.z)


## Works out how to stand in a place. goal: where the middle of the vehicle, or of its trailer, has to be. yard: the
## lot it may use, as places give it.
func plan(goal: Transform3D, yard: Dictionary, waiting: Trailer = null, leaving: bool = false) -> bool:
	var v := session.vehicle
	path.clear()
	done = false
	_with = v.trailer
	if _with != null:
		_with.max_contacts_reported = 6 # to be able to say what it touches
	_wb = float(v.spec["wheelbase"])
	_rear = _wb * 0.5
	if v.spec.has("axles"):
		_rear = 0.0
		var n := 0
		for a: Dictionary in v.spec["axles"]:
			if not a.has("steer"):
				_rear += float(a["z"])
				n += 1
		_rear /= n
		_wb = _rear - float((v.spec["axles"] as Array)[0]["z"])
	_hitch = _rear - (v.spec["hitch"] as Vector3).z if v.spec.has("hitch") else 0.0
	_lock = deg_to_rad(float(v.spec["max_steer_deg"]))
	_tight = tan(_lock) / _wb * 0.8
	_hull = _outline(float(v.spec["length"]) * 0.5 + _rear, float(v.spec["length"]) * 0.5 - _rear, float(v.spec["width"]) * 0.5)
	if _with != null:
		_axle = _with.reach()
		_box = _outline(float(_with.spec["length"]) * 0.5 + _with._bogie, float(_with.spec["length"]) * 0.5 - _with._bogie, float(_with.spec["width"]) * 0.5)
		_tight *= 0.92
	_look_round(yard, waiting)
	_straight = _heading(goal.basis)
	var now := _now()
	_clear_under(now)
	# The end first: the vehicle straight in the place.
	var h := _heading(goal.basis)
	var mid := Vector2(goal.origin.x + session.world.origin_x, goal.origin.z + session.world.origin_z)
	var last := []
	if _with != null:
		var wheels := mid - ahead(h) * _with._bogie
		var pin := wheels + ahead(h) * _axle
		last = [pin.x - ahead(h).x * _hitch, pin.y - ahead(h).y * _hitch, h, h]
	else:
		var axle := mid - ahead(h) * _rear
		last = [axle.x, axle.y, h, h]
	for step: Vector2 in [Vector2.ZERO, ahead(h) * 0.7, ahead(h) * 1.4, ahead(h) * 2.1]: # at a door the tail all but touches the wall
		_clear_under([last[0] + step.x, last[1] + step.y, h, h])
	if leaving:
		path = _forward(now, [Vector2(last[0], last[1])], func(s: Array) -> bool:
			return Vector2(float(s[0]) - float(last[0]), float(s[1]) - float(last[1])).length() < 1.5 and absf(angle_difference(s[2], last[2])) < 0.14 and absf(angle_difference(s[3], last[3])) < 0.2)
		if path.is_empty():
			said = "no way ahead to the gate, " + said
			draw(yard, last)
			return false
		_go()
		return true
	if _with != null and _ahead_and_back(now, last):
		_go()
		return true
	var why := said
	var line := _search(last, now) if _with == null else []
	if line.is_empty():
		if _with != null:
			said = why
		draw(yard, last)
		return false
	line.reverse()
	for i in line.size():
		# A move that led away from the bay forwards is driven backwards.
		path.append([line[i][0], line[i][1], line[i][2], line[i][3], -int(line[i - 1][4]) if i > 0 else 0])
	path[0][4] = path[mini(1, path.size() - 1)][4]
	_go()
	return true


func _go() -> void:
	_begin_part(0)
	_time = 0.0
	var backs := 0
	var metres := 0.0
	for i in range(1, path.size()):
		metres += MOVE
		if path[i][4] != path[i - 1][4]:
			backs += 1
	said = "%.0f m with %d changes between ahead and back" % [metres, backs]


## The yard from above, for the log: # is in the way, T where the trailer and L where the vehicle has to stand, o where it is now.
func draw(yard: Dictionary, last: Array) -> void:
	var c := Vector2(float(yard["x"]), float(yard["z"]))
	var out := Vector2(sin(float(yard["yaw"])), cos(float(yard["yaw"])))
	var along := Vector2(-out.y, out.x)
	var now := _now()
	var deep := float(yard["d"]) * -0.5 - 1.0
	while deep < float(yard["d"]) * 0.5 + 13.0:
		var row := ""
		var u := float(yard["w"]) * -0.5 - 1.0
		while u < float(yard["w"]) * 0.5 + 1.0:
			var p := c + along * u + out * deep
			var sign := "#" if _blocked.has(Vector2i(int(floor(p.x)), int(floor(p.y)))) else "."
			for one: Array in [[last, "L", "T"], [now, "o", "o"]]:
				var s: Array = one[0]
				if _inside(p - Vector2(s[0], s[1]), s[2], _hull):
					sign = one[1] if sign == "." else "X"
				elif _with != null and _inside(p - Vector2(s[0], s[1]) - ahead(s[2]) * _hitch + ahead(s[3]) * _axle, s[3], _box):
					sign = one[2] if sign == "." else "X"
			row += sign
			u += 1.0
		print("          ", row)
		deep += 1.5


static func _inside(rel: Vector2, h: float, box: PackedVector2Array) -> bool:
	var a := rel.dot(ahead(h))
	return a < box[0].x and a > box[box.size() - 1].x and absf(rel.dot(right(h))) < box[0].y


func _outline(front: float, back: float, half: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	half += 0.25
	var long := front + back + 0.5
	var n := int(ceil(long / 1.1))
	for i in n + 1:
		var a := front + 0.25 - long * i / n
		out.append(Vector2(a, half))
		out.append(Vector2(a, -half))
	out.append(Vector2(front + 0.25, 0.0))
	out.append(Vector2(-back - 0.25, 0.0))
	return out


## Everything that stands in the yard, on a grid.
func _look_round(yard: Dictionary, waiting: Trailer) -> void:
	_blocked.clear()
	_under.clear()
	var c := Vector2(float(yard["x"]), float(yard["z"]))
	var out := Vector2(sin(float(yard["yaw"])), cos(float(yard["yaw"])))
	var along := Vector2(-out.y, out.x)
	var space := session.world.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(GRID, 1.5, GRID)
	q.shape = box
	var skip: Array[RID] = [session.vehicle.get_rid()]
	if _with != null:
		skip.append(_with.get_rid())
	if waiting != null:
		skip.append(waiting.get_rid())
		var half := float(waiting.spec["length"]) * 0.5
		var wide := float(waiting.spec["width"]) * 0.5 + 0.3
		var a := -half - 0.3
		while a < half + 0.3:
			for u: float in [-wide, -wide * 0.5, 0.0, wide * 0.5, wide]:
				var p := waiting.global_transform * Vector3(u, 0.0, a)
				(_under if a < waiting._pin.z + 2.8 else _blocked)[Vector2i(int(floor(p.x + session.world.origin_x)), int(floor(p.z + session.world.origin_z)))] = true
			a += 0.7
	q.exclude = skip
	var hw := float(yard["w"]) * 0.5
	var hd := float(yard["d"]) * 0.5
	var gate := hw - float(WorldLink.GATED.get(yard.get("kind", ""), hw))
	var reach := int(ceil(Vector2(hw, hd + 14.0).length()))
	var mid := Vector2i(int(floor(c.x)), int(floor(c.y)))
	var names := {}
	for j in range(-reach, reach + 1):
		for i in range(-reach, reach + 1):
			var cell := mid + Vector2i(i, j)
			var p := Vector2(cell) + Vector2(0.5, 0.5) * GRID
			var rel := p - c
			# Outside there are the street, up to its middle in front of the gate, and other people's gardens.
			var side := rel.dot(along)
			var deep := rel.dot(out)
			var street := deep > hd and deep < hd + 13.0 and absf(side - gate) < 13.0
			if (absf(side) > hw - 0.3 or absf(deep) > hd + 0.5) and not street:
				_blocked[cell] = true
				continue
			q.transform = Transform3D(Basis.IDENTITY, Vector3(p.x - session.world.origin_x, float(yard["y"]) + 1.15, p.y - session.world.origin_z))
			var hit := space.intersect_shape(q, 1)
			if not hit.is_empty():
				_blocked[cell] = true
				names[(hit[0]["collider"] as Node).name] = true
	touching = ", ".join(names.keys())


## Where it stands already there is room.
func _clear_under(now: Array) -> void:
	var f := ahead(now[2])
	var r := right(now[2])
	for p in _hull:
		_blocked.erase(Vector2i(int(floor(now[0] + f.x * p.x + r.x * p.y)), int(floor(now[1] + f.y * p.x + r.y * p.y))))
	if _with != null:
		var g := ahead(now[3])
		var s := right(now[3])
		for p in _box:
			_blocked.erase(Vector2i(int(floor(now[0] + f.x * _hitch - g.x * _axle + g.x * p.x + s.x * p.y)), int(floor(now[1] + f.y * _hitch - g.y * _axle + g.y * p.x + s.y * p.y))))


func _free(x: float, z: float, h: float, t: float) -> bool:
	var f := ahead(h)
	var r := right(h)
	for p in _hull:
		var cell := Vector2i(int(floor(x + f.x * p.x + r.x * p.y)), int(floor(z + f.y * p.x + r.y * p.y)))
		if _blocked.has(cell) or _under.has(cell) and absf(angle_difference(h, _straight)) > 0.12:
			return false
	if _with != null:
		var g := ahead(t)
		var s := right(t)
		var wx := x + f.x * _hitch - g.x * _axle
		var wz := z + f.y * _hitch - g.y * _axle
		for p in _box:
			if _blocked.has(Vector2i(int(floor(wx + g.x * p.x + s.x * p.y)), int(floor(wz + g.y * p.x + s.y * p.y)))):
				return false
	return true


func _now() -> Array:
	var v := session.vehicle
	var b := v.global_transform.basis
	var h := _heading(b)
	var axle := Vector2(v.global_position.x + session.world.origin_x, v.global_position.z + session.world.origin_z) - ahead(h) * _rear
	return [axle.x, axle.y, h, _heading(_with.global_transform.basis) if _with != null else h]


# --- Looking for a line ---

func _search(start: Array, goal: Array) -> Array:
	var open: Array = [] # a heap of [estimate, number]
	var all: Array = [[start[0], start[1], wrapf(start[2], -PI, PI), wrapf(start[3], -PI, PI), 0, 0.0, 0.0, -1]] # x, z, heading, trailer, way, bend, cost, before
	var shut := {}
	var bends: Array[float] = [0.0, -_tight, _tight, -_tight * 0.5, _tight * 0.5]
	_push(open, [0.0, 0])
	var looked := 0
	while not open.is_empty() and looked < MOST:
		var n: int = _pop(open)[1]
		var s: Array = all[n]
		var key := _key(s)
		if shut.has(key):
			continue
		shut[key] = true
		looked += 1
		if Vector2(float(s[0]) - float(goal[0]), float(s[1]) - float(goal[1])).length() < 1.5 and absf(angle_difference(s[2], goal[2])) < 0.2 and (_with == null or absf(angle_difference(s[3], goal[3])) < 0.3):
			var line: Array = []
			while n >= 0:
				line.append(all[n])
				n = all[n][7]
			line.reverse()
			return line
		for way: int in [1, -1]:
			for bend in bends:
				var h: float = s[2]
				var t: float = s[3]
				var x: float = s[0]
				var z: float = s[1]
				var ok := true
				for half in 2:
					var ds := MOVE * 0.5 * way
					var m := h + bend * ds * 0.5
					if _with != null:
						var pull := ahead(m) + right(m) * bend * _hitch
						t += pull.dot(right(t)) / _axle * ds
					x += sin(m) * ds
					z -= cos(m) * ds
					h += bend * ds
				if _with != null and absf(angle_difference(t, h)) > 0.85:
					ok = false
				if not ok or not _free(x, z, h, t):
					continue
				var cost: float = s[6] + MOVE
				if bend != 0.0:
					cost += 0.25 if _with == null or way < 0 else 0.9 # going back round a bend with a trailer is the hard part
				if bend != s[5]:
					cost += 0.4
				if int(s[4]) != 0 and way != int(s[4]):
					cost += 7.0
				if way > 0:
					cost += 0.5 # as little as possible of it backwards
				var next := [x, z, wrapf(h, -PI, PI), wrapf(t, -PI, PI), way, bend, cost, n]
				if shut.has(_key(next)):
					continue
				all.append(next)
				var far := Vector2(x - float(goal[0]), z - float(goal[1])).length()
				_push(open, [cost + maxf(far, absf(angle_difference(h, goal[2])) / _tight) * 1.6, all.size() - 1])
	said = "no line found after %d moves; in the yard: %s" % [looked, touching]
	return []


## With a trailer, as drivers do it: ahead to a good place, then back in one go. All the good places are found first, by
## pulling out of the bay: straight on, round a bend, and straight on again. Then the way ahead to any of them.
func _ahead_and_back(now: Array, last: Array) -> bool:
	var out := _pull_out(last)
	var near := {}
	var ends: Array[Vector2] = []
	for i in out.size():
		if float(out[i][6]) < 5.0:
			continue
		var k := Vector2i(int(floor(float(out[i][0]) / 2.0)), int(floor(float(out[i][1]) / 2.0)))
		if not near.has(k):
			near[k] = []
			ends.append(Vector2(float(out[i][0]), float(out[i][1])))
		(near[k] as Array).append(i)
	var meet := [-1]
	var into := _forward(now, ends, func(s: Array) -> bool:
		var best := INF
		var cell := Vector2i(int(floor(float(s[0]) / 2.0)), int(floor(float(s[1]) / 2.0)))
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				for i: int in near.get(cell + Vector2i(dx, dz), []):
					var o: Array = out[i]
					var turn := absf(angle_difference(s[2], o[2]))
					var fold := absf(angle_difference(s[3], o[3]))
					var off := Vector2(float(s[0]) - float(o[0]), float(s[1]) - float(o[1])).length()
					if off < 1.0 and turn < 0.12 and fold < 0.12 and off + turn * 8.0 + fold * 8.0 < best:
						best = off + turn * 8.0 + fold * 8.0
						meet[0] = i
		return best < INF)
	if into.is_empty():
		said = "%d places to set back from, but none is reached: %s" % [out.size(), said]
		return false
	path = into
	var n: int = out[meet[0]][7]
	while n >= 0:
		path.append([out[n][0], out[n][1], out[n][2], out[n][3], -1])
		n = out[n][7]
	return true


## One move on from a place, or [] where there is no room.
func _on(s: Array, bend: float, before: int, most: float = 1.05) -> Array:
	var h: float = s[2]
	var t: float = s[3]
	var x: float = s[0]
	var z: float = s[1]
	for half in 2:
		var ds := MOVE * 0.5
		var m := h + bend * ds * 0.5
		if _with != null:
			t += (ahead(m) + right(m) * bend * _hitch).dot(right(t)) / _axle * ds
		x += sin(m) * ds
		z -= cos(m) * ds
		h += bend * ds
	if _with == null:
		t = h
	if absf(angle_difference(t, h)) > most or not _free(x, z, h, t):
		return []
	return [x, z, wrapf(h, -PI, PI), wrapf(t, -PI, PI), 1, bend, float(s[6]) + MOVE, before]


func _pull_out(last: Array) -> Array:
	var all: Array = [[last[0], last[1], wrapf(last[2], -PI, PI), wrapf(last[3], -PI, PI), 1, 0.0, 0.0, -1]]
	var trunk: Array[int] = [0]
	# A trailer folds no further than the keys can hold it when it goes back, and gently is easier to follow.
	var most := FOLD * 0.8 if _with != null else 1.05
	var bends: Array = [0.3, 0.2] if _with != null else [0.6, 0.45, 0.3]
	while trunk.size() < 24:
		var next := _on(all[trunk[-1]], 0.0, trunk[-1], most)
		if next.is_empty():
			break
		all.append(next)
		trunk.append(all.size() - 1)
	for from in trunk:
		for which in bends.size() * 2:
			var bend: float = _tight * float(bends[which / 2]) * (1.0 if which % 2 == 0 else -1.0)
			var at := from
			var turned := 0.0
			var k := 0
			while turned < 1.9:
				var next := _on(all[at], bend, at, most)
				if next.is_empty():
					break
				all.append(next)
				at = all.size() - 1
				turned += absf(bend) * MOVE
				k += 1
				if k % 3 == 0:
					var tail := at
					for i in 14:
						next = _on(all[tail], 0.0, tail, most)
						if next.is_empty():
							break
						all.append(next)
						tail = all.size() - 1
	return all


## The way ahead, without ever setting back, from a place to one that is good. [] if there is none.
func _forward(start: Array, ends: Array[Vector2], good: Callable) -> Array:
	var left := _distances(ends)
	var all: Array = [[start[0], start[1], wrapf(start[2], -PI, PI), wrapf(start[3], -PI, PI), 1, 0.0, 0.0, -1]]
	var open: Array = []
	var shut := {}
	var bends: Array[float] = [0.0, -_tight, _tight, -_tight * 0.5, _tight * 0.5]
	_push(open, [0.0, 0])
	var looked := 0
	while not open.is_empty() and looked < MOST * 2:
		var n: int = _pop(open)[1]
		var s: Array = all[n]
		var key := Vector4i(int(floor(float(s[0]) / 1.5)), int(floor(float(s[1]) / 1.5)), int(floor(float(s[2]) / TAU * 40.0)), int(floor(float(s[3]) / TAU * 30.0)))
		if shut.has(key):
			continue
		shut[key] = true
		looked += 1
		if good.call(s):
			var line: Array = []
			while n >= 0:
				line.append([all[n][0], all[n][1], all[n][2], all[n][3], 1])
				n = all[n][7]
			line.reverse()
			return line
		for bend in bends:
			var next := _on(s, bend, n)
			if next.is_empty():
				continue
			var far: float = left.get(Vector2i(int(floor(float(next[0]) / 2.0)), int(floor(float(next[1]) / 2.0))), INF)
			if far == INF or float(next[6]) > 160.0:
				continue
			all.append(next)
			_push(open, [float(next[6]) + (0.3 if bend != s[5] else 0.0) + far * 2.0, all.size() - 1])
	said = "%d places looked at" % looked
	return []


## Metres from anywhere in the yard to the nearest of some places, round what stands there, on squares of two metres.
func _distances(ends: Array[Vector2]) -> Dictionary:
	var out := {}
	var line: Array[Vector2i] = []
	for e in ends:
		var c := Vector2i(int(floor(e.x / 2.0)), int(floor(e.y / 2.0)))
		if not out.has(c):
			out[c] = 0.0
			line.append(c)
	var n := 0
	while n < line.size() and n < 12000:
		var c := line[n]
		n += 1
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var to := c + d
			if out.has(to) or _blocked.has(to * 2) and _blocked.has(to * 2 + Vector2i.ONE):
				continue
			out[to] = float(out[c]) + 2.0 * d.length()
			line.append(to)
	return out


func _key(s: Array) -> int:
	var a := int(floor(float(s[0]) / 1.1)) & 0xffff
	var b := int(floor(float(s[1]) / 1.1)) & 0xffff
	var h := int(floor(fposmod(s[2], TAU) / TAU * TURNS)) % TURNS
	var t := int(floor(fposmod(s[3], TAU) / TAU * TURNS)) % TURNS if _with != null else 0
	return a | (b << 16) | (h << 32) | (t << 40) | ((1 if int(s[4]) > 0 else 0) << 48)


static func _push(heap: Array, one: Array) -> void:
	heap.append(one)
	var i := heap.size() - 1
	while i > 0:
		var up := (i - 1) / 2
		if heap[up][0] <= one[0]:
			break
		heap[i] = heap[up]
		i = up
	heap[i] = one


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var one: Array = heap.pop_back()
	var n := heap.size()
	if n == 0:
		return top
	var i := 0
	while true:
		var low := i * 2 + 1
		if low >= n:
			break
		if low + 1 < n and heap[low + 1][0] < heap[low][0]:
			low += 1
		if heap[low][0] >= one[0]:
			break
		heap[i] = heap[low]
		i = low
	heap[i] = one
	return top


# --- Driving it ---

func _begin_part(from: int) -> void:
	_seg = from
	_near = from
	_seg_end = from + 1
	while _seg_end < path.size() - 1 and path[_seg_end + 1][4] == path[mini(from + 1, path.size() - 1)][4]:
		_seg_end += 1
	_seg_end = mini(_seg_end, path.size() - 1)
	_rest = 0.0


## The point that is led along the line: the rear axle, or the trailer's wheels when a trailer is pushed.
func _led(s: Array, pushed: bool) -> Vector2:
	var p := Vector2(s[0], s[1])
	return p + ahead(s[2]) * _hitch - ahead(s[3]) * _axle if pushed else p


## One tick. Returns true when it stands where it should.
func step(dt: float) -> bool:
	var v := session.vehicle
	_time += dt
	if done or path.size() < 2 or _time > 240.0:
		_hold()
		return true
	var way := int(path[_seg_end][4])
	var pushed := _with != null and way < 0
	var now := _now()
	var me := _led(now, pushed)
	var facing: float = now[3] if pushed else now[2]
	var best := INF
	for i in range(maxi(_near - 2, _seg), mini(_near + 6, _seg_end) + 1):
		var d := _led(path[i], pushed).distance_squared_to(me)
		if d < best:
			best = d
			_near = i
	var end: Array = path[_seg_end]
	var end_at := _led(end, pushed)
	var end_way := ahead(end[3] if pushed else end[2]) * way
	var left := (end_at - me).dot(end_way) if _seg_end - _near < 4 else (_seg_end - _near) * MOVE
	_still = _still + dt if absf(v.speed) < 0.08 else 0.0
	if _still > 6.0 and _seg_end - _near < 200 and absf(v.speed) < 0.08: # against something: look afresh from here
		print("        by hand, stuck: ", where())
		_still = 0.0
		_away = 3.5
		_away_to = -way
	if _away > 0.0: # a little the other way first, then it looks again
		_away -= dt
		_drive(dt, v, _away_to * 0.9, 0.0)
		if _away <= 0.0:
			_hold()
			done = true
			return true
		return false
	if left < 0.06 or (_rest > 0.0 and left < 0.3) or (way < 0 and _seg_end >= path.size() - 1 and left < 0.8 and _still > 1.5): # against the dock
		_rest += dt
		_hold()
		if _rest > 0.7:
			if _seg_end >= path.size() - 1:
				done = true
				return true
			_begin_part(_seg_end)
		return false
	# Where to steer: at a point of the line some way on.
	var look := (4.5 if pushed else 3.2) + absf(v.speed) * 0.5
	var aim := end_at + end_way * maxf(look - left, 0.0)
	if left > look:
		var i := _near
		var gone := 0.0
		while i < _seg_end and gone < look:
			i += 1
			gone += MOVE
		aim = _led(path[i], pushed)
	var rel := aim - me
	var bend := 2.0 * rel.dot(right(facing)) / maxf(rel.length_squared(), 1.0)
	var helped := NAN
	if pushed:
		var lean := angle_difference(now[3], now[2]) # how far the lorry points to the right of its trailer
		# The fold that the line has a little further on, and as much more as brings the trailer back onto it.
		var here: Array = path[_near]
		var soon: Array = path[mini(_near + 3, _seg_end)]
		var beside := (me - _led(here, true)).dot(right(here[3]))
		var turned := angle_difference(here[3], now[3])
		var round := sin(angle_difference(soon[3], soon[2])) / _axle + 2.0 * turned / BACK - beside / (BACK * BACK)
		var want := asin(clampf(round * _axle, -0.58, 0.58))
		bend = sin(lean) / _axle - 0.45 * (want - lean)
		if Settings.v("drive/trailer_help"):
			helped = want / FOLD # the keys say where the trailer's rear should go, and the game winds the wheel
	var steer := helped if not is_nan(helped) else atan(bend * _wb) / _lock / maxf(session.driver._useful_lock(absf(v.speed)), 0.02)
	_drive(dt, v, way * minf(1.9 if way > 0 else 1.1, sqrt(2.0 * 0.35 * maxf(left - 0.02, 0.0)) + 0.12), clampf(steer, -1.0, 1.0))
	return false


## Where it is on its line, for the log.
func where() -> String:
	var now := _now()
	var p: Array = path[_near]
	var hits: PackedStringArray = []
	for one: RigidBody3D in [session.vehicle, _with]:
		if one != null:
			var state := PhysicsServer3D.body_get_direct_state(one.get_rid())
			for i in mini(state.get_contact_count(), 6):
				var b := state.get_contact_collider_object(i) as Node
				if b != null and b != session.vehicle and b != _with:
					hits.append("%s in %s at %s of the %s" % [b.name, b.get_parent().name, one.to_local(state.get_contact_local_position(i)).snappedf(0.1), "lorry" if one == session.vehicle else "trailer"])
	return "gear %d, touches %s, point %d of %d, this part from %d to %d %s, %.1f m beside it, heading %.0f off, folded %.0f instead of %.0f, %.1f km/h, throttle %.2f brake %.2f steer %.2f" % [session.vehicle.gear, hits, _near, path.size(), _seg, _seg_end, "ahead" if int(path[_seg_end][4]) > 0 else "back",
		Vector2(float(now[0]) - float(p[0]), float(now[1]) - float(p[1])).length(), rad_to_deg(angle_difference(p[2], now[2])), rad_to_deg(angle_difference(now[3], now[2])), rad_to_deg(angle_difference(p[3], p[2])), session.vehicle.speed * 3.6,
		Controls.script_input.get("throttle", 0.0), Controls.script_input.get("brake", 0.0), Controls.script_input.get("steer", 0.0)]


func _drive(dt: float, v: Vehicle, want: float, steer: float) -> void:
	_pull = lerpf(_pull, (v.speed - _speed) / dt, clampf(dt / 0.12, 0.0, 1.0))
	_speed = v.speed
	var pull := clampf((want - v.speed) * 1.1, -0.9, 0.9)
	_pedal = clampf(_pedal + (pull - _pull) * dt * 0.8, -0.6, 0.6)
	if absf(v.speed) < 0.15 and absf(want) > 0.1:
		_pedal = maxf(absf(_pedal), 0.12) * signf(want)
	# Ahead is the accelerator, back is the brake held at a standstill, as with the keys.
	if Args.has("keys"):
		_press(dt, want - v.speed, steer)
		return
	Controls.script_input = {"throttle": maxf(_pedal, 0.0), "brake": maxf(-_pedal, 0.0), "steer": steer, "handbrake": 0.0}


## With keys alone: each is down or up, and no press is shorter than a person's.
func _press(dt: float, slower: float, steer: float) -> void:
	_owed = clampf(_owed + (steer - _pressed.y) * dt, -0.3, 0.3)
	_press_left -= dt
	if _press_left <= 0.0:
		_press_left = 0.15
		# The pedal is held until it goes as fast as it should, and let go then.
		_pressed = Vector2(signf(slower) if absf(slower) > 0.12 else 0.0, signf(_owed) if absf(_owed) > 0.075 else 0.0)
	Controls.script_input = {"throttle": maxf(_pressed.x, 0.0), "brake": maxf(-_pressed.x, 0.0), "steer": _pressed.y, "handbrake": 0.0}


func _hold() -> void:
	_pedal = 0.0
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0}
