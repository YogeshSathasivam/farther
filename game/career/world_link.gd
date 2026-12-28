class_name WorldLink
extends RefCounted
## All that the career asks of the world, the map, the people and the vehicles, in one place.

var gen: WorldGen
var world: World # null in the menus: finding work needs only the generator
var nav: Navigator
var places: Places
var world_seed := 0
var _yards := {} # square of the map -> the fenced yards in and around it
var _home := {}
var _towns := {} # square of the map -> the settlement nearest to it
var _begins := {} # the same key -> whether that way sets off along its road or against it
var _ways := {} # kilometres by road that have been worked out already
var _lock := Mutex.new()


func _init(world_gen: WorldGen, in_world: World = null, navigator: Navigator = null) -> void:
	gen = world_gen
	world = in_world
	nav = navigator
	world_seed = int(gen.get_seed())
	places = world.places if world != null and world.places != null else Places.new(gen)


# --- Spots: places beside a road where something is picked up or brought ---

## What a job needs to know of a facility or a building: {x, z, name, kind, road, along, side}.
static func spot(f: Dictionary, name: String = "") -> Dictionary:
	return {"x": float(f["x"]), "z": float(f["z"]), "name": name if name != "" else String(f.get("name", "")), "kind": String(f.get("kind", "")) if f.get("kind") is String else "", "road": f["road"], "along": float(f["along"]), "side": int(f["side"]), "id": f.get("id", Vector3i.ZERO)}


## Work is only taken to roads that a car can get to.
func _reachable(f: Dictionary) -> bool:
	return (f["road"] as Vector3i) != Vector3i.ZERO or float(f["along"]) > 0.0


const STEEP := 0.13 # rise for each metre that a loaded lorry is still sent up


const STOP_AHEAD := 20.0 # metres from the middle of a bus at its stop to the mouth of the next junction, at least
const STOP_BEHIND := 9.0 # and to the one behind it
const STOP_MOVE := 14.0 # the most that a stop is moved from its shelter for that
const CLEAR := 13.0 # metres that a place at the kerb is kept from a junction
const CORNER := 26.0 # metres that a gate must be away from a junction to send lorries there

## Yards with a fence and one gate: metres from the end of the front to the middle of the gate.
const GATED := {"depot": 7.5, "bus_depot": 7.75}


## The gate of a yard: [a point inside, the gate, a point outside], from the middle of the world.
static func gate(f: Dictionary) -> PackedVector2Array:
	var yaw := float(f["yaw"])
	var out := Vector2(sin(yaw), cos(yaw))
	var along := Vector2(-out.y, out.x)
	var at := Vector2(float(f["x"]), float(f["z"])) + along * (float(f["w"]) * 0.5 - float(GATED[f["kind"]])) + out * float(f["d"]) * 0.5
	return PackedVector2Array([at - out * 15.0, at, at + out * 5.0])


## The yards within 130 m of a point and a few beyond. Looked up once for each square: this is asked several times a
## second, and the places of the world must not be worked out again for it.
func _yards_near(x: float, z: float) -> Array:
	var square := Vector2i(int(floor(x / 200.0)), int(floor(z / 200.0)))
	_lock.lock()
	var known: Variant = _yards.get(square)
	_lock.unlock()
	if known != null:
		return known
	if _must_not_wait() and not places.ready_around((square.x + 0.5) * 200.0, (square.y + 0.5) * 200.0, 275.0):
		# Not yet: a thread looks it up, and whoever asked asks again.
		if not _asking.has(square):
			_asking[square] = true
			world.jobs.add(-1e6, _yards_near.bind(x, z), func(_r: Variant) -> void: _asking.erase(square))
		return []
	var list := places.facilities_near((square.x + 0.5) * 200.0, (square.y + 0.5) * 200.0, 275.0, GATED.keys())
	_lock.lock()
	if _yards.size() > 4000:
		_yards.clear()
	_yards[square] = list
	_lock.unlock()
	return list


var _asking := {} # squares that a thread is looking up for the main one


func _must_not_wait() -> bool:
	return world != null and world.jobs != null and OS.get_thread_caller_id() == OS.get_main_thread_id()


## Whether yard_at can tell about a place. While it cannot, it says that there is no yard.
func yards_known(x: float, z: float) -> bool:
	var square := Vector2i(int(floor(x / 200.0)), int(floor(z / 200.0)))
	_lock.lock()
	var there := _yards.has(square)
	_lock.unlock()
	return there or places.ready_around((square.x + 0.5) * 200.0, (square.y + 0.5) * 200.0, 275.0)


