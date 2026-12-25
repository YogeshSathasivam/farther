class_name NavRoute
extends RefCounted
## The way to go as one line across the world, with the turns on it as the junctions really look.
## Made on a background thread from the navigator's legs; then only read.

const REACH := 26.0 # metres from a junction at which the direction of its roads is taken

var line := PackedFloat64Array() # x, z pairs
var gone := PackedFloat32Array() # metres from the start to each point
var length := 0.0
var seconds := 0.0 # driving time from the start, at the limits
var turns: Array[Dictionary] = [] # {at, way, text, road, sign}; sign is for TurnSign.draw
var box := Rect2()
var arrays: Array = [] # the line as a mesh for MapPainter.set_route
var _near := 0
var _stretches: Array[Rect2] = [] # boxes round so many points of the line each, to find the nearest quickly
const STRETCH := 64

static var _shared: NavRoute # the last one made, for whoever opens a map next
static var _shared_legs: Array = []


## The way the navigator has chosen, if somebody has made its line already, else null.
static func ready_for(legs: Array) -> NavRoute:
	return _shared if not legs.is_empty() and is_same(legs, _shared_legs) else null


## Keeps a line for the next to ask, as the navigator's own list of legs.
static func share(legs: Array, route: NavRoute) -> void:
	_shared_legs = legs
	_shared = route


## legs as the navigator has them; along is how far into the first road the drive starts.
static func make(gen: WorldGen, legs: Array, along: float, dest: Vector2, side: float, places: Object = null) -> NavRoute:
	var r := NavRoute.new()
	var roads: Array[Dictionary] = []
	var paths: Array[PackedFloat64Array] = []
	for l: Dictionary in legs:
		var key: Vector3i = l["key"]
		var d := gen.get_road(key.x, key.y, key.z)
		if places != null and places.has_method("name_of"):
			d["name"] = places.call("name_of", key, d)
		var pts: PackedFloat64Array = d.get("points", PackedFloat64Array())
		if not bool(l["forward"]):
			pts = MapSource._turned(pts)
		roads.append(d)
		paths.append(pts)
	if paths.is_empty() or paths[0].size() < 4:
		return r
	var first: bool = legs[0]["forward"]
	var skip := along if first else maxf(_long(paths[0]) - along, 0.0)
	paths[0] = _cut(paths[0], skip, INF)
	var last := paths.size() - 1
	paths[last] = _cut(paths[last], 0.0, _nearest(paths[last], dest))
	# What is drawn goes round the roundabouts; the turns are worked out from the roads as they meet.
	# On a motorway it lies on the player's own half, not on the barrier in the middle.
	var drawn := paths.duplicate()
	for i in drawn.size():
		if int(roads[i].get("kind", 0)) == 2:
			drawn[i] = _beside(paths[i], side * (float(roads[i].get("median", 0.0)) + float(roads[i].get("lanes", 1)) * float(roads[i].get("lane_width", 3.65))) * 0.5)
	for i in last:
		var to: Variant = legs[i].get("to")
		var node := gen.get_node(to.x, to.y, to.z) if to is Vector3i else {}
		if int(node.get("control", 0)) == 3 and float(node.get("ring", 0.0)) > 0.0:
			_go_round(drawn, i, Vector2(float(node["x"]), float(node["z"])), float(node["ring"]), side)
	var ends := PackedFloat32Array()
	var total := 0.0
	for i in paths.size():
		var long := _long(drawn[i])
		total += long
		ends.append(total)
		var limit := float(roads[i].get("speed_limit", 80.0))
		r.seconds += long / maxf(limit / 3.6 * 0.86, 3.0) + 2.0
		r.line.append_array(drawn[i])
	r._measure()
	for i in paths.size() - 1:
		r._turn(gen, legs, roads, paths, i, ends[i], side, places)
	r.turns.append({"at": r.length, "way": 2, "text": "Arrive", "road": "", "sign": {"way": 2}})
	r.progress(1.0e7, 1.0e7) # works out the stretches here, on the thread
	r._near = 0
	r.arrays = MapPainter.ribbon_of(r.line, MapPainter.ROUTE_HALF, MapPainter.ROUTE_CLASS)
	return r


