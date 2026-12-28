class_name TownPlan
extends RefCounted
## Shares out what a cell of the map holds (lots, facilities, streets, blocks, farms) among squares of a
## town, in the form the building kit takes. Runs on a worker thread: it touches nothing in the scene.

const TILE := 128.0
const KERB := 0.13
const STEP := 4.0 # metres between the points of a kerb
## What each use of a lot (LotUse) is called in the building kit, in the order of its numbers.
const NAMES := ["house", "terrace", "flats", "shop", "office", "tower", "school", "church", "hospital", "station", "hotel", "hall", "stadium", "factory", "warehouse", "barn", "park", "square", "car_park", "fuel", "bus_stop", "bus_depot", "taxi_rank", "depot", "cafe", "services"]
## Uses whose walls may touch the next building's.
const ROWS := ["terrace", "shop", "office", "hotel", "flats"]
## Uses with a wide way in for vehicles, where nothing may stand at the kerb.
const GATES := {"factory": 13.0, "warehouse": 13.0, "fuel": 22.0, "bus_depot": 16.0, "depot": 18.0, "services": 20.0, "car_park": 9.0, "parking": 9.0, "hospital": 12.0, "station": 14.0, "stadium": 14.0, "school": 6.0}
## Of these the ones whose gate is at one end: metres from there to its middle.
const END_GATES := {"depot": 7.5, "bus_depot": 7.75, "parking": 7.5}
## And of these the ones that lorries with a trailer turn into: metres to both sides where the other side of the street is
## kept free too. Posts may stand 4 m into it, see furnish_street.
const SWINGS := {"depot": 24.0}
## Lots with paving or a building all over, where the trees of the block have no place.
const NO_TREES := ["terrace", "flats", "shop", "office", "tower", "school", "church", "hospital", "station", "hotel", "hall", "stadium", "factory", "warehouse", "square", "car_park", "parking", "fuel", "bus_depot", "depot", "cafe", "services"]

const STREETS := ["Mill", "Station", "Church", "Market", "Bridge", "Orchard", "Quarry", "Harbour", "Linden", "Foundry", "Abbey", "Garden", "Tanner", "Weaver", "Chapel", "Meadow", "Kiln", "Ferry", "Granary", "Holloway", "Juniper", "Lantern", "Cooper", "Willow", "Beacon", "Mason", "Saddler", "Priory", "Elder", "Falcon"]
const KINDS := ["Street", "Road", "Lane", "Row", "Way", "Walk"]

static var _numbers := {} # name -> number in the kit


static func number_of(name: String) -> int:
	if _numbers.is_empty():
		var all := BuildingKit.new().use_names()
		var table := {}
		for i in all.size():
			table[all[i]] = i
		_numbers = table
	return _numbers.get(name, 0)