## Looks up the yards round a place ahead of time. For a thread of its own.
func know_yards(x: float, z: float) -> void:
	for j in range(-1, 2):
		for i in range(-1, 2):
			_yards_near(x + i * 200.0, z + j * 200.0)


var _round := Vector2i(1 << 30, 0)


## Keeps the yards round the vehicle known, so that no step of the drive has to wait for them. Asked once a second.
func look_round(x: float, z: float) -> void:
	var square := Vector2i(int(floor(x / 200.0)), int(floor(z / 200.0)))
	if square != _round:
		_round = square
		world.jobs.add(3000.0, know_yards.bind(x, z), func(_r: Variant) -> void: pass)


## The yard that a point is in, or {}. past: metres that still count in front of its gate. Never holds up the main
## thread: where nothing is known of a place it says {} and looks it up, see yards_known.
func yard_at(x: float, z: float, past: float = 1.0) -> Dictionary:
	for f: Dictionary in _yards_near(x, z):
		var yaw := float(f["yaw"])
		var out := Vector2(sin(yaw), cos(yaw))
		var rel := Vector2(x - float(f["x"]), z - float(f["z"]))
		var deep := rel.dot(out)
		if deep > float(f["d"]) * -0.5 - 1.0 and deep < float(f["d"]) * 0.5 + past and absf(rel.dot(Vector2(-out.y, out.x))) < float(f["w"]) * 0.5:
			return f
	return {}


## The way out of the yard that a point is in, for autodrive; empty if it is in none. With a trailer it is a line that
## swings wide round the gate post, of which only the piece just ahead is given: [the nearest point, one to steer for].
func way_out(x: float, z: float, v: Vehicle = null, anew: bool = false) -> PackedVector2Array:
	var here := Vector2(x, z)
	if anew and absf(v.speed) < 0.5 and here.distance_to(_way_from) > 0.5: # driven by hand: from wherever it stands last
		_way = PackedVector2Array()
	if v == null or v.trailer == null:
		_way = PackedVector2Array()
		var f := yard_at(x, z)
		return gate(f) if not f.is_empty() else _way
	if _way.is_empty():
		var f := yard_at(x, z)
		if f.is_empty():
			return _way
		_way = _way_with_trailer(f, here, Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).normalized())
		_way_from = here
		_way_route = nav.route if nav != null else []
		_way_at = 0
	elif _way_at < _way.size() - 46 - int(OVER_BY.x) - 14 and nav != null and nav.has_route and not is_same(nav.route, _way_route):
		# The way through the town was known only a moment later: the turn may have to go to the other side. What leads to
		# the gate stays as it is, or a lorry that is half round its bend would begin another one.
		var f := yard_at(x, z)
		_way_route = nav.route
		if not f.is_empty():
			var fresh := _way_with_trailer(f, here, Vector2.ZERO)
			var out := (gate(f)[2] - gate(f)[1]).normalized()
			var till := _way.size() - 1
			while till > 0 and (gate(f)[1] - _way[till]).dot(out) < OVER_BY.x - 1.0:
				till -= 1
			for i in fresh.size():
				if (gate(f)[1] - fresh[i]).dot(out) < OVER_BY.x - 1.0:
					_way = _way.slice(0, till + 1) + fresh.slice(i)
					break
	var near := INF
	for i in range(_way_at, mini(_way_at + 60, _way.size())):
		var d := _way[i].distance_squared_to(here)
		if d < near:
			near = d
			_way_at = i
	# On the road: done as soon as lorry and trailer are in line with it.
	var on := (_way[-1] - _way[-2]).normalized()
	var nose := v.global_transform.basis.z
	var tail := v.trailer.global_transform.basis.z
	var lined := Vector2(-nose.x, -nose.z).dot(on) > 0.97 and Vector2(-tail.x, -tail.z).dot(on) > 0.86
	if near > 40.0 * 40.0 or _way_at > _way.size() - 10 or (_way_at > _way.size() - 46 and lined):
		_way = PackedVector2Array()
		return _way
	return PackedVector2Array([_way[_way_at], _way[mini(_way_at + 7, _way.size() - 1)]])


var _way := PackedVector2Array() # a point for every metre
var _way_at := 0
var _way_from := Vector2.INF
var _way_route: Array = [] # the route it was made for

const SWING := 6.5 # metres: the turn of a lorry's front out of a gate