## A route from a plain line of points, for when that is all there is.
static func from_line(points: PackedFloat64Array) -> NavRoute:
	var r := NavRoute.new()
	r.line = points
	r._measure()
	r.seconds = r.length / 16.0
	r.turns.append({"at": r.length, "way": 2, "text": "Arrive", "road": "", "sign": {"way": 2}})
	return r


func _measure() -> void:
	var n := line.size() / 2
	gone.resize(n)
	var total := 0.0
	for i in n:
		var p := Vector2(line[i * 2], line[i * 2 + 1])
		if i == 0:
			box = Rect2(p, Vector2.ZERO)
		else:
			total += p.distance_to(Vector2(line[i * 2 - 2], line[i * 2 - 1]))
			box = box.expand(p)
		gone[i] = total
	length = total


func _turn(gen: WorldGen, legs: Array, roads: Array[Dictionary], paths: Array[PackedFloat64Array], i: int, at: float, side: float, places: Object = null) -> void:
	var into := _end_way(paths[i])
	var out := _start_way(paths[i + 1])
	if into == Vector2.ZERO or out == Vector2.ZERO:
		return
	var angle := into.angle_to(out) # positive is to the right, because z grows to the south
	var road := String(roads[i + 1].get("name", ""))
	var same := road != "" and road == String(roads[i].get("name", ""))
	var node: Dictionary = {}
	var to: Variant = legs[i].get("to")
	if to is Vector3i:
		node = gen.get_node(to.x, to.y, to.z)
	var arms := PackedFloat32Array()
	for arm: Array in node.get("arms", []):
		var k: Vector3i = arm[0]
		if k == legs[i]["key"] or k == legs[i + 1]["key"]:
			continue
		var d := gen.get_road(k.x, k.y, k.z)
		var pts: PackedFloat64Array = d.get("points", PackedFloat64Array())
		if pts.size() < 4:
			continue
		var way := _start_way(pts) if bool(arm[1]) else -_end_way(pts)
		arms.append(into.angle_to(way))
	var ring := int(node.get("control", 0)) == 3
	if arms.is_empty() and not ring and absf(angle) < 1.0:
		return # one road running on into the next is not a turn
	var kind := int(roads[i + 1].get("kind", 0))
	if kind == 3 and road == "" and to is Vector3i and places != null and places.has_method("signs"):
		road = _signed(places.call("signs", to), legs[i + 1]["key"])
	var deg := rad_to_deg(angle)
	var word := "right" if angle > 0.0 else "left"
	var way := 0 if absf(deg) < 22.0 else (1 if angle > 0.0 else -1)
	var text := "Straight on"
	var sign := {"way": way, "out": angle, "arms": arms, "ring": ring, "side": side}
	if ring:
		var exit := exit_number(arms, angle, side)
		sign["exit"] = exit
		text = "Take the %s exit" % nth(exit)
	elif kind == 3 and int(roads[i].get("kind", 0)) == 2:
		text = "Take the exit"
		way = int(side)
		sign["way"] = way
		sign["out"] = side * 0.6 # it leaves gently: the sign shows more than that, and the motorway going on
		sign["arms"] = PackedFloat32Array([0.0])
	elif kind == 2 and int(roads[i].get("kind", 0)) == 3:
		text = "Join the motorway"
		sign["way"] = -int(side)
		sign["out"] = -side * 0.5
		sign["arms"] = PackedFloat32Array()
	elif way != 0:
		text = ("Bear " if absf(deg) < 55.0 else ("Turn " if absf(deg) < 130.0 else "Sharp ")) + word
	elif same or road == "":
		return
	turns.append({"at": at, "way": way, "text": text, "road": road, "sign": sign, "same": same})


## What the signs at a junction say of a slip road: a motorway's number, a place, or services.
static func _signed(signs: Array, key: Vector3i) -> String:
	for one: Dictionary in signs:
		if one["road"] != key:
			continue
		if one["services"]:
			return "Services"
		var to: Array = one["to"]
		var number := String(one["number"])
		if to.is_empty():
			return number
		return ("%s towards %s" % [number, to[0]["name"]]) if number != "" else "Towards %s" % to[0]["name"]
	return ""