## Vector2i -> what stands on that square: {lots, streets, trees, spots, signs}. roads: key -> road, the cell's own.
static func sort_cell(gen: WorldGen, cell: Dictionary, roads: Dictionary, drive_side: float) -> Dictionary:
	var tiles := {}
	var clear := {} # [road, side] -> stretches to keep free, from and to by turns
	var by_side := {} # [road, side] -> lots along it
	var made: Array = []
	for group: String in ["lots", "facilities"]:
		for l: Dictionary in cell.get(group, []):
			var use := int(l["use"])
			if use < 0 or use >= NAMES.size():
				continue
			var name: String = NAMES[use]
			if name == "car_park" and l.has("spaces"):
				name = "parking"
			var h := absi(int(l["seed"]))
			if name == "house" and float(l["w"]) > 14.5 and h % 100 < 34 and int(l["district"]) == 6:
				name = "semi"
			var lot := {"x": float(l["x"]), "z": float(l["z"]), "y": float(l["y"]), "yaw": float(l["yaw"]), "w": float(l["w"]), "d": float(l["d"]), "use": number_of(name), "name": name, "seed": h, "district": int(l["district"]), "style": style_at(cell, float(l["x"]), float(l["z"])), "left": false, "right": false, "front_l": float(l.get("front_l", 0.0)), "front_r": float(l.get("front_r", 0.0)), "front_m": float(l.get("front_m", 0.0))}
			_own_things(lot, l)
			made.append(lot)
			if l.has("platforms"):
				made.append(_platforms(l, lot))
			if l.has("road"):
				var key := [l["road"], int(l["side"])]
				if not by_side.has(key):
					by_side[key] = []
				by_side[key].append([float(l["along"]), lot])
				var half := float(l["w"]) * 0.5 + 1.0 if name in ["bus_stop", "taxi_rank"] else minf(float(GATES.get(name, 0.0)), float(l["w"]) * 0.5)
				if half > 0.0:
					if not clear.has(key):
						clear[key] = PackedFloat32Array()
					var row: PackedFloat32Array = clear[key]
					# The way into a depot or a car park is at one end of its front, the others are open in the middle.
					var middle := float(l["along"]) + (float(l["w"]) * 0.5 - float(END_GATES[name])) * int(l["side"]) if name in END_GATES else float(l["along"])
					row.append_array([middle - half, middle + half])
					clear[key] = row
					if name in SWINGS:
						# A lorry with a trailer swings out to the other side of the street before it turns in, nose over the kerb.
						var other := [key[0], -int(l["side"])]
						var across: PackedFloat32Array = clear.get(other, PackedFloat32Array())
						across.append_array([middle - SWINGS[name], middle + SWINGS[name]])
						clear[other] = across
	for key: Array in by_side:
		_join(by_side[key])
	for lot: Dictionary in made:
		_tile(tiles, lot["x"], lot["z"])["lots"].append(lot)
		if lot.has("spots"):
			_tile(tiles, lot["x"], lot["z"])["spots"].append_array(lot["spots"])
	for b: Dictionary in cell.get("blocks", []):
		_plant_block(gen, tiles, b, made)
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		if not d.get("exists", false):
			continue
		if d.get("in_town", false):
			_street(gen, tiles, d, key, clear, style_at(cell, (d["points"] as PackedFloat64Array)[0], (d["points"] as PackedFloat64Array)[1]), _views(gen, d, drive_side, key, cell.get("facilities", [])))
			_parking(gen, tiles, d, key, drive_side)
		else:
			_town_signs(gen, tiles, d, drive_side)
			_farms(gen, tiles, d, cell)
	# No sign in the way into a yard. The name of a street has another one at its other end, a limit moves a little.
	var gates: Array = []
	var known: Array = []
	for t: Dictionary in tiles.values():
		for s: Array in t["signs"]:
			# A road may run on into the next cell, whose own list has the yards there.
			for corner: Vector2 in [Vector2(-50.0, -50.0), Vector2(50.0, -50.0), Vector2(-50.0, 50.0), Vector2(50.0, 50.0)]:
				var there := Vector2i(floori((float(s[0]) + corner.x) / 3000.0), floori((float(s[2]) + corner.y) / 3000.0))
				if not known.has(there):
					known.append(there)
					gates.append_array(gates_of(gen.get_cell(there.x, there.y)))
			if String(s[4]).is_valid_int() and in_gate(gates, s[0], s[2]):
				for step: float in [5.0, -5.0, 9.0, -9.0, 14.0, -14.0, 20.0, -20.0, 28.0, -28.0, 38.0, -38.0]:
					var to: Vector3 = Vector3(s[0], 0.0, s[2]) + (s[3] as Vector3) * step
					if not in_gate(gates, to.x, to.z):
						s[0] = to.x
						s[1] = gen.surface_at(to.x, to.z)[6]
						s[2] = to.z
						break
		t["signs"] = (t["signs"] as Array).filter(func(s: Array) -> bool: return String(s[4]).is_valid_int() or not in_gate(gates, s[0], s[2]))
	return tiles


## The ways in of all yards of a cell, each [middle, the way out, half its width]. Posts may stand a little into what is
## kept free for them, see furnish_street.
static func gates_of(cell: Dictionary) -> Array:
	var out: Array = []
	for group: String in ["lots", "facilities"]:
		for l: Dictionary in cell.get(group, []):
			var use := int(l["use"])
			if use < 0 or use >= NAMES.size():
				continue
			var name: String = "parking" if NAMES[use] == "car_park" and l.has("spaces") else NAMES[use]
			if name not in GATES:
				continue
			var way := Vector2(sin(float(l["yaw"])), cos(float(l["yaw"])))
			var u := float(l["w"]) * 0.5 - float(END_GATES[name]) if name in END_GATES else 0.0
			out.append([Vector2(float(l["x"]), float(l["z"])) + way * float(l["d"]) * 0.5 + Vector2(-way.y, way.x) * u, way, maxf(minf(float(GATES[name]), float(l["w"]) * 0.5) - 4.0, 3.5)])
	return out