## From where the lorry stands to the road, a point for every metre. The trailer cuts every corner, so it goes straight
## out of the bay first, over to the gate in a wide S, straight again, and only turns with its front in the street.
## turn: to one side of the street whatever the route says, for tests.
func _way_with_trailer(f: Dictionary, here: Vector2, nose: Vector2, turn: float = 0.0) -> PackedVector2Array:
	var g := gate(f)
	var out := (g[2] - g[1]).normalized()
	var along := Vector2(-out.y, out.x) * RoadCursor.side # to the right of whoever comes out: the way of the near lane
	var middle := 9.0
	var half := 3.75
	var hit := gen.nearest_road(g[2].x, g[2].y, 60.0)
	if hit.get("found", false):
		middle = clampf((Vector2(float(hit["x"]), float(hit["z"])) - g[1]).dot(out), 3.5, 30.0)
		half = float(hit["half_width"])
		var t := Vector2(float(hit["tx"]), float(hit["tz"]))
		if nav != null and nav.has_route and not nav.route.is_empty() and nav.route[0]["key"] == hit["key"]:
			t = t if nav.route[0]["forward"] else -t
			along = along if t.dot(along) > 0.0 else -along
	if turn != 0.0: # asked for one side: 1 is to the right of the gate as gate() measures
		along = Vector2(-out.y, out.x) * turn
	# Out on the side away from the turn, with the front nearly over to the far kerb, and back to the own lane from there.
	# The numbers come from working out the swept ground for every width of street and every distance of it: the less
	# room there is, the wider the swing. tests/lorry_yards_test.gd measures all yards with them.
	var near_side := along.dot(Vector2(-out.y, out.x) * RoadCursor.side) > 0.0
	var room := middle + half
	var from := g[1] - along * clampf(2.75 - 0.36 * (room - 7.0), 0.25, 2.75)
	var deep := room - clampf(1.0 + 0.38 * (room - 7.0), 1.0, 4.0) # how far out the turn ends
	var lane := middle + clampf(half - 2.2, 1.0, 4.0) * (-1.0 if near_side else 1.0) # out to the own lane
	var pts := PackedVector2Array()
	var begun := -24
	if nose.dot(out) > 0.85:
		# As long a straight before the gate as goes without a sharp S, so that the trailer has come into line there.
		for before: float in [18.0, 15.0, 13.5, OVER_BY.x]:
			pts = _over_to(from - out * before, out, here, 50.0 if before > 16.0 else (65.0 if before > OVER_BY.x else 86.0))
			if not pts.is_empty():
				begun = -int(before)
				break
	for i in range(begun, int(deep - SWING) + 1):
		pts.append(from + out * float(i))
	var hub := from + out * (deep - SWING) + along * SWING
	for i in range(1, 14):
		var a := PI * 0.5 * i / 14.0
		pts.append(hub - along * cos(a) * SWING + out * sin(a) * SWING)
	for i in 46:
		var p := hub + out * SWING + along * float(i)
		pts.append(p - out * ((deep - lane) * smoothstep(0.0, 24.0, float(i)) - _strays(p, g[1], out, middle, hit)))
	return pts


## How much further out than at the gate the middle of a street is beside a point: it may bend. 0 where another one begins.
func _strays(p: Vector2, gate_at: Vector2, out: Vector2, middle: float, at_gate: Dictionary) -> float:
	var hit := gen.nearest_road(p.x, p.y, 30.0)
	if not hit.get("found", false) or not at_gate.get("found", false) or hit["key"] != at_gate["key"]:
		return 0.0
	var here := Vector2(float(hit["x"]), float(hit["z"]))
	var way := Vector2(float(hit["tx"]), float(hit["tz"]))
	if absf(way.cross(out)) < 0.5:
		return 0.0
	# Where its line crosses the line through the point, straight out.
	var t := (p - here).cross(out) / way.cross(out)
	return (here + way * t - gate_at).dot(out) - middle


## The bays of a depot that a trailer can be brought to and fetched from: the four nearest to the gate. From the others a
## lorry would have to cross the yard at a right angle, with no room to straighten up before the gate.
static func lorry_bays(f: Dictionary) -> Array:
	var at := gate(f)[1]
	var bays: Array = (f.get("bays", []) as Array).duplicate()
	bays.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return Vector2(float(a["x"]), float(a["z"])).distance_squared_to(at) < Vector2(float(b["x"]), float(b["z"])).distance_squared_to(at))
	return bays.slice(0, 4)


