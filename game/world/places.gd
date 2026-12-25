class_name Places
extends RefCounted
## The one way to ask what is where: settlements, facilities, addresses and the
## names of streets. Works on any thread and for any part of the world, seen or not.

static var side := 1.0 # 1 where people drive on the right, as RoadCursor.side: that script needs the whole world, this one must load without it
const CELL := 3000.0
const SPILL := 1700.0 # metres that a town reaches out of the cell it belongs to
const KEEP := 160 # cells kept on hand

const FIRST := ["Mill", "Church", "Station", "Market", "Bridge", "School", "Garden", "Castle", "River", "Forest", "Orchard", "Meadow", "Chapel", "Linden", "Birch", "Oak", "Elm", "Maple", "Willow", "Rose", "Poplar", "Harbour", "Weaver", "Cooper", "Smith", "Baker", "Potter", "Tanner", "Saddler", "Mason", "Miller", "Abbey", "Priory", "Quarry", "Spring", "Brook", "Hill", "Valley", "Sunny", "Long", "Silver", "Copper", "Kestrel", "Heron", "Swallow", "Lark", "Fox", "Hazel", "Juniper", "Laurel", "Juno", "Tower", "Granary", "Windmill", "Ferry", "Cloister", "Bell", "Lantern", "Marble", "Amber"]
const BIG := ["Avenue", "Avenue", "Road", "Boulevard", "Way"]
const SMALL := ["Street", "Street", "Street", "Road", "Lane"]
const TINY := ["Lane", "Close", "Close", "Row", "Walk", "Court"]
const WORKS := ["Works Road", "Factory Road", "Dock Road", "Canal Road", "Depot Way", "Foundry Road", "Mill Road", "Power Road", "Trade Way", "Cable Street", "Forge Road", "Timber Road"]
## Firms, all made up: no name here may belong to a real company in transport, fuel or charging.
## Those of a haulier begin with a word that no other one begins with (Folk knows them by it).
const HAULIERS := ["Northwater Freight", "Tamber Logistics", "Velmor Haulage", "Brindlow Cargo", "Eskerby Freight", "Dunmarrow Haulage", "Tarnholt Logistics", "Harlowen Cargo", "Pellmoor Freight", "Odderby Haulage", "Calwen Logistics", "Sandrill Cargo"]
## What the building kit writes on places, by the first of four signs in tools/art/build_signs.py.
const SIGNS := {
	0: ["The Copper Kettle", "Mill Lane Coffee", "Hazel & Rye", "Little Finch"],
	28: ["Saffron Yard", "La Pioppa", "The Salted Plum", "Ember & Oak"],
	68: ["Larkfield Hospital", "Marrowdale Hospital", "St Orla's Hospital", "Fernhill Hospital"],
	72: ["Central Station", "Mill Road Station", "Old Town Station", "Riverside Station"],
	88: ["Tamber Logistics", "Velmor Haulage", "Brindlow Cargo", "Eskerby Freight"],
	92: ["Flint", "Greenway", "Bluefinch", "Ambergo"],
	96: ["Hollin Moor Services", "Three Counties Services", "Westering Services", "Long Reach Services"],
	100: ["Townline Buses", "Quilloway Buses", "Lower Dale Buses", "Crossfields Coaches"],
	112: ["Car Park", "Market Street Car Park", "Park & Walk", "Old Mill Car Park"],
}

var gen: WorldGen
var _seed := 0
var _cells: Dictionary = {} # Vector2i -> {places, facilities, lots, names}
var _order: Array[Vector2i] = []
var _lock := Mutex.new()


func _init(world_gen: WorldGen) -> void:
	gen = world_gen
	_seed = int(gen.get_seed())


static func place_name(world_seed: int, cell: Vector2i, slot: int) -> String:
	return PlaceNames.name_for(world_seed + slot * 7919, cell)


## The name of a street in a settlement, from its number there. to is where a road from outside leads.
static func street_name(world_seed: int, cell: Vector2i, slot: int, number: int, rank: int, district: int, to: String) -> String:
	if number <= 0:
		return ""
	if number >= 100000:
		if district == 2 or district == 3 or district == 4:
			return ["High Street", "Market Street", "Main Street", "King Street"][absi(hash([world_seed, cell, slot, number])) % 4]
		return to + " Road" if to != "" else ""
	var h := absi(hash(Vector4i(world_seed, cell.x * 8 + slot, cell.y, number)))
	if rank == 1:
		return ["Ring Road", "Ringway", "Circular Road"][absi(hash([world_seed, cell])) % 3]
	if district == 7:
		return WORKS[h % WORKS.size()]
	var ends: Array = BIG if rank == 2 else (TINY if rank == 4 else SMALL)
	return "%s %s" % [FIRST[h % FIRST.size()], ends[(h / 97) % ends.size()]]