## Which way out of a roundabout, counted in the direction of travel round it.
static func exit_number(arms: PackedFloat32Array, out: float, side: float) -> int:
	# Driving on the right one goes round against the clock: from behind, past the right, ahead, then left.
	var mine := fposmod((PI - out) if side > 0.0 else (PI + out), TAU)
	var n := 1
	for a in arms:
		if fposmod((PI - a) if side > 0.0 else (PI + a), TAU) < mine:
			n += 1
	return n


static func nth(n: int) -> String:
	return ["", "first", "second", "third", "fourth", "fifth", "sixth"][clampi(n, 1, 6)]


static func _start_way(pts: PackedFloat64Array) -> Vector2:
	if pts.size() < 4:
		return Vector2.ZERO
	var a := Vector2(pts[0], pts[1])
	for i in range(1, pts.size() / 2):
		var b := Vector2(pts[i * 2], pts[i * 2 + 1])
		if b.distance_to(a) >= REACH or i == pts.size() / 2 - 1:
			return (b - a).normalized()
	return Vector2.ZERO


## The direction of travel on arriving at the end.
static func _end_way(pts: PackedFloat64Array) -> Vector2:
	var n := pts.size() / 2
	if n < 2:
		return Vector2.ZERO
	var a := Vector2(pts[n * 2 - 2], pts[n * 2 - 1])
	for i in range(n - 2, -1, -1):
		var b := Vector2(pts[i * 2], pts[i * 2 + 1])
		if b.distance_to(a) >= REACH or i == 0:
			return (a - b).normalized()
	return Vector2.ZERO


## Lets path i end where it meets the ring round a node, and the next one begin there and go round to its exit.
static func _go_round(paths: Array[PackedFloat64Array], i: int, middle: Vector2, ring: float, side: float) -> void:
	var into := paths[i]
	var out := paths[i + 1]
	var a := into.size() / 2 - 1
	while a >= 0 and middle.distance_to(Vector2(into[a * 2], into[a * 2 + 1])) < ring:
		a -= 1
	var b := 0
	while b < out.size() / 2 and middle.distance_to(Vector2(out[b * 2], out[b * 2 + 1])) < ring:
		b += 1
	if a < 0 or b >= out.size() / 2 or a == into.size() / 2 - 1 or b == 0:
		return # it begins or ends on the ring, or does not come to it
	var from := _on_ring(Vector2(into[a * 2], into[a * 2 + 1]), Vector2(into[a * 2 + 2], into[a * 2 + 3]), middle, ring)
	var to := _on_ring(Vector2(out[b * 2], out[b * 2 + 1]), Vector2(out[b * 2 - 2], out[b * 2 - 1]), middle, ring)
	into = into.slice(0, a * 2 + 2)
	into.append_array([from.x, from.y])
	var start := (from - middle).angle()
	var way := (to - middle).angle()
	# Driving on the right one goes round against the clock, seen from above.
	var turn := -fposmod(start - way, TAU) if side > 0.0 else fposmod(way - start, TAU)
	if absf(turn) < 0.1:
		turn = -TAU * signf(side) # back the way one came
	var round_it := PackedFloat64Array([from.x, from.y])
	var n := maxi(int(absf(turn) / 0.25), 1)
	for k in range(1, n):
		var p := middle + Vector2.from_angle(start + turn * k / n) * ring
		round_it.append_array([p.x, p.y])
	round_it.append_array([to.x, to.y])
	round_it.append_array(out.slice(b * 2))
	paths[i] = into
	paths[i + 1] = round_it


## Where the line from a point outside a ring to one inside it crosses it.
static func _on_ring(outside: Vector2, inside: Vector2, middle: Vector2, ring: float) -> Vector2:
	var t := Geometry2D.segment_intersects_circle(outside, inside, middle, ring)
	return outside.lerp(inside, clampf(t, 0.0, 1.0)) if t >= 0.0 else outside


## The line so many metres to the right of another one, or to the left below 0.
static func _beside(pts: PackedFloat64Array, off: float) -> PackedFloat64Array:
	var out := pts.duplicate()
	var n := pts.size() / 2
	for i in n:
		var a := maxi(i - 1, 0) * 2
		var b := mini(i + 1, n - 1) * 2
		var way := Vector2(pts[b] - pts[a], pts[b + 1] - pts[a + 1]).normalized()
		out[i * 2] = pts[i * 2] - way.y * off
		out[i * 2 + 1] = pts[i * 2 + 1] + way.x * off
	return out