## The way in at a gate for a lorry with a trailer that comes along the street in this direction: a point for every
## metre from 40 m before it. It swings out over the street first, or the trailer takes the gate post with it.
func way_in(f: Dictionary, coming: Vector2) -> PackedVector2Array:
	var g := gate(f)
	var out := (g[2] - g[1]).normalized()
	var over := Vector2(-out.y, out.x)
	over = over if over.dot(coming) > 0.0 else -over
	var middle := 9.0
	var half := 3.75
	var hit := gen.nearest_road(g[2].x, g[2].y, 60.0)
	if hit.get("found", false):
		middle = clampf((Vector2(float(hit["x"]), float(hit["z"])) - g[1]).dot(out), 3.5, 30.0)
		half = float(hit["half_width"])
	var room := middle + half
	var near_side := (Vector2(-over.y, over.x) * RoadCursor.side).dot(out) < 0.0
	var lane := middle + clampf(half - 2.2, 1.0, 4.0) * (-1.0 if near_side else 1.0)
	var line := room - clampf(1.6 + 0.2 * (room - 7.5), 1.6, 3.1) # or the tail hangs over the far kerb where the street bends
	var goal := g[1] + over * clampf(2.3 - 0.24 * (room - 7.5), 0.5, 2.6)
	var pts := PackedVector2Array()
	for i in range(-40, -int(SWING)):
		var p := goal + over * float(i)
		pts.append(p + out * (lerpf(lane, line, smoothstep(-34.0, -SWING - 5.0, float(i))) + _strays(p + out * middle, g[1], out, middle, hit)))
	var hub := goal - over * SWING + out * (line - SWING)
	for i in range(0, 14):
		var a := PI * 0.5 * i / 13.0
		pts.append(hub + over * sin(a) * SWING + out * cos(a) * SWING)
	for i in range(1, 36):
		pts.append(goal + out * (line - SWING - i))
	return pts


const OVER_BY := Vector2(12.0, 6.0) # metres: straight before the gate at least, and straight out of the bay
const BEND := 10.0 # metres: how tight the S is


## From a place in the yard over to another one, facing out in both, turning by so many degrees at most on the way. Empty
## if there is no room for it.
func _over_to(from: Vector2, out: Vector2, here: Vector2, most: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var over := Vector2(-out.y, out.x)
	var aside := (from - here).dot(over)
	var ahead := (from - here).dot(out)
	if absf(aside) < 0.5:
		return pts
	over *= signf(aside)
	aside = absf(aside)
	# Two bends the same way round by the same angle, with a straight between them.
	for first: float in [OVER_BY.y, OVER_BY.y * 0.5, 0.0]:
		var room := ahead - first
		for i in range(1, int(most)):
			var a := deg_to_rad(float(i))
			var line := (room - 2.0 * BEND * sin(a)) / cos(a)
			if line < 0.0:
				break
			if 2.0 * BEND * (1.0 - cos(a)) + line * sin(a) < aside:
				continue
			var all := 2.0 * BEND * a + line
			var p := here
			for k in int(first):
				pts.append(here + out * float(k))
			p = here + out * first
			var n := int(ceil(all))
			var step := all / n
			for k in n:
				pts.append(p)
				var gone := (k + 0.5) * step
				var turned := minf(gone / BEND, a) if gone < BEND * a + line else maxf(a - (gone - BEND * a - line) / BEND, 0.0)
				p += (out * cos(turned) + over * sin(turned)) * step
			return pts
	return pts


## Points somebody who comes out of a gate, square to the road, the way that the route goes. By where the nose points
## alone it would be anybody's guess.
func face_route(c: RoadCursor) -> void:
	if nav == null or not nav.has_route or nav.route.is_empty():
		return
	var first: Dictionary = nav.route[maxi(nav.leg, 0)]
	if not world.roads.roads.has(first["key"]):
		return
	var p := nav.vehicle.global_position
	var hit := gen.nearest_road(p.x + world.origin_x, p.z + world.origin_z, 40.0)
	if not hit.get("found", false) or hit["key"] != first["key"]:
		return
	c.key = first["key"]
	c.idx = float(hit["index"]) + float(hit["t"])
	c.forward = first["forward"]
	c.choices.clear()


static func _gate_along(f: Dictionary) -> float:
	return maxf(float(f["along"]) + int(f["side"]) * (float(f["w"]) * 0.5 - float(GATED[f["kind"]])), 0.0)


## Whether a yard has its gate right beside a junction: there a lorry has no room to turn, and lights may stand in the way.
func _at_a_corner(f: Dictionary) -> bool:
	if not GATED.has(f.get("kind", "")):
		return false
	var k: Vector3i = f["road"]
	var g := _gate_along(f)
	return g < CORNER or g > float(gen.get_road(k.x, k.y, k.z).get("length", INF)) - CORNER


func facility_spots(x: float, z: float, reach: float, kinds: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f: Dictionary in places.facilities_near(x, z, reach, kinds):
		if _reachable(f) and not _at_a_corner(f):
			var s := spot(f)
			if GATED.has(s["kind"]):
				# One drives to the gate, which is not in the middle.
				var g := gate(f)
				s["x"] = g[1].x
				s["z"] = g[1].y
				s["along"] = _gate_along(f)
			if s["kind"] == "bus_stop" and not _off_the_corner(s):
				continue
			s["dist"] = f["dist"]
			s["town"] = near_town(float(f["x"]), float(f["z"]))
			out.append(s)
	return out


## Moves a bus stop back from the junctions of its street: from the kerb a bus needs room to swing out before it turns,
## and lights stand at the corner. False where that is too far from its shelter, or the street too short.
func _off_the_corner(s: Dictionary) -> bool:
	var k: Vector3i = s["road"]
	var d := gen.get_road(k.x, k.y, k.z)
	var pts: PackedFloat64Array = d["points"]
	var length := 0.0
	for i in range(1, pts.size() / 2):
		length += Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length()
	var forward := int(s["side"]) * RoadCursor.side > 0.0
	var from := float(d["a_radius"]) + (STOP_BEHIND if forward else STOP_AHEAD)
	var to := length - float(d["b_radius"]) - (STOP_AHEAD if forward else STOP_BEHIND)
	if from > to:
		return false
	var by := clampf(float(s["along"]), from, to) - float(s["along"])
	if absf(by) > STOP_MOVE:
		return false
	var left := float(s["along"])
	for i in range(1, pts.size() / 2):
		var step := Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1])
		left -= step.length()
		if left <= 0.0 or i == pts.size() / 2 - 1:
			var go := step.normalized() * by
			s["x"] = float(s["x"]) + go.x
			s["z"] = float(s["z"]) + go.y
			break
	s["along"] = float(s["along"]) + by
	return true


