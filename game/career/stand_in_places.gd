class_name StandInPlaces
extends RefCounted
## Stands in for Places until the streets of the new towns are there: answers the same questions, with
## facilities and addresses set beside the roads that lead into today's settlements. Taken out afterwards.

const CELL := 3000.0
const KINDS := ["fuel", "bus_stop", "taxi_rank", "depot", "parking", "station", "bus_depot", "hospital", "cafe", "bus_stop", "bus_stop", "services"]

var gen: WorldGen
var _cells := {}
var _lock := Mutex.new()


func _init(world_gen: WorldGen) -> void:
	gen = world_gen


func cell(c: Vector2i) -> Dictionary:
	_lock.lock()
	var known: Dictionary = _cells.get(c, {})
	_lock.unlock()
	if known.is_empty():
		known = _make(c)
		_lock.lock()
		_cells[c] = known
		_lock.unlock()
	return known


func _make(c: Vector2i) -> Dictionary:
	var out := {"places": [], "facilities": [], "lots": []}
	var n := gen.get_node(c.x, c.y, 0)
	if not n.get("exists", false) or not Navigator.is_place(int(n["type"])) or (n["arms"] as Array).is_empty():
		return out
	var type := int(n["type"])
	var town := PlaceNames.name_for(int(gen.get_seed()), c)
	out["places"].append({"cell": c, "slot": 0, "node": Vector3i(c.x, c.y, 0), "type": type, "name": town, "x": float(n["x"]), "z": float(n["z"]), "radius": [0.0, 180.0, 380.0, 600.0][type]})
	var number := 0
	for arm: Array in n["arms"]:
		var key: Vector3i = arm[0]
		var r := gen.get_road(key.x, key.y, key.z)
		var pts: PackedFloat64Array = r["points"]
		var count := pts.size() / 2
		var total := 0.0
		for i in range(1, count):
			total += Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length()
		var half := float(r.get("half_width", 4.0))
		for k in 1 + type * 2:
			var from_node := 90.0 + 85.0 * k
			if from_node > total * 0.45:
				break
			var from_a: bool = arm[1]
			var along := from_node if from_a else total - from_node
			var side := 1 if (k + number) % 2 == 0 else -1
			var p := _at(pts, along)
			var way := Vector2(p[2], p[3])
			var right := Vector2(-way.y, way.x)
			var kind: String = KINDS[number % KINDS.size()]
			var off := half + 14.0
			var x: float = p[0] + right.x * side * off
			var z: float = p[1] + right.y * side * off
			var to_road := -right * side
			var yaw := atan2(to_road.x, to_road.y)
			var f := {"id": Vector3i(c.x, c.y, number), "kind": kind, "x": x, "z": z, "y": 0.0, "yaw": yaw, "w": 34.0, "d": 26.0, "road": key, "along": along, "side": side, "node": Vector3i(c.x, c.y, 0), "seed": hash([c, number]), "use": 0, "district": 1, "name": "%s %s" % [town, kind.replace("_", " ")]}
			var across := Vector2(-to_road.y, to_road.x)
			if kind in ["parking", "services"]:
				var spaces: Array = []
				for i in 8:
					var s := Vector2(x, z) + across * (i - 3.5) * 2.6
					spaces.append({"x": s.x, "z": s.y, "y": 0.0, "yaw": yaw, "w": 2.6, "d": 5.0})
				f["spaces"] = spaces
			elif kind == "depot":
				var bays: Array = []
				for i in 4:
					var s := Vector2(x, z) + across * (i - 1.5) * 5.2 - to_road * 4.0
					bays.append({"x": s.x, "z": s.y, "y": 0.0, "yaw": yaw})
				f["bays"] = bays
			out["facilities"].append(f)
			var lot := f.duplicate()
			lot["seed"] = hash([c, number, 1])
			out["lots"].append(lot)
			number += 1
	return out


static func _at(pts: PackedFloat64Array, along: float) -> Array:
	var gone := 0.0
	for i in range(1, pts.size() / 2):
		var a := Vector2(pts[i * 2 - 2], pts[i * 2 - 1])
		var b := Vector2(pts[i * 2], pts[i * 2 + 1])
		var l := a.distance_to(b)
		if gone + l >= along or i == pts.size() / 2 - 1:
			var p := a.lerp(b, clampf((along - gone) / maxf(l, 0.01), 0.0, 1.0))
			var w := (b - a).normalized()
			return [p.x, p.y, w.x, w.y]
		gone += l
	return [pts[0], pts[1], 1.0, 0.0]


func _around(x: float, z: float, reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for j in range(int(floor((z - reach) / CELL)), int(floor((z + reach) / CELL)) + 1):
		for i in range(int(floor((x - reach) / CELL)), int(floor((x + reach) / CELL)) + 1):
			out.append(cell(Vector2i(i, j)))
	return out


func _near(part: String, x: float, z: float, reach: float, kinds: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in _around(x, z, reach):
		for f: Dictionary in d[part]:
			var dist := Vector2(float(f["x"]) - x, float(f["z"]) - z).length()
			if dist <= reach and (kinds.is_empty() or kinds.has(f["kind"])):
				var one := f.duplicate()
				one["dist"] = dist
				out.append(one)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


func facilities_near(x: float, z: float, reach: float, kinds: Array = []) -> Array[Dictionary]:
	return _near("facilities", x, z, reach, kinds)


func places_near(x: float, z: float, reach: float) -> Array[Dictionary]:
	return _near("places", x, z, reach, [])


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


func road_name(_key: Vector3i) -> String:
	return ""