## Whether something would stand in a way in, or between it and the road.
static func in_gate(gates: Array, x: float, z: float) -> bool:
	for g: Array in gates:
		var rel := Vector2(x, z) - (g[0] as Vector2)
		var out: Vector2 = g[1]
		if absf(rel.dot(Vector2(-out.y, out.x))) < float(g[2]) and rel.dot(out) > -4.0 and rel.dot(out) < 6.0:
			return true
	return false


## The way of building of the settlement nearest to a point.
static func style_at(cell: Dictionary, x: float, z: float) -> int:
	var best := 1e18
	var style := absi(hash(cell.get("cell", 7))) % 6
	var places: Array = cell.get("places", [cell["place"]] if cell.has("place") else [])
	for p: Dictionary in places:
		if not p.has("style"):
			continue
		var dx := float(p["x"]) - x
		var dz := float(p["z"]) - z
		if dx * dx + dz * dz < best:
			best = dx * dx + dz * dz
			style = int(p["style"])
	return style


## The platforms and the yard that belong to a station by a railway.
static func _platforms(l: Dictionary, house: Dictionary) -> Dictionary:
	var a: Dictionary = l["platforms"][0]
	var b: Dictionary = l["platforms"][1]
	var lot := house.duplicate()
	lot.merge({"x": (float(a["x"]) + float(b["x"])) * 0.5, "z": (float(a["z"]) + float(b["z"])) * 0.5, "y": float(l["rail_y"]), "w": 252.0, "d": 108.0, "use": number_of("platforms"), "name": "platforms", "extra": PackedFloat32Array([float(l["gate"]), 1.0 if bool(l["big"]) else 0.0])}, true)
	return lot


## Loading bays and parking spaces, in the lot's own measure: metres to the right and towards the street.
static func _own_things(lot: Dictionary, l: Dictionary) -> void:
	var yaw: float = lot["yaw"]
	var extra := PackedFloat32Array()
	var spots: Array = []
	var h := int(lot["seed"])
	for part: String in ["bays", "spaces"]:
		for s: Dictionary in l.get(part, []):
			var dx := float(s["x"]) - float(lot["x"])
			var dz := float(s["z"]) - float(lot["z"])
			extra.append_array([dx * cos(yaw) - dz * sin(yaw), float(s["y"]) - float(lot["y"]), dx * sin(yaw) + dz * cos(yaw), float(s["yaw"]) - yaw, float(s.get("w", 3.6)), float(s.get("d", 14.0))])
			if part == "spaces":
				h = absi(hash(h + 1))
				var nose := Vector3(sin(float(s["yaw"])), 0.0, cos(float(s["yaw"])))
				spots.append([float(s["x"]), float(s["y"]) + 0.05, float(s["z"]), nose if h % 5 > 0 else -nose, float(h % 1000) / 1000.0, float((h / 1000) % 1000) / 1000.0])
	if not extra.is_empty():
		lot["extra"] = extra
	if not spots.is_empty():
		lot["spots"] = spots


## Tells buildings that stand wall to wall about each other.
static func _join(row: Array) -> void:
	row.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in row.size() - 1:
		var a: Dictionary = row[i][1]
		var b: Dictionary = row[i + 1][1]
		if not (a["name"] in ROWS and b["name"] in ROWS):
			continue
		if absf(float(row[i + 1][0]) - float(row[i][0]) - (float(a["w"]) + float(b["w"])) * 0.5) > 0.35 or absf(angle_difference(a["yaw"], b["yaw"])) > 0.07 or absf(float(a["y"]) - float(b["y"])) > 1.2:
			continue
		var yaw: float = a["yaw"]
		var right := (float(b["x"]) - float(a["x"])) * cos(yaw) - (float(b["z"]) - float(a["z"])) * sin(yaw) > 0.0
		a["right" if right else "left"] = true
		b["left" if right else "right"] = true


static func _tile(tiles: Dictionary, x: float, z: float) -> Dictionary:
	var id := Vector2i(int(floor(x / TILE)), int(floor(z / TILE)))
	if not tiles.has(id):
		tiles[id] = {"lots": [], "streets": [], "signs": [], "spots": [], "trees": PackedFloat64Array()}
	return tiles[id]