## A building where somebody lives or works, between two distances from here, or {}. Always the same one for the same numbers.
func address(rng: RandomNumberGenerator, x: float, z: float, least: float, most: float) -> Dictionary:
	var towns: Array = []
	for p: Dictionary in places.places_near(x, z, most + 600.0):
		var r := float(p.get("radius", 300.0))
		if float(p["dist"]) - r < most and float(p["dist"]) + r > least:
			towns.append(p)
	for go in 8:
		if towns.is_empty():
			return {}
		var town: Dictionary = towns[rng.randi() % towns.size()]
		var lots: Array = places.cell(town["cell"])["lots"]
		for again in 10:
			if lots.is_empty():
				break
			var l: Dictionary = lots[rng.randi() % lots.size()]
			var d := Vector2(float(l["x"]) - x, float(l["z"]) - z).length()
			if d < least or d > most or not _lived_in(l) or not _reachable(l):
				continue
			var s := spot(l, address_name(l, String(town["name"])))
			s["town"] = town["name"]
			s["dist"] = d
			return s
	return {}


## Buildings of some uses near a point, such as shops or churches, nearest first.
func lot_spots(x: float, z: float, reach: float, uses: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in places.places_near(x, z, reach + 1500.0):
		for l: Dictionary in places.cell(p["cell"])["lots"]:
			if not uses.has(int(l.get("use", 0))) or not _reachable(l):
				continue
			var d := Vector2(float(l["x"]) - x, float(l["z"]) - z).length()
			if d > reach or out.any(func(o: Dictionary) -> bool: return is_equal_approx(o["x"], float(l["x"])) and is_equal_approx(o["z"], float(l["z"]))):
				continue
			var s := spot(l, _lot_name(l, String(p["name"])))
			s["kind"] = "shop" if int(l["use"]) == LotUse.SHOP else ""
			s["town"] = p["name"]
			s["dist"] = d
			out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


func _lot_name(lot: Dictionary, town: String) -> String:
	var road := String(places.road_name(lot["road"]))
	var what: String = {LotUse.SHOP: "the shop", LotUse.SCHOOL: "the school", LotUse.CHURCH: "the church", LotUse.HOTEL: "the hotel", LotUse.HALL: "the town hall", LotUse.STADIUM: "the stadium"}.get(int(lot["use"]), "")
	if what == "":
		return address_name(lot, town)
	return "%s in %s, %s" % [what, road, town] if road != "" else "%s in %s" % [what, town]


static func _lived_in(lot: Dictionary) -> bool:
	return int(lot.get("use", 0)) <= 11 or int(lot.get("use", 0)) in [13, 24]


func address_name(lot: Dictionary, town: String) -> String:
	var road := String(places.road_name(lot["road"]))
	var number := int(float(lot["along"]) / 9.0) * 2 + (1 if int(lot["side"]) < 0 else 2)
	return "%d %s, %s" % [number, road, town] if road != "" else "%d %s" % [number, town]


## Where careers begin in this world. Worked out once.
func home() -> Dictionary:
	_lock.lock()
	var known := _home
	_lock.unlock()
	if known.is_empty():
		known = first_spot()
		_lock.lock()
		_home = known
		_lock.unlock()
	return known


func town_at(x: float, z: float) -> String:
	var p: Dictionary = places.place_near(x, z)
	return String(p.get("name", ""))


## Where a new career begins: at the roadside by a depot or a filling station of the nearest town, {x, z, fx, fz} or {}.
func first_spot() -> Dictionary:
	for reach: float in [6000.0, 15000.0, 30000.0]:
		for f: Dictionary in places.facilities_near(0.0, 0.0, reach, ["depot", "fuel", "station", "services"]):
			if not _reachable(f):
				continue
			var key: Vector3i = f["road"]
			var r := gen.get_road(key.x, key.y, key.z)
			if not r.get("exists", false):
				continue
			var pts: PackedFloat64Array = r["points"]
			var left := float(f["along"])
			for i in range(1, pts.size() / 2):
				var step := Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1])
				if step.length() >= left or i == pts.size() / 2 - 1:
					var way := step.normalized() * (1.0 if int(f["side"]) * RoadCursor.side > 0.0 else -1.0)
					return {"x": pts[i * 2 - 2] + step.normalized().x * left, "z": pts[i * 2 - 1] + step.normalized().y * left, "fx": way.x, "fz": way.y}
				left -= step.length()
	return {}


