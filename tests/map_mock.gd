class_name MapMock
extends MapSource
## A made-up country in the shape of the new road graph, for testing the maps: a city with avenues,
## streets, blocks, lots, a roundabout, a motorway on a bridge, a railway, a river and places with work.

const STREETS := ["Mill Lane", "High Street", "Station Road", "Orchard Way", "Castle Street", "Harbour Road", "King's Road", "Elm Grove", "Market Street", "Victoria Avenue", "Church Lane", "Park Road", "Bridge Street", "Foundry Road", "Linden Avenue", "Queen Street"]
const SPAN := 118.0

var bare := false # leaves out every field that may be missing
var _noise := FastNoiseLite.new()


func _init() -> void:
	_noise.seed = 5
	_noise.frequency = 0.0009


func cell(ci: int, cj: int) -> Dictionary:
	var out := {"nodes": [], "roads": [], "lots": [], "facilities": [], "blocks": [], "rails": [], "rail_crossings": [], "rivers": []}
	var big := ci == 0 and cj == 0
	var h := absi(hash(Vector2i(ci, cj)))
	var reach := 1150.0 if big else (420.0 + float(h % 200) if h % 3 == 0 else (150.0 if h % 3 == 1 else 0.0))
	var mid := Vector2((ci + 0.5) * CELL, (cj + 0.5) * CELL)
	var n := int(reach / SPAN)
	var number := 0
	var at := func(i: int, j: int) -> Vector2:
		var p := mid + Vector2(i, j) * SPAN
		return p + Vector2(_noise.get_noise_2d(p.x, p.y), _noise.get_noise_2d(p.x + 900.0, p.y - 700.0)) * 150.0
	var inside := func(i: int, j: int) -> bool: return Vector2(i, j).length() * SPAN <= reach
	if n > 0:
		out["place"] = {"cell": Vector2i(ci, cj), "type": 3 if big else (2 if reach > 300.0 else 1), "name": PlaceNames.name_for(7, Vector2i(ci, cj)), "x": mid.x, "z": mid.y, "radius": reach, "population": int(reach * reach * 0.05),
			"districts": [{"name": "Old Quarter", "x": mid.x - 430.0, "z": mid.y - 260.0}, {"name": "Northgate", "x": mid.x + 120.0, "z": mid.y - 740.0}, {"name": "Docklands", "x": mid.x + 700.0, "z": mid.y + 420.0}] if big else []}
	for j in range(-n, n + 1):
		for i in range(-n, n + 1):
			if not inside.call(i, j):
				continue
			var p: Vector2 = at.call(i, j)
			var round := big and i == -3 and j == 0
			var node := {"id": Vector3i(ci, cj, (j + 40) * 100 + i + 40), "x": p.x, "z": p.y, "type": 0, "radius": 6.0, "control": 3 if round else 0}
			if round:
				node["ring"] = 17.0
			(out["nodes"] as Array).append(node)
			for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				if not inside.call(i + d.x, j + d.y):
					continue
				var avenue := (d.x == 1 and j % 4 == 0) or (d.y == 1 and (i + 3) % 4 == 0)
				if not avenue and absi(hash(Vector4i(ci * 31 + i, cj * 17 + j, d.x, d.y))) % 7 == 0:
					continue
				var q: Vector2 = at.call(i + d.x, j + d.y)
				number += 1
				var road := _road(p, q, "" if bare else STREETS[posmod((j if d.x == 1 else i + 9) + ci * 5 + cj * 3, STREETS.size())])
				road["key"] = Vector3i(ci, cj, number)
				if not bare:
					road.merge({"kind": 0 if avenue else 1, "cls": 1 if avenue else 2 - 1, "half_width": 5.5 if avenue else 3.4, "a_node": Vector3i(ci, cj, (j + 40) * 100 + i + 40), "b_node": Vector3i(ci, cj, (j + d.y + 40) * 100 + i + d.x + 40), "pave": 2.4, "park": 0.0 if avenue else 2.0, "lanes": 1}, true)
				(out["roads"] as Array).append(road)
				_lots(out, p, q, i, j, reach, big)
			if inside.call(i + 1, j) and inside.call(i, j + 1) and inside.call(i + 1, j + 1):
				var ring := PackedFloat64Array()
				for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
					var k: Vector2 = at.call(i + c.x, j + c.y)
					ring.append_array(PackedFloat64Array([k.x, k.y]))
				var far := Vector2(i, j).length() * SPAN
				var use := "park" if (big and i in [2, 3] and j in [1, 2]) else ("industry" if i > 5 and j > 1 else ("centre" if far < 420.0 and big else ""))
				(out["blocks"] as Array).append({"outline": ring, "use": use, "seed": i * 7 + j, "district": 1})
	# Roads to the cells beside and below.
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
		number += 1
		var there := Vector2((ci + d.x + 0.5) * CELL, (cj + d.y + 0.5) * CELL)
		var road := _road(mid + Vector2(d) * (float(n) * SPAN), there, "" if bare else "A%d" % (40 + posmod(ci * 3 + cj * 7 + d.x, 50)), 120.0)
		road["key"] = Vector3i(ci, cj, number)
		road["cls"] = 0 if posmod(ci + cj, 2) == 0 else 1
		road["half_width"] = 5.0 if road["cls"] == 0 else 3.9
		(out["roads"] as Array).append(road)
	if cj == 0 and not bare:
		# A motorway across the country, over the avenue on a bridge, with a slip road.
		var pts := PackedFloat64Array()
		var bridge := PackedByteArray()
		for k in 301:
			var x := ci * CELL + k * 10.0
			pts.append_array(PackedFloat64Array([x, CELL * 0.5 + 1350.0 + 160.0 * sin(x * 0.0011)]))
			bridge.append(1 if k % 100 > 44 and k % 100 < 54 else 0)
		(out["roads"] as Array).append({"key": Vector3i(ci, cj, 900), "points": pts, "bridge": bridge, "kind": 2, "cls": 0, "half_width": 12.5, "median": 3.0, "lanes": 3, "lane_width": 3.6, "name": "M4", "speed_limit": 120.0})
		var rail := PackedFloat64Array()
		var under := PackedByteArray()
		for k in 151:
			var x := ci * CELL + k * 20.0
			rail.append_array(PackedFloat64Array([x, CELL * 0.5 - 900.0 + 120.0 * sin(x * 0.0021 + 1.0)]))
			under.append(1 if k > 60 and k < 80 else 0)
		(out["rails"] as Array).append({"points": rail, "tunnel": under, "half_width": 3.4})
		for k: int in [30, 110]:
			(out["rail_crossings"] as Array).append({"x": rail[k * 2], "z": rail[k * 2 + 1], "yaw": atan2(rail[k * 2 + 2] - rail[k * 2], rail[k * 2 + 3] - rail[k * 2 + 1])})
		var river := PackedFloat64Array()
		for k in 151:
			var x := ci * CELL + k * 20.0
			river.append_array(PackedFloat64Array([x, CELL * 0.5 + 640.0 + 210.0 * sin(x * 0.0016)]))
		(out["rivers"] as Array).append({"points": river, "half_width": 14.0})
	if big and not bare:
		var list := [["fuel", "Farther Fuel", 260.0, 90.0], ["fuel", "Eastgate Services", 900.0, -120.0], ["parking", "Market Car Park", -160.0, 180.0], ["depot", "Hartley Freight", 760.0, 330.0], ["station", "Central Station", -40.0, -860.0], ["hospital", "City Hospital", -620.0, 420.0], ["bus_depot", "Bus Depot", 560.0, 520.0], ["cafe", "Corner Cafe", -330.0, -190.0], ["taxi_rank", "Station Rank", 10.0, -830.0], ["bus_stop", "Market Square", 40.0, 30.0]]
		for k in list.size():
			(out["facilities"] as Array).append({"id": Vector3i(ci, cj, k), "kind": list[k][0], "name": list[k][1], "x": mid.x + float(list[k][2]), "z": mid.y + float(list[k][3]), "yaw": 0.3, "w": 46.0, "d": 38.0, "seed": k})
			if list[k][0] == "station":
				for side: float in [-7.0, 7.0]:
					((out["facilities"] as Array)[-1] as Dictionary).get_or_add("platforms", []).append({"x": mid.x - 40.0, "z": CELL * 0.5 - 900.0 + side + 120.0 * sin((mid.x - 40.0) * 0.0021 + 1.0), "yaw": PI * 0.5, "w": 4.0, "d": 160.0})
	return out