## The first number of the dice that the building kit throws for a lot (seed of Site in kit_parts.h). It chooses the sign
## there, so that the map can say what the sign does.
static func _dice(lot_seed: int) -> int:
	var z := lot_seed * -0x61C8864680B583EB + 12345 - 0x61C8864680B583EB
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -0x40A7B892E31B1A47
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -0x6B2FB644ECCEEE15
	z = z ^ ((z >> 31) & 0x1FFFFFFFF)
	return 1 + ((z >> 33) & 0x7FFFFFFF) % 254


## Adds names to what get_cell gave. Used for every cell, whoever asks first.
static func with_names(world_seed: int, cell: Vector2i, d: Dictionary) -> Dictionary:
	for p: Dictionary in d["places"]:
		p["name"] = place_name(world_seed, cell, int(p["slot"]))
	for f: Dictionary in d["facilities"]:
		var id: Vector3i = f["id"]
		var town := place_name(world_seed, cell, id.z / 8192)
		var kind := int(f["use"])
		var pick := _dice(absi(int(f["seed"])))
		f["kind"] = LotUse.kind_name(kind)
		match kind:
			LotUse.STATION:
				f["name"] = SIGNS[72][pick & 3]
			LotUse.HOSPITAL:
				f["name"] = SIGNS[68][pick & 3]
			LotUse.BUS_DEPOT:
				f["name"] = SIGNS[100][pick & 3]
			LotUse.DEPOT:
				f["name"] = SIGNS[88][pick & 3]
			LotUse.FUEL:
				f["name"] = SIGNS[92][pick & 3] + " Fuel"
			LotUse.CAFE:
				f["name"] = SIGNS[28 if pick & 4 else 0][pick & 3]
			LotUse.CAR_PARK:
				f["name"] = SIGNS[112][pick & 3] if pick & 3 else town + " Car Park"
			LotUse.TAXI_RANK:
				f["name"] = town + " Taxi Rank"
			LotUse.SERVICES:
				f["name"] = SIGNS[96][pick & 3]
			_:
				f["name"] = town
	# A car park at motorway services is part of them. The settlements of motorways have numbers from 6 on.
	for f: Dictionary in d["facilities"]:
		if int(f["use"]) != LotUse.CAR_PARK or (f["id"] as Vector3i).z < 6 * 8192:
			continue
		var least := 200.0
		for other: Dictionary in d["facilities"]:
			var far := Vector2(float(other["x"]) - float(f["x"]), float(other["z"]) - float(f["z"])).length()
			if int(other["use"]) == LotUse.SERVICES and far < least:
				least = far
				f["name"] = String(other["name"]) + ", car park"
	return d


## What a cell holds. Never change what this returns.
func cell(c: Vector2i) -> Dictionary:
	_lock.lock()
	var known: Dictionary = _cells.get(c, {})
	_lock.unlock()
	if not known.is_empty():
		return known
	var d := with_names(_seed, c, gen.get_cell(c.x, c.y))
	keep(c, d)
	return d


## Takes in a cell that the road streamer has loaded, so that it is not worked out twice.
func keep(c: Vector2i, d: Dictionary) -> void:
	_lock.lock()
	if not _cells.has(c):
		_cells[c] = d
		_order.append(c)
		if _order.size() > KEEP:
			_cells.erase(_order.pop_front())
	_lock.unlock()