static func _put_tree(tiles: Dictionary, x: float, y: float, z: float, size: float) -> void:
	var tile := _tile(tiles, x, z)
	var trees: PackedFloat64Array = tile["trees"]
	trees.append_array([x, y, z, size])
	tile["trees"] = trees


## Trees inside a block: a few in back gardens, many in parks and on ground nobody could build on.
static func _plant_block(gen: WorldGen, tiles: Dictionary, b: Dictionary, made: Array) -> void:
	var line: PackedFloat64Array = b["outline"]
	var n := line.size() / 2
	if n < 3:
		return
	var poly := PackedVector2Array()
	var ox := line[0]
	var oz := line[1]
	var lo := Vector2(1e9, 1e9)
	var hi := -lo
	for i in n:
		var p := Vector2(line[i * 2] - ox, line[i * 2 + 1] - oz)
		poly.append(p)
		lo = lo.min(p)
		hi = hi.max(p)
	var paved: Array = [] # [middle, yaw, half the width, half the depth]
	for l: Dictionary in made:
		if l["name"] in NO_TREES:
			var m := Vector2(float(l["x"]) - ox, float(l["z"]) - oz)
			var far := Vector2(float(l["w"]), float(l["d"])).length() * 0.5
			if m.x > lo.x - far and m.x < hi.x + far and m.y > lo.y - far and m.y < hi.y + far:
				paved.append([m, float(l["yaw"]), float(l["w"]) * 0.5 + 0.6, float(l["d"]) * 0.5 + 0.6])
	var use := int(b["use"])
	var garden := use == 26
	var gap := 17.0 if garden else (13.0 if use == 27 else 17.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(b["seed"])
	var spots := PackedFloat64Array() # x, z
	var rest := PackedFloat64Array() # height and size
	var y := lo.y + gap * 0.5
	while y < hi.y:
		var x := lo.x + gap * 0.5
		while x < hi.x:
			var p := Vector2(x + rng.randf_range(-0.45, 0.45) * gap, y + rng.randf_range(-0.45, 0.45) * gap)
			var size := rng.randf_range(0.5, 1.0) * (0.8 if garden else 1.0)
			if Geometry2D.is_point_in_polygon(p, poly) and not _on_lot(p, paved):
				var s := gen.surface_at(ox + p.x, oz + p.y)
				if s[4] > 7.0 and s[6] > 1.0 and s[7] < 0.7:
					spots.append_array([ox + p.x, oz + p.y])
					rest.append_array([s[6], size])
			x += gap
		y += gap
	# The outline knows nothing of rounded corners and roundabouts, which reach into the block.
	var taken := gen.on_tarmac(spots, 2.5)
	for i in taken.size():
		if taken[i] == 0:
			_put_tree(tiles, spots[i * 2], rest[i * 2], spots[i * 2 + 1], rest[i * 2 + 1])


## Whether a point lies on one of these lots.
static func _on_lot(p: Vector2, lots: Array) -> bool:
	for l: Array in lots:
		var rel := p - (l[0] as Vector2)
		var out := Vector2(sin(float(l[1])), cos(float(l[1])))
		if absf(rel.dot(out)) < float(l[3]) and absf(rel.dot(Vector2(-out.y, out.x))) < float(l[2]):
			return true
	return false


## Where a road runs, a number of points along it: {x, z, tx, tz, y, bank}.
static func road_at(d: Dictionary, f: float) -> Dictionary:
	return TownBuilder.road_at(d, f)


## From where on each side of a street drivers read the direction sign before its next junction: side -> [from, to, ...].
static func _views(gen: WorldGen, d: Dictionary, drive_side: float, key: Vector3i, facilities: Array) -> Dictionary:
	var out := {-1: PackedFloat32Array(), 1: PackedFloat32Array()}
	var length := float(d["length"])
	for last: bool in [false, true]:
		var id: Vector3i = d["b_node" if last else "a_node"]
		if not SignPlace.says_something(gen.get_node(id.x, id.y, id.z)):
			continue
		var side := (1 if last else -1) * (1 if drive_side > 0.0 else -1)
		var gap := SignPlace.town_gap(key, length, last, side, facilities)
		var row: PackedFloat32Array = out[side]
		row.append_array([length - gap - 24.0, length - gap + 1.0] if last else [gap - 1.0, gap + 24.0])
		out[side] = row
	return out


## The two kerbs of a street, in pieces that each lie in one square.
static func _street(gen: WorldGen, tiles: Dictionary, d: Dictionary, key: Vector3i, clear: Dictionary, style: int, views: Dictionary) -> void:
	var length := float(d["length"])
	var n: int = (d["y"] as PackedFloat32Array).size()
	var pave := float(d.get("pave", 0.0))
	if n < 2 or pave < 1.0:
		return
	var per := (n - 1) / length
	var hw := float(d["half_width"])
	var kerb := hw + float(d.get("park", 0.0))
	var s0 := float(d["a_radius"]) + 3.0
	var s1 := length - float(d["b_radius"]) - 3.0
	var bridge: PackedByteArray = d["bridge"]
	if s1 - s0 < 12.0:
		return
	if s1 - s0 > 40.0:
		_name_signs(gen, tiles, d, s0, s1, per, kerb, pave)
	var steps := maxi(2, int(ceil((s1 - s0) / STEP)))
	var seed_value := absi(hash([d["a_node"], d["b_node"]]))
	for side: int in [-1, 1]:
		var free: PackedFloat32Array = PackedFloat32Array(clear.get([key, side], PackedFloat32Array()))
		free.append_array([-100.0, s0 + 4.0, s1 - 4.0, length + 100.0])
		free.append_array(_crossed(gen, d, key, side, s0, s1, per, kerb))
		var points := PackedFloat64Array() # x, y, z
		var away := PackedVector3Array()
		var from := 0.0
		var here := Vector2i(1 << 30, 0)
		for i in steps + 1:
			var s := s0 + (s1 - s0) * i / steps
			var r := road_at(d, s * per)
			var out := Vector3(-float(r["tz"]), 0.0, float(r["tx"])) * side
			var x := float(r["x"]) + out.x * kerb
			var z := float(r["z"]) + out.z * kerb
			var y := float(r["y"]) + float(r["bank"]) * side * kerb + KERB
			var over := bridge[clampi(int(s * per), 0, bridge.size() - 1)] != 0
			var id := Vector2i(int(floor(x / TILE)), int(floor(z / TILE)))
			if points.is_empty():
				here = id
				from = s
			if not over:
				points.append_array([x, y, z])
				away.append(out)
			if over or id != here or i == steps:
				if away.size() > 1:
					_tile(tiles, (here.x + 0.5) * TILE, (here.y + 0.5) * TILE)["streets"].append({"points": points, "away": away, "s0": from, "pave": pave, "district": int(d["district"]), "side": side, "length": length, "clear": free, "view": views[side], "seed": seed_value, "style": style})
				points = PackedFloat64Array()
				away = PackedVector3Array()
				if not over and i < steps:
					# The next piece takes up where this one ends.
					points.append_array([x, y, z])
					away.append(out)
					here = id
					from = s


## The stretches of one pavement, from and to by turns, where another road, a junction or a roundabout lies
## across it: streets that part at a sharp angle do so well past the end of the junction.
static func _crossed(gen: WorldGen, d: Dictionary, key: Vector3i, side: int, s0: float, s1: float, per: float, kerb: float) -> PackedFloat32Array:
	const GAP := 3.0
	const BESIDE := 4.0 # posts may stand this far into what is kept free (furnish_street)
	var n := ceili((s1 - s0) / GAP) + 1
	var probes := PackedFloat64Array()
	for i in n:
		var r := road_at(d, minf(s0 + i * GAP, s1) * per)
		var far := (kerb + 1.2) * side
		probes.append_array([float(r["x"]) - float(r["tz"]) * far, float(r["z"]) + float(r["tx"]) * far])
	var taken := gen.on_tarmac(probes, 1.3, key)
	var out := PackedFloat32Array()
	var i := 0
	while i < n:
		if taken[i] == 0:
			i += 1
			continue
		var j := i
		while j + 1 < n and taken[j + 1] != 0:
			j += 1
		var from := s0 + i * GAP - GAP - BESIDE
		var to := s0 + j * GAP + GAP + BESIDE
		out.append_array([-100.0 if from < s0 + 8.0 else from, float(d["length"]) + 100.0 if to > s1 - 8.0 else to])
		i = j + 1
	return out


## The name of a street, at both ends of each stretch between junctions, on the right and facing the junction.
## Stretches that lie in one line carry the same name.
static func _name_signs(gen: WorldGen, tiles: Dictionary, d: Dictionary, s0: float, s1: float, per: float, kerb: float, pave: float) -> void:
	var a := road_at(d, s0 * per)
	var b := road_at(d, s1 * per)
	var line := Vector2(float(b["x"]) - float(a["x"]), float(b["z"]) - float(a["z"]))
	var turn := fposmod(line.angle(), PI)
	var across := float(a["x"]) * -sin(turn) + float(a["z"]) * cos(turn)
	var h := absi(hash(Vector2i(roundi(turn / PI * 12.0) % 12, roundi(across / 45.0))))
	var name: String = STREETS[h % STREETS.size()] + " " + String(KINDS[(h / 64) % KINDS.size()])
	for end: Array in [[a, 1.0], [b, -1.0]]:
		var at: Dictionary = end[0]
		var out := Vector2(-float(at["tz"]), float(at["tx"])) * float(end[1])
		var far := kerb + maxf(pave - 0.2, 0.6)
		var x := float(at["x"]) + out.x * far
		var z := float(at["z"]) + out.y * far
		if gen.on_tarmac(PackedFloat64Array([x, z]), 0.4)[0] != 0:
			continue
		_tile(tiles, x, z)["signs"].append([x, float(at["y"]) + float(at["bank"]) * far * float(end[1]) + KERB, z, Vector3(-out.x, 0.0, -out.y), name])


## One car to a bay (road.gdshader draws them 5.8 metres long, counted from the start of the street).
## Along the kerb a place is taken twice as often as on a car park: a street with empty bays looks deserted.
static func _parking(gen: WorldGen, tiles: Dictionary, d: Dictionary, key: Vector3i, drive_side: float) -> void:
	var park := float(d.get("park", 0.0))
	if park <= 1.5:
		return
	var length := float(d["length"])
	var n: int = (d["y"] as PackedFloat32Array).size()
	var per := (n - 1) / length
	var hw := float(d["half_width"])
	var s0 := float(d["a_radius"]) + 7.0
	var s1 := length - float(d["b_radius"]) - 7.0
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash([d["a_node"], d["b_node"]]))
	var spots: Array = []
	var ends := PackedFloat64Array() # the middle and both ends of each car
	var bay := int(ceil((s0 + 2.0) / 5.8))
	while (bay + 1) * 5.8 < s1 - 2.0:
		var r := road_at(d, (bay + 0.5) * 5.8 * per)
		# In a sharp bend a car's nose or tail would stand out into the lane.
		var e := road_at(d, bay * 5.8 * per)
		var g := road_at(d, (bay + 1.0) * 5.8 * per)
		var bend := float(e["tx"]) * float(g["tx"]) + float(e["tz"]) * float(g["tz"])
		for side: float in [-1.0, 1.0]:
			var right := Vector2(-float(r["tz"]), float(r["tx"])) * side
			var x := float(r["x"]) + right.x * (hw + park * 0.5)
			var z := float(r["z"]) + right.y * (hw + park * 0.5)
			var along := Vector3(float(r["tx"]), 0.0, float(r["tz"])) * side * drive_side
			if bend < 0.985:
				continue
			var spot := [x, float(r["y"]) + float(r["bank"]) * side * hw + 0.03, z, along, rng.randf() * 0.5, rng.randf()]
			if bend < 0.992:
				continue # its outer wheels would touch the kerb; the dice are thrown all the same
			spots.append(spot)
			ends.append_array([x, z, x + along.x * 2.3, z + along.z * 2.3, x - along.x * 2.3, z - along.z * 2.3])
		bay += 1
	# None where another street or a roundabout comes in from the side.
	var taken := gen.on_tarmac(ends, 1.1, key)
	for i in spots.size():
		if taken[i * 3] + taken[i * 3 + 1] + taken[i * 3 + 2] == 0:
			_tile(tiles, spots[i][0], spots[i][2])["spots"].append(spots[i])