## A gently curved road between two points.
func _road(a: Vector2, b: Vector2, title: String, sway: float = 0.0) -> Dictionary:
	var pts := PackedFloat64Array()
	var n := maxi(int(a.distance_to(b) / 6.0), 2)
	var side := (b - a).normalized().orthogonal()
	for k in n + 1:
		var t := float(k) / n
		var p := a.lerp(b, t) + side * sway * sin(t * TAU) * sin(t * PI)
		pts.append_array(PackedFloat64Array([p.x, p.y]))
	var out := {"points": pts, "exists": true}
	if title != "":
		out["name"] = title
	return out


func _lots(out: Dictionary, p: Vector2, q: Vector2, i: int, j: int, reach: float, big: bool) -> void:
	var along := (q - p).normalized()
	var side := along.orthogonal()
	var far := Vector2(i, j).length() * SPAN
	var length := p.distance_to(q)
	var kinds := ["house"]
	var wide := 15.0
	var deep := 26.0
	if big and far < 300.0:
		kinds = ["office", "tower", "shop", "office", "hotel"]
		wide = 30.0
		deep = 40.0
	elif far < reach * 0.45:
		kinds = ["shop", "terrace", "terrace", "flats"]
		wide = 17.0
	elif i > 5 and j > 1:
		kinds = ["warehouse", "factory"]
		wide = 44.0
		deep = 42.0
	elif big and far < reach * 0.7:
		kinds = ["flats", "terrace", "school" if (i + j) % 9 == 0 else "house"]
		wide = 22.0
	for s: float in [-1.0, 1.0]:
		var gone := 16.0
		while gone + wide < length - 14.0:
			var c := p + along * (gone + wide * 0.5) + side * s * (9.5 + deep * 0.5)
			var h := absi(hash(Vector2i(int(c.x), int(c.y))))
			var away := side * s
			if not (big and i in [2, 3] and j in [1, 2]) and h % 11 != 0:
				(out["lots"] as Array).append({"x": c.x, "z": c.y, "y": 0.0, "yaw": atan2(-away.x, -away.y), "w": wide, "d": deep, "use": kinds[h % kinds.size()], "seed": h})
			gone += wide + (3.0 if kinds[0] == "house" else 0.0)