## The settlement nearest to a point, for telling where something is.
func near_town(x: float, z: float) -> String:
	var at := Vector2i(int(floor(x / 250.0)), int(floor(z / 250.0)))
	_lock.lock()
	var known: Variant = _towns.get(at)
	_lock.unlock()
	if known != null:
		return known
	var list: Array = places.places_near((at.x + 0.5) * 250.0, (at.y + 0.5) * 250.0, 7000.0)
	var name := String(list[0]["name"]) if not list.is_empty() else ""
	_lock.lock()
	_towns[at] = name
	_lock.unlock()
	return name


## A place's name with its town. Firms, hospitals and stations of one name are found in several towns.
static func full_name(s: Dictionary) -> String:
	var town := String(s.get("town", ""))
	var name := String(s["name"])
	return name if town == "" or town in name else "%s, %s" % [name, town]


# --- The way there ---

## Asks for the way to a spot. profile: car, bus or truck.
func go(s: Dictionary, profile: String = "car") -> void:
	if nav == null:
		return
	nav.failed = ""
	var to := s.duplicate()
	to["profile"] = profile
	if profile == "bus":
		to["reach"] = 6.0 # going past the stop on the other side of the street is not being there
	nav.yard = {}
	var p := nav.vehicle.global_position
	var f := yard_at(p.x + world.origin_x, p.z + world.origin_z)
	if not f.is_empty():
		nav.yard = {"road": f["road"], "along": _gate_along(f)}
	world.jobs.add(2500.0, know_yards.bind(float(s["x"]), float(s["z"])), func(_r: Variant) -> void: pass)
	nav.go_to_point(to)


## Kilometres by road from one spot to another, or -1 if no road leads there. Takes a while: not for the main thread.
## either: one may set off in both directions, as out of a gate. strict: no way counts on which something big would
## have to turn round in the street. A "lorry" is a truck with a trailer, which is not sent up steep hills either.
func road_km(a: Dictionary, b: Dictionary, profile: String = "car", either: bool = false, strict: bool = true) -> float:
	# The same ways are asked for again and again while lines and offers are put together.
	var id := _way_id(a, b, profile, either, strict)
	_lock.lock()
	var known: Variant = _ways.get(id)
	_lock.unlock()
	if known != null:
		return known
	var km := _measure(a, b, profile, either, strict)
	_lock.lock()
	if _ways.size() > 6000:
		_ways.clear()
		_begins.clear()
	_ways[id] = km
	_lock.unlock()
	return km