## Where a road from the country comes into a settlement: the limit there, and the end of it on the way out.
static func _town_signs(gen: WorldGen, tiles: Dictionary, d: Dictionary, drive_side: float) -> void:
	var n: int = (d["y"] as PackedFloat32Array).size()
	var per := (n - 1) / float(d["length"])
	for start: bool in [true, false]:
		var s := float(d["town_a"] if start else d["town_b"]) * per
		if s <= 0.0 or float(d["town_a"]) >= float(d["length"]):
			continue
		var r := road_at(d, s if start else n - 1.0 - s)
		var inbound := Vector2(float(r["tx"]), float(r["tz"])) * (-1.0 if start else 1.0)
		for which in 2:
			var travel := inbound if which == 0 else -inbound
			var right := Vector2(-travel.y, travel.x) * drive_side
			var x := float(r["x"]) + right.x * (float(d["half_width"]) + 1.5)
			var z := float(r["z"]) + right.y * (float(d["half_width"]) + 1.5)
			_tile(tiles, x, z)["signs"].append([x, gen.surface_at(x, z)[6], z, Vector3(-travel.x, 0.0, -travel.y), "50" if which == 0 else str(int(d["speed_limit"]))])


## Farms beside open roads, which the generator marks along the road: a house, barns and a truck in the yard.
static func _farms(gen: WorldGen, tiles: Dictionary, d: Dictionary, cell: Dictionary) -> void:
	var built: PackedByteArray = d["built"]
	var i := 0
	while i < built.size():
		if built[i] != 4:
			i += 1
			continue
		var j := i
		while j + 1 < built.size() and built[j + 1] == 4:
			j += 1
		if j - i >= 3:
			_farm(gen, tiles, d, i, j, cell)
		i = j + 1