static func _long(pts: PackedFloat64Array) -> float:
	var total := 0.0
	for i in range(1, pts.size() / 2):
		total += Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length()
	return total


## How far along the line the point nearest a place is.
static func _nearest(pts: PackedFloat64Array, to: Vector2) -> float:
	var best := INF
	var out := 0.0
	var total := 0.0
	for i in range(1, pts.size() / 2):
		var a := Vector2(pts[i * 2 - 2], pts[i * 2 - 1])
		var d := Vector2(pts[i * 2], pts[i * 2 + 1]) - a
		var long := d.length()
		var t := clampf((to - a).dot(d) / maxf(long * long, 0.0001), 0.0, 1.0)
		var far := (a + d * t).distance_squared_to(to)
		if far < best:
			best = far
			out = total + long * t
		total += long
	return out


static func _cut(pts: PackedFloat64Array, from: float, to: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var total := 0.0
	for i in range(1, pts.size() / 2):
		var ax := pts[i * 2 - 2]
		var az := pts[i * 2 - 1]
		var dx := pts[i * 2] - ax
		var dz := pts[i * 2 + 1] - az
		var long := Vector2(dx, dz).length()
		if total + long > from and total < to:
			if out.is_empty():
				var t := clampf((from - total) / maxf(long, 0.001), 0.0, 1.0)
				out.append(ax + dx * t)
				out.append(az + dz * t)
			var e := clampf((to - total) / maxf(long, 0.001), 0.0, 1.0)
			out.append(ax + dx * e)
			out.append(az + dz * e)
		total += long
	return out if out.size() >= 4 else pts


# --- While driving ---

## How far along the way a place is, looking near where it was last. Metres from the start.
func progress(x: float, z: float) -> float:
	var n := gone.size()
	if n < 2:
		return 0.0
	var best := _search(x, z, maxi(_near - 12, 0), mini(_near + 40, n - 1))
	if best.x > 3600.0: # more than 60 m off: look everywhere, but only along stretches that come nearer
		if _stretches.is_empty():
			for from in range(0, n - 1, STRETCH):
				var around := Rect2(line[from * 2], line[from * 2 + 1], 0.0, 0.0)
				for i in range(from + 1, mini(from + STRETCH, n - 1) + 1):
					around = around.expand(Vector2(line[i * 2], line[i * 2 + 1]))
				_stretches.append(around)
		var here := Vector2(x, z)
		for k in _stretches.size():
			var b := _stretches[k]
			if here.distance_squared_to(here.clamp(b.position, b.end)) < best.x:
				var one := _search(x, z, k * STRETCH, mini((k + 1) * STRETCH, n - 1))
				if one.x < best.x:
					best = one
	_near = int(best.z)
	return best.y


func _search(x: float, z: float, from: int, to: int) -> Vector3:
	var best := Vector3(INF, 0.0, from)
	for i in range(from, to):
		var ax := line[i * 2]
		var az := line[i * 2 + 1]
		var d := Vector2(line[i * 2 + 2] - ax, line[i * 2 + 3] - az)
		var p := Vector2(x - ax, z - az)
		var t := clampf(p.dot(d) / maxf(d.length_squared(), 0.0001), 0.0, 1.0)
		var far := (p - d * t).length_squared()
		if far < best.x:
			best = Vector3(far, lerpf(gone[i], gone[i + 1], t), i)
	return best


## The next turn after so many metres, and the one after it. Empty when there is none.
func turn_after(metres: float, skip: int = 0) -> Dictionary:
	for t in turns:
		if float(t["at"]) > metres - 4.0:
			if skip <= 0:
				return t
			skip -= 1
	return {}


## Where the way is at so many metres.
func at(metres: float) -> Vector2:
	var i := clampi(gone.bsearch(metres), 1, maxi(gone.size() - 1, 1))
	if gone.size() < 2:
		return Vector2.ZERO
	var t := clampf((metres - gone[i - 1]) / maxf(gone[i] - gone[i - 1], 0.001), 0.0, 1.0)
	return Vector2(lerpf(line[i * 2 - 2], line[i * 2], t), lerpf(line[i * 2 - 1], line[i * 2 + 1], t))