static func _way_id(a: Dictionary, b: Dictionary, profile: String, either: bool, strict: bool) -> int:
	return hash([a["road"], a["along"], a["side"], b["road"], b["along"], b["side"], profile, either, strict, GATED.has(a.get("kind", ""))])


## Which way one faces, {fx, fz}, who sets off from here on the way that road_km has measured from here in either
## direction. {} if it has not.
func facing(here: Dictionary, to: Dictionary, profile: String, strict: bool) -> Dictionary:
	road_km(here, to, profile, true, strict)
	_lock.lock()
	var forward: Variant = _begins.get(_way_id(here, to, profile, true, strict))
	_lock.unlock()
	if forward == null:
		return {}
	var k: Vector3i = here["road"]
	var pts: PackedFloat64Array = gen.get_road(k.x, k.y, k.z)["points"]
	var left := float(here["along"])
	var step := Vector2.ZERO
	for i in range(1, pts.size() / 2):
		step = Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1])
		left -= step.length()
		if left <= 0.0:
			break
	step = step.normalized() * (1.0 if forward else -1.0)
	return {"fx": step.x, "fz": step.y}


func _measure(a: Dictionary, b: Dictionary, profile: String, either: bool, strict: bool) -> float:
	var from: Vector3i = a["road"]
	var at := float(a["along"])
	var forward := int(a["side"]) * RoadCursor.side > 0.0
	var side := int(b["side"]) * int(RoadCursor.side)
	var turn := 45.0 if profile == "car" else 600.0
	if either or GATED.has(a.get("kind", "")):
		turn = 0.0
	var way := gen.plan_route(from, at, forward, b["road"], float(b["along"]), side, Vector3i(0, 0, -1), int(Navigator.PROFILES["truck" if profile == "lorry" else profile]), turn, RoadCursor.side)
	if way.has("error") or (way.get("legs", []) as Array).is_empty():
		return -1.0
	if profile == "lorry" and maxf(float(way.get("climb", 0.0)), float(way.get("drop", 0.0))) > STEEP:
		return -1.0
	# A bus stops on the side of the street where its stop is.
	if profile == "bus" and bool((way["legs"] as Array)[-1]["forward"]) != (side > 0):
		return -1.0
	if strict and profile != "car":
		# Nor does it set off the other way than it stands at the kerb.
		if turn > 0.0 and bool((way["legs"] as Array)[0]["forward"]) != forward:
			return -1.0
		var last := Vector3i(0, 0, -1)
		for leg: Dictionary in way["legs"]:
			if leg["key"] == last:
				return -1.0
			last = leg["key"]
	var first: Dictionary = way["legs"][0]
	_lock.lock()
	_begins[_way_id(a, b, profile, either, strict)] = bool(first["forward"])
	_lock.unlock()
	var begun := at if first["forward"] else float(first["length"]) - at
	return maxf(float(way["length"]) - float(way["past"]) - begun, 0.0) / 1000.0


## Kilometres of a way through several spots, or -1.
func way_km(spots: Array, profile: String = "car") -> float:
	var sum := 0.0
	for i in range(1, spots.size()):
		var one := road_km(spots[i - 1], spots[i], profile)
		if one < 0.0:
			return -1.0
		sum += one
	return sum


## The road beside any point as the start of a way, or {}.
func on_road(x: float, z: float) -> Dictionary:
	var hit := gen.nearest_road(x, z, 1500.0)
	if not hit.get("found", false):
		return {}
	var key: Vector3i = hit["key"]
	var pts: PackedFloat64Array = gen.get_road(key.x, key.y, key.z)["points"]
	var gone := 0.0
	for i in int(hit["index"]):
		gone += Vector2(pts[i * 2 + 2] - pts[i * 2], pts[i * 2 + 3] - pts[i * 2 + 1]).length()
	return {"x": x, "z": z, "road": key, "along": gone + float(hit["t"]) * 6.0, "side": 1}


## Seconds a driver in no hurry takes for a way of so many kilometres.
static func drive_time(km: float, heavy: bool = false) -> float:
	return km / (46.0 if heavy else 52.0) * 3600.0 + 25.0


# --- Standing at the side of the road ---