func _around(x: float, z: float, reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if reach < 4000.0:
		reach += SPILL # or whatever stands close by would be missed when its town belongs to the cell next door
	for j in range(int(floor((z - reach) / CELL)), int(floor((z + reach) / CELL)) + 1):
		for i in range(int(floor((x - reach) / CELL)), int(floor((x + reach) / CELL)) + 1):
			out.append(cell(Vector2i(i, j)))
	return out


## Whether all that a search round a point needs is known already, so that asking for it costs nothing. If not, the
## search takes up to half a second: then it is work for a thread, never for the main one.
func ready_around(x: float, z: float, reach: float) -> bool:
	if reach < 4000.0:
		reach += SPILL
	_lock.lock()
	var all := true
	for j in range(int(floor((z - reach) / CELL)), int(floor((z + reach) / CELL)) + 1):
		for i in range(int(floor((x - reach) / CELL)), int(floor((x + reach) / CELL)) + 1):
			all = all and _cells.has(Vector2i(i, j))
	_lock.unlock()
	return all


## Facilities within reach, nearest first, each with "dist". kinds: names such as "fuel"; none means all.
func facilities_near(x: float, z: float, reach: float, kinds: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in _around(x, z, reach):
		for f: Dictionary in d["facilities"]:
			if not kinds.is_empty() and not kinds.has(f["kind"]):
				continue
			var dist := Vector2(float(f["x"]) - x, float(f["z"]) - z).length()
			if dist <= reach:
				var one := f.duplicate()
				one["dist"] = dist
				out.append(one)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


## Settlements within reach, nearest first, each with "dist" to its middle.
func places_near(x: float, z: float, reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in _around(x, z, reach):
		for p: Dictionary in d["places"]:
			var dist := Vector2(float(p["x"]) - x, float(p["z"]) - z).length()
			if dist <= reach:
				var one := p.duplicate()
				one["dist"] = dist
				out.append(one)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


## The settlement that a point is in, or {} in open country.
func place_near(x: float, z: float) -> Dictionary:
	for p in places_near(x, z, 1500.0):
		if float(p["dist"]) < float(p["radius"]) * 1.25:
			return p
	return {}


func facility(id: Vector3i) -> Dictionary:
	for f: Dictionary in cell(Vector2i(id.x, id.y))["facilities"]:
		if f["id"] == id:
			return f
	return {}


## A lot where people live or work, the nearest to a point, or {}.
func address_near(x: float, z: float, reach: float = 600.0) -> Dictionary:
	var best := {}
	var least := reach
	for d in _around(x, z, reach):
		for l: Dictionary in d["lots"]:
			if not LotUse.has_address(int(l["use"])):
				continue
			var dist := Vector2(float(l["x"]) - x, float(l["z"]) - z).length()
			if dist < least:
				least = dist
				best = l
	return best


func road_name(key: Vector3i) -> String:
	return name_of(key, gen.get_road(key.x, key.y, key.z))


## The name of a road whose data is on hand.
func name_of(key: Vector3i, d: Dictionary) -> String:
	if int(d.get("name_id", 0)) >= 200000:
		return "M%d" % (int(d["name_id"]) - 200000)
	if not d.get("in_town", false):
		return ""
	var c := Vector2i(key.x, key.y)
	var slot := key.z / 8192
	var number := int(d["name_id"])
	return street_name(_seed, c, slot, number, int(d["rank"]), int(d["district"]), place_name(_seed, d["to_cell"], 0) if number >= 100000 else "")


## What a direction sign at a junction can say: for every arm that leads somewhere worth naming,
## {road, starts, way, number, to: [{name, type, dist}], motorway}. way is the direction it leaves
## in; number the motorway it leads to ("M4") or ""; the nearest place comes first. centre is set for a street that
## leads to the middle of the town it is in, slip is set for one
## that leaves a motorway, services if it only leads past parking and fuel. Slow the first time: ask on a worker.
func signs(node: Vector3i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var info := gen.get_node(node.x, node.y, node.z)
	for arm: Array in info.get("arms", []):
		var key: Vector3i = arm[0]
		var starts: bool = arm[1]
		var d := gen.get_road(key.x, key.y, key.z)
		if not d.get("exists", false) or (bool(d["one_way"]) and starts != (side > 0.0)):
			continue
		var pts: PackedFloat64Array = d["points"]
		var n := pts.size() / 2
		var i := mini(8, n - 1)
		var p := Vector2(pts[i * 2], pts[i * 2 + 1]) if starts else Vector2(pts[(n - 1 - i) * 2], pts[(n - 1 - i) * 2 + 1])
		var one := {"road": key, "starts": starts, "way": (p - Vector2(float(info["x"]), float(info["z"]))).normalized(), "number": "", "motorway": false, "centre": false, "to": []}
		_lead(one, node, key, starts, d)
		one["slip"] = int(d["kind"]) == 3 and int(info["control"]) == 4 # it bears off the motorway
		one["services"] = one["slip"] and one["motorway"]
		if one["services"]:
			one["to"] = [] # all that is on the way back to the motorway
			one["number"] = ""
			one["motorway"] = false
		if not (one["to"] as Array).is_empty() or one["number"] != "" or one["services"]:
			out.append(one)
	return out


## Follows a way out of a junction until it comes to a place, or to nothing.
func _lead(one: Dictionary, from: Vector3i, start: Vector3i, start_ahead: bool, first: Dictionary) -> void:
	var key := start
	var ahead := start_ahead
	var d := first
	var at := from
	var gone := 0.0
	var to: Array = one["to"]
	for hop in 6:
		gone += float(d["length"])
		var kind := int(d["kind"])
		if kind == 2:
			one["motorway"] = true
			one["number"] = name_of(key, d)
			_add_place(to, d["to_cell"] if ahead else d["from_cell"], 0, at, gone)
			return
		if int(d["name_id"]) >= 100000 and d["in_town"]:
			# The street that a road from outside goes on as leads there one way, and to the middle of the town the other.
			var home := _home(key)
			if home.is_empty() or _off(d, not ahead, home) < _off(d, ahead, home):
				_add_place(to, d["to_cell"], 0, at, gone)
			elif _off(d, not ahead, home) > 180.0:
				one["centre"] = true
				_add_place(to, Vector2i(key.x, key.y), key.z / 8192, at, gone)
			return
		var next: Vector3i = d["b_node"] if ahead else d["a_node"]
		if not d["in_town"] and int(d["b_type"] if ahead else d["a_type"]) in [1, 2, 3]:
			_add_place(to, Vector2i(next.x, next.y), next.z / 8192, at, gone)
			return
		if d["in_town"]:
			return # an ordinary street
		# On through a junction in open country, the straightest way.
		var info := gen.get_node(next.x, next.y, next.z)
		var pts: PackedFloat64Array = d["points"]
		var m := pts.size() / 2
		var heading := Vector2(pts[m * 2 - 2] - pts[m * 2 - 6], pts[m * 2 - 1] - pts[m * 2 - 5]) if ahead else Vector2(pts[0] - pts[4], pts[1] - pts[5])
		heading = heading.normalized()
		var best := -2.0
		var pick: Array = []
		for arm: Array in info.get("arms", []):
			var k: Vector3i = arm[0]
			if k == key:
				continue
			var q := gen.get_road(k.x, k.y, k.z)
			if bool(q["one_way"]) and bool(arm[1]) != (side > 0.0):
				continue
			var qp: PackedFloat64Array = q["points"]
			var c := qp.size() / 2
			var out := Vector2(qp[4] - qp[0], qp[5] - qp[1]) if arm[1] else Vector2(qp[c * 2 - 6] - qp[c * 2 - 2], qp[c * 2 - 5] - qp[c * 2 - 1])
			var score := heading.dot(out.normalized())
			if int(q["kind"]) == 3 and (kind != 3 or int(info["control"]) == 3):
				score -= 3.0 # straight on past a motorway, not on to it, nor back on to it from an exit
			if score > best:
				best = score
				pick = [k, arm[1], q]
		if pick.is_empty():
			return
		at = next
		key = pick[0]
		ahead = pick[1]
		d = pick[2]


## The settlement that a street belongs to.
func _home(key: Vector3i) -> Dictionary:
	for p: Dictionary in cell(Vector2i(key.x, key.y))["places"]:
		if int(p["slot"]) == key.z / 8192:
			return p
	return {}


## Metres from one end of a road to the middle of a settlement: from its last point, or its first.
static func _off(d: Dictionary, last: bool, home: Dictionary) -> float:
	var pts: PackedFloat64Array = d["points"]
	var i := pts.size() - 2 if last else 0
	return Vector2(pts[i] - float(home["x"]), pts[i + 1] - float(home["z"])).length()


func _add_place(to: Array, c: Vector2i, slot: int, near: Vector3i, gone: float) -> void:
	if c.x == -2147483648:
		return # a motorway without a junction before it meets others
	for p: Dictionary in cell(c)["places"]:
		if int(p["slot"]) == slot:
			var from := gen.get_node(near.x, near.y, near.z)
			var dist := maxf(gone, Vector2(float(p["x"]) - float(from["x"]), float(p["z"]) - float(from["z"])).length())
			to.append({"name": p["name"], "type": int(p["type"]), "dist": dist, "cell": c, "slot": slot})
			return