static func _farm(gen: WorldGen, tiles: Dictionary, road: Dictionary, i0: int, i1: int, cell: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([road["a_node"], road["b_node"], i0])
	var n: int = (road["y"] as PackedFloat32Array).size()
	var step := float(road["length"]) / maxf(n - 1.0, 1.0)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var hw := float(road["half_width"])
	var pos := float(i0)
	var first := true
	while pos < i1 - 2.0:
		var house := first or rng.randf() < 0.25
		var wide := 14.0 if house else rng.randf_range(16.0, 22.0)
		var deep := 13.0 if house else 15.0
		var r := road_at(road, pos + wide / step * 0.5)
		var out := Vector2(-float(r["tz"]), float(r["tx"])) * side
		var along := Vector2(float(r["tx"]), float(r["tz"]))
		var c := Vector2(float(r["x"]), float(r["z"])) + out * (hw + rng.randf_range(8.0, 11.0) + deep * 0.5)
		var lo := 1e9
		var hi := -1e9
		for e: Array in [[-0.5, -0.5], [0.5, -0.5], [-0.5, 0.5], [0.5, 0.5], [0.0, 0.0]]:
			var q := c + along * (wide * float(e[0])) + out * (deep * float(e[1]))
			var s := gen.surface_at(q.x, q.y)
			if s[4] < hw + 6.0 or s[6] < 1.2 or s[7] > 0.5:
				hi = 1e9
			lo = minf(lo, s[6])
			hi = maxf(hi, s[6])
		if hi - lo > 2.4:
			pos += 1.0
			continue
		var yaw := atan2(-out.x, -out.y)
		# The ground at the two corners towards the road, as the house sees them, and a floor not too high over it.
		var front_l := gen.surface_at(c.x + along.x * side * wide * 0.5 - out.x * deep * 0.5, c.y + along.y * side * wide * 0.5 - out.y * deep * 0.5)[6]
		var front_r := gen.surface_at(c.x - along.x * side * wide * 0.5 - out.x * deep * 0.5, c.y - along.y * side * wide * 0.5 - out.y * deep * 0.5)[6]
		var floor_y := minf(hi - 0.1, maxf(front_l, front_r) + 0.9)
		_tile(tiles, c.x, c.y)["lots"].append({"x": c.x, "z": c.y, "y": floor_y, "front_l": front_l - floor_y, "front_r": front_r - floor_y, "yaw": yaw, "w": wide, "d": deep, "use": number_of("farmhouse" if house else "barn"), "name": "farmhouse" if house else "barn", "seed": rng.randi() % 1000000, "style": style_at(cell, c.x, c.y), "left": false, "right": false, "foot": floor_y - lo + 0.9})
		if first:
			var yard := c + along * (wide * 0.5 + 4.0)
			_tile(tiles, yard.x, yard.y)["spots"].append([yard.x, gen.surface_at(yard.x, yard.y)[6] + 0.03, yard.y, Vector3(out.x, 0.0, out.y), rng.randf() * 0.5, 0.6])
		first = false
		pos += (wide + 9.0) / step