## Where to stand beside a spot when coming along its road one way: {at (in the scene), fwd, right, ready}.
## Not ready while that road is still far off. width is that of the vehicle.
func kerb(s: Dictionary, forward: bool, width: float) -> Dictionary:
	var c := RoadCursor.new()
	c.roads = world.roads
	c.key = s["road"]
	c.forward = forward
	if not c.valid():
		return {"ready": false}
	# Not in the mouth of a junction, where nobody may stop and lights stand: a house on a corner is served from beside it.
	var d := c.data()
	var room := 4.0 if s.get("kind", "") == "bus_stop" else CLEAR
	var from := float(d.get("a_radius", 0.0)) + room if room > 4.0 else room
	var to := c.length() - (float(d.get("b_radius", 0.0)) + room if room > 4.0 else room)
	c.set_along(clampf(float(s["along"]), from, to) if from < to else c.length() * 0.5)
	var fwd := c.tangent()
	var side := RoadCursor.side
	var off := side * kerb_shift(c, width)
	return {"ready": true, "at": c.lane_point(off), "fwd": fwd, "right": Vector3(-fwd.z, 0.0, fwd.x) * side, "edge": c.lane_point(side * (_edge(c) + 1.2)), "shift": off, "along": c.along()}


## From the middle of the road to the kerb, with the strip where cars park.
static func _edge(c: RoadCursor) -> float:
	return c.half_width() + float(c.data().get("park", 0.0))


## Takes away the cars that the town parked near a line between two points, all but those in keep. They come back
## with the town another time.
func clear_parked(a: Vector3, b: Vector3, reach: float, keep: Array = []) -> void:
	var t: Traffic = world.traffic
	if t == null:
		return
	var way := b - a
	for car: TrafficCar in t.cars.duplicate():
		if not is_instance_valid(car) or car.temporary or keep.has(car):
			continue
		var p := car.global_position - a
		var along := clampf(p.dot(way) / maxf(way.length_squared(), 1.0), 0.0, 1.0)
		if (p - way * along).length() < reach:
			t.remove(car)
			if world.towns != null:
				world.towns.set("parked_count", int(world.towns.get("parked_count")) - 1)


## From the middle of the road to the middle of a vehicle that stands at its edge.
static func kerb_shift(c: RoadCursor, width: float) -> float:
	return maxf(_edge(c) - width * 0.5 - 0.35, 0.0)


func scene(x: float, z: float, up: float = 0.0) -> Vector3:
	var p := Vector3(x - world.origin_x, 0.0, z - world.origin_z)
	p.y = world.ground_at(p) + up
	return p


func world_xz(p: Vector3) -> Vector2:
	return Vector2(p.x + world.origin_x, p.z + world.origin_z)


## The lights at a junction for somebody coming along a road: 0 red, 1 amber, 2 green, -1 none.
func light(node: Vector3i, key: Vector3i) -> int:
	var t: Traffic = world.traffic
	if t == null:
		return -1
	var s := t.signal_state(node, key)
	return -1 if s < 0 else (0 if s == Traffic.SIG_RED else (1 if s == Traffic.SIG_AMBER else 2))


# --- People ---

## Somebody who waits at the roadside. Everything asked of them also works if nobody can be shown.
func person(parent: Node, at: Vector3, facing: Vector3, look_seed: int) -> Rider:
	var r := Rider.new()
	parent.add_child(r)
	r.appear(world, at, facing, look_seed)
	return r


# --- Vehicles ---

## Where people get in: {name, step (in the vehicle)}, on the side of the kerb. which: 0 the first, 1 the second.
static func door(v: Vehicle, which: int = 0) -> Dictionary:
	var side := 1 if RoadCursor.side > 0.0 else -1
	var found: Array[Dictionary] = []
	for d: Dictionary in v.spec.get("doors", []):
		if int(d["side"]) == side and String(d["name"]) != "driver":
			found.append(d)
	# In a car people like to sit in the back.
	if v.spec.get("category", "car") != "bus":
		found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["name"]).begins_with("rear") and not String(b["name"]).begins_with("rear"))
	if not found.is_empty():
		return found[which % found.size()]
	var long := float(v.spec["length"])
	var z := -long * 0.36 if long > 8.0 else 0.5
	if which > 0:
		z = 0.4 if long > 8.0 else z
	return {"name": "", "side": side, "kind": "none", "step": Vector3(side * (float(v.spec["width"]) * 0.5 + 0.55), 0.0, z)}


## Opens or closes doors, if this vehicle has any that move. name "" is all of them.
static func doors(visual: VehicleVisual, name: String, on: bool) -> void:
	var d: Object = visual.get("doors") if visual != null and "doors" in visual else null
	if d == null:
		return
	if name == "" and d.has_method("open_all"):
		d.call("open_all", on)
	elif d.has_method("open"):
		d.call("open", name, on)
