class_name MapSource
extends RefCounted
## Where the maps get the country from, in the shape they draw it in. Reads the road graph of the
## world generator when it is there, today's single roads when it is not, and copes with anything missing.
## Everything here may run on a background thread.

const CELL := 3000.0
const DI: Array[int] = [1, 0, 1, 1]
const DJ: Array[int] = [0, 1, 1, -1]

# Lines, in the order of MapMesher::LineClass and of the colours in MapPainter.
const MOTORWAYS := 6 * 8192 # numbers from here on, of roads and junctions, belong to the net of motorways
const MOTORWAY := 0
const SLIP := 1
const MAIN := 2
const SECOND := 3
const STREET := 4
const YARD := 5
const TRACK := 6
const RAIL := 7
const RUNWAY := 13

# Grounds.
const G_BUILT := 0
const G_DENSE := 1
const G_INDUSTRY := 2
const G_PARK := 3
const G_PAVED := 4
const G_SCHOOL := 5
const G_HOSPITAL := 6
const G_PARKING := 7
const G_SPORT := 8
const G_QUARRY := 9
const G_AIRFIELD := 10
const G_FARM := 11
const G_WATER := 12
const G_FUEL := 13
const G_PLATFORM := 14
const G_NONE := -1

# Houses.
const H_HOUSE := 0
const H_SHOP := 1
const H_OFFICE := 2
const H_PUBLIC := 3
const H_WORKS := 4
const H_SPECIAL := 5

## What stands on each kind of lot: [ground, house or -1, how tall in metres, how much of the lot it fills].
const LOTS := {
	"house": [G_NONE, H_HOUSE, 7.5, 0.62], "terrace": [G_NONE, H_HOUSE, 9.0, 0.8], "flats": [G_NONE, H_HOUSE, 20.0, 0.75],
	"shop": [G_NONE, H_SHOP, 9.0, 0.86], "office": [G_NONE, H_OFFICE, 28.0, 0.82], "tower": [G_NONE, H_OFFICE, 75.0, 0.72],
	"school": [G_SCHOOL, H_PUBLIC, 9.0, 0.5], "church": [G_PARK, H_PUBLIC, 15.0, 0.5], "hospital": [G_HOSPITAL, H_PUBLIC, 24.0, 0.62],
	"station": [G_PAVED, H_PUBLIC, 12.0, 0.6], "hotel": [G_NONE, H_SHOP, 28.0, 0.76], "hall": [G_PAVED, H_PUBLIC, 14.0, 0.7],
	"stadium": [G_SPORT, H_SPECIAL, 20.0, 0.8], "factory": [G_INDUSTRY, H_WORKS, 12.0, 0.7], "warehouse": [G_INDUSTRY, H_WORKS, 10.0, 0.72],
	"barn": [G_FARM, H_WORKS, 8.0, 0.55], "park": [G_PARK, -1, 0.0, 0.0], "square": [G_PAVED, -1, 0.0, 0.0], "car_park": [G_PARKING, -1, 0.0, 0.0],
	"fuel": [G_FUEL, H_SPECIAL, 6.0, 0.4], "bus_stop": [G_NONE, -1, 0.0, 0.0], "bus_depot": [G_INDUSTRY, H_WORKS, 9.0, 0.5],
	"taxi_rank": [G_PAVED, -1, 0.0, 0.0], "depot": [G_INDUSTRY, H_WORKS, 11.0, 0.5], "parking": [G_PARKING, -1, 0.0, 0.0],
	"cafe": [G_PAVED, H_SHOP, 6.0, 0.55], "services": [G_FUEL, H_SPECIAL, 8.0, 0.35],
}
## Grounds of blocks, by what they are used for.
const BLOCKS := {"park": G_PARK, "green": G_PARK, "wood": G_PARK, "square": G_PAVED, "industry": G_INDUSTRY, "yard": G_INDUSTRY, "factory": G_INDUSTRY, "warehouse": G_INDUSTRY,
	"school": G_SCHOOL, "hospital": G_HOSPITAL, "car_park": G_PARKING, "parking": G_PARKING, "stadium": G_SPORT, "sport": G_SPORT, "farm": G_FARM, "water": G_WATER, "centre": G_DENSE, "city": G_DENSE, "office": G_DENSE, "shop": G_DENSE}
## And of blocks by their part of town, when they do not say: open, village, town, city, old, flats, suburb, industry, farm.
const DISTRICT_GROUND: Array[int] = [G_NONE, G_BUILT, G_DENSE, G_DENSE, G_DENSE, G_BUILT, G_BUILT, G_INDUSTRY, G_FARM]

## Uses by number, in the order of LotUse and town::Use.
const USES: Array[String] = ["house", "terrace", "flats", "shop", "office", "tower", "school", "church", "hospital", "station", "hotel", "hall", "stadium", "factory", "warehouse", "barn", "park", "square", "car_park", "fuel", "bus_stop", "bus_depot", "taxi_rank", "depot", "cafe", "services", "garden", "wood"]

var gen: WorldGen
var places: Object # world.places, which knows the names; null when there is none


## Everything a cell owns, as the generator gives it.
func cell(ci: int, cj: int) -> Dictionary:
	if gen == null:
		return {}
	if gen.has_method("get_cell"):
		var d: Dictionary = places.call("cell", Vector2i(ci, cj)) if places != null and places.has_method("cell") else gen.call("get_cell", ci, cj)
		var named := places != null and places.has_method("name_of")
		var roads: Array = []
		for n: Variant in d.get("roads", []):
			if n is Dictionary:
				roads.append(n)
				continue
			var r := gen.get_road(ci, cj, int(n))
			if r.get("exists", false):
				var key := Vector3i(ci, cj, int(n))
				r["key"] = key
				if named:
					r["name"] = places.call("name_of", key, r)
				roads.append(r)
		var out := d.duplicate()
		out["roads"] = roads
		out["far_rings"] = _far_rings(ci, cj, roads)
		out["sites"] = _sites(ci, cj, roads)
		out["landmarks"] = _spots(ci, cj, roads)
		out["rivers"] = _rivers(ci, cj)
		var place: Dictionary = d.get("place", {})
		if roads.is_empty() and ((d.get("nodes", []) as Array).is_empty() or ((d["nodes"][0] as Dictionary).get("arms", []) as Array).is_empty()):
			out.erase("place") # no road leads there
		elif not place.is_empty() and String(place.get("name", "")) == "":
			place = place.duplicate()
			place["name"] = PlaceNames.name_for(world_seed(), Vector2i(ci, cj))
			out["place"] = place
		return out
	return _old_cell(ci, cj)


## The roundabouts at the foot of slip roads that lie in another cell than a road that ends there: {node: radius}.
func _far_rings(ci: int, cj: int, roads: Array) -> Dictionary:
	var out := {}
	for r: Dictionary in roads:
		for id: Variant in [r.get("a_node"), r.get("b_node")]:
			if id is Vector3i and id.z >= MOTORWAYS and (id.x != ci or id.y != cj) and not out.has(id):
				var node := gen.get_node(id.x, id.y, id.z)
				if int(node.get("control", 0)) == 3 and float(node.get("ring", 0.0)) > 0.0:
					out[id] = float(node["ring"])
	return out


## Land for one square of the map. See WorldGen.map_tile.
func land(x0: float, z0: float, step: float, steps: int) -> Dictionary:
	return gen.map_tile(x0, z0, step, steps) if gen != null else {}


func world_seed() -> int:
	return int(gen.get_seed()) if gen != null else 0


## One junction and up to four roads a cell, as in version 1.
func _old_cell(ci: int, cj: int) -> Dictionary:
	var out := {"nodes": [], "roads": [], "lots": [], "facilities": [], "blocks": []}
	var node := gen.get_node(ci, cj)
	if not node.get("exists", false):
		return out
	node["id"] = Vector3i(ci, cj, 0)
	(out["nodes"] as Array).append(node)
	var roads: Array = out["roads"]
	var joined := false
	for dir in 4:
		if gen.has_road(ci - DI[dir], cj - DJ[dir], dir):
			joined = true
		if gen.has_road(ci, cj, dir):
			var r := gen.get_road(ci, cj, dir)
			if r.get("exists", false):
				r["key"] = Vector3i(ci, cj, dir)
				r["a_node"] = Vector3i(ci, cj, 0)
				r["b_node"] = Vector3i(ci + DI[dir], cj + DJ[dir], 0)
				roads.append(r)
				joined = true
	var type := int(node.get("type", 0))
	if type >= 1 and type <= 3 and joined:
		out["place"] = {"cell": Vector2i(ci, cj), "type": type, "name": PlaceNames.name_for(world_seed(), Vector2i(ci, cj)), "x": float(node["x"]), "z": float(node["z"]), "radius": [0.0, 170.0, 420.0, 800.0][type]}
	out["sites"] = _sites(ci, cj, roads)
	out["landmarks"] = _spots(ci, cj, roads)
	return out


## The rivers of a cell: only what lies in it, in pieces of one width each.
func _rivers(ci: int, cj: int) -> Array:
	var out: Array = []
	if not gen.has_method("rivers_near"):
		return out
	var box := Rect2(ci * CELL, cj * CELL, CELL, CELL)
	for r: Dictionary in gen.rivers_near(box.position.x, box.position.y, box.end.x, box.end.y):
		var p: PackedFloat64Array = r["points"] # x, level, z, half width
		var line := PackedFloat64Array()
		var half := 0.0
		for i in range(4, p.size(), 4):
			var inside := box.has_point(Vector2(p[i - 4], p[i - 2])) or box.has_point(Vector2(p[i], p[i + 2]))
			var wide := (p[i - 1] + p[i + 3]) * 0.5
			if not line.is_empty() and (not inside or absf(wide - half) > maxf(half * 0.15, 0.6)):
				out.append({"points": line, "half_width": half * 0.92})
				line = PackedFloat64Array()
			if not inside:
				continue
			if _in_lake(p, i):
				if not line.is_empty():
					out.append({"points": line, "half_width": half * 0.92})
					line = PackedFloat64Array()
				continue
			if line.is_empty():
				half = wide
				line.append_array(PackedFloat64Array([p[i - 4], p[i - 2]]))
			line.append_array(PackedFloat64Array([p[i], p[i + 2]]))
		if not line.is_empty():
			out.append({"points": line, "half_width": half * 0.92})
	return out


## Whether a river is under a lake or the sea at a point of its line: there is water well beyond both of its banks.
func _in_lake(p: PackedFloat64Array, i: int) -> bool:
	var at := Vector2(p[i], p[i + 2])
	var across := (at - Vector2(p[i - 4], p[i - 2])).normalized().orthogonal() * (p[i + 3] * 2.0 + 15.0)
	for q: Vector2 in [at + across, at - across]:
		var level: float = gen.water_level_at(q.x, q.y) # not a number where it is dry
		if is_nan(level) or level < float(gen.base_height(q.x, q.y)) + 0.3:
			return false
	return true


## Lighthouses, castles, views and the other small places beside the roads of a cell.
func _spots(ci: int, cj: int, roads: Array) -> Array:
	var out: Array = []
	for r: Dictionary in roads:
		var key: Vector3i = r.get("key", Vector3i(ci, cj, 0))
		for s: Dictionary in gen.get_spots(key.x, key.y, key.z):
			var kind := int(s["kind"])
			out.append({"kind": "landmark", "line": Album.kind_name(kind), "name": PlaceNames.spot(world_seed(), int(s["salt"]), kind),
				"x": float(s["x"]) + float(s["vx"]) * float(s["road_v"]), "z": float(s["z"]) + float(s["vz"]) * float(s["road_v"])})
	return out


## Airfields, quarries and circuits beside the roads of a cell.
func _sites(ci: int, cj: int, roads: Array) -> Array:
	var out: Array = []
	for r: Dictionary in roads:
		var key: Vector3i = r.get("key", Vector3i(ci, cj, 0))
		var s := gen.get_site(key.x, key.y, key.z)
		if s.is_empty():
			continue
		s["key"] = key
		s["name"] = PlaceNames.landmark(world_seed(), key, int(s["kind"]))
		out.append(s)
	return out


# --- Into the shape that is drawn ---

static func line_class(r: Dictionary) -> int:
	match int(r.get("kind", 0)):
		1:
			return TRACK if int(r.get("cls", 1)) == 2 else STREET
		2:
			return MOTORWAY
		3:
			return SLIP
		4:
			return YARD
	if int(r.get("name_id", 0)) >= 200000:
		return MOTORWAY # its number runs on over the bridge between two roundabouts
	return [MAIN, SECOND, TRACK][clampi(int(r.get("cls", 1)), 0, 2)]


static func road_half(r: Dictionary) -> float:
	var half := float(r.get("half_width", 3.5))
	if r.has("lanes") and r.has("lane_width"):
		var each := float(r["lanes"]) * float(r["lane_width"])
		half = maxf(half, each * 0.5 if bool(r.get("one_way", false)) else float(r.get("median", 0.0)) * 0.5 + each)
	return half


## The name of a use, whatever way it is given.
static func use_name(use: Variant) -> String:
	if use is String or use is StringName:
		return String(use)
	if use is int and int(use) >= 0 and int(use) < USES.size():
		return USES[int(use)]
	return ""


## Works out what MapMesher.build needs, and beside it "labels": what there is to write on the map.
## coarse leaves out everything but the bigger roads, for seeing a whole region.
static func shape(raw: Dictionary, coarse: bool = false) -> Dictionary:
	var out := {}
	var labels: Array[Dictionary] = []
	var rings := PackedFloat64Array()
	var dots := PackedFloat64Array()
	var grounds := PackedFloat64Array()
	var boxes := PackedFloat64Array()
	var shapes: Array = []
	var round_nodes: Dictionary = (raw.get("far_rings", {}) as Dictionary).duplicate() # node -> radius
	for n: Dictionary in raw.get("nodes", []):
		if n.has("x") and n.has("z") and int(n.get("control", 0)) == 3 and float(n.get("ring", 0.0)) > 0.0:
			round_nodes[n.get("id", Vector3i.ZERO)] = float(n["ring"])
	var roads: Array = []
	var named := {} # name -> [[points, class, key], ...]
	var widest := {} # node -> [half width, class]
	var on_motorway := {} # nodes a motorway runs through, which need no mark of their own
	var has_blocks: bool = not (raw.get("blocks", []) as Array).is_empty() or not (raw.get("lots", []) as Array).is_empty()
	for r: Dictionary in raw.get("roads", []):
		var points: PackedFloat64Array = r.get("points", PackedFloat64Array())
		if points.size() < 4:
			continue
		var cls := line_class(r)
		if coarse and cls >= STREET:
			continue
		var half := road_half(r)
		var one := {"points": points, "half_width": half, "map_class": cls, "has_blocks": has_blocks, "one_way": bool(r.get("one_way", false)), "lanes": int(r.get("lanes", 1)), "median": float(r.get("median", 0.0)), "pave": float(r.get("pave", 0.0)), "park": float(r.get("park", 0.0))}
		for name: String in ["bridge", "tunnel", "built"]:
			if r.get(name) is PackedByteArray:
				one[name] = r[name]
		var step := 0
		for end: String in ["a_node", "b_node"]:
			var id: Variant = r.get(end)
			if id != null:
				if round_nodes.has(id):
					one[["trim_a", "trim_b"][step]] = maxf(float(round_nodes[id]) - 1.0 + maxf(half - 5.0, 0.0), 0.0) # a broad road ends round, and is not to fill the ring
				var was: Array = widest.get(id, [0.0, 99])
				if cls == MOTORWAY:
					on_motorway[id] = true
				else:
					widest[id] = [maxf(half, float(was[0])), mini(cls, int(was[1]))]
			step += 1
		roads.append(one)
		var title := String(r.get("name", ""))
		if title != "":
			var row: Array = named.get(title, [])
			row.append([points, cls, r.get("key", Vector3i.ZERO)])
			named[title] = row
	out["roads"] = roads
	for title: String in named:
		_join(title, named[title], labels)
	for n: Dictionary in raw.get("nodes", []):
		var id: Variant = n.get("id", Vector3i.ZERO)
		var most: Array = widest.get(id, [])
		if coarse or not n.has("x") or not n.has("z"):
			continue
		if round_nodes.has(id):
			var around: float = maxf(float(most[0]) if not most.is_empty() else 4.0, 3.5)
			rings.append_array(PackedFloat64Array([float(n["x"]), float(n["z"]), float(n["ring"]), minf(around, 5.0), float(SLIP) if id is Vector3i and id.z >= MOTORWAYS else (float(most[1]) if not most.is_empty() else float(STREET))]))
		elif not most.is_empty() and not on_motorway.has(id) and int(most[1]) != TRACK:
			dots.append_array(PackedFloat64Array([float(n["x"]), float(n["z"]), float(most[0]) * 1.12, float(most[1])]))
	for b: Dictionary in raw.get("blocks", []):
		var outline: PackedFloat64Array = b.get("outline", PackedFloat64Array())
		if outline.size() < 6:
			continue
		var ground: int = BLOCKS.get(use_name(b.get("use", "")), DISTRICT_GROUND[clampi(int(b.get("district", 1)), 0, 8)])
		if ground >= 0:
			shapes.append([outline, ground])
	for lot: Dictionary in raw.get("lots", []):
		_lot(lot, use_name(lot.get("use", "house")), grounds, boxes)
	for f: Dictionary in raw.get("facilities", []):
		var kind := use_name(f.get("kind", f.get("use", "")))
		if kind == "car_park":
			kind = "parking"
		if not bool(f.get("on_lot", false)):
			_lot(f, kind, grounds, boxes)
		for p: Dictionary in f.get("platforms", []):
			if p.has("x") and p.has("z"):
				grounds.append_array(PackedFloat64Array([float(p["x"]), float(p["z"]), float(p.get("yaw", 0.0)), float(p.get("w", 4.0)), float(p.get("d", 60.0)), float(G_PLATFORM)]))
		if kind != "" and f.has("x") and f.has("z"):
			labels.append({"what": "facility", "kind": kind, "text": String(f.get("name", "")), "x": float(f["x"]), "z": float(f["z"]), "data": f})
	for c: Dictionary in raw.get("rail_crossings", []):
		if c.has("x") and c.has("z") and not coarse:
			labels.append({"what": "crossing", "kind": "rail_crossing", "text": "", "x": float(c["x"]), "z": float(c["z"])})
	for s: Dictionary in raw.get("sites", []):
		_site(s, grounds, boxes, roads)
		labels.append({"what": "site", "kind": int(s["kind"]), "text": String(s.get("name", "")), "x": float(s["x"]), "z": float(s["z"]), "key": s.get("key", Vector3i.ZERO), "data": s})
	var place: Dictionary = raw.get("place", {})
	var towns: Array = raw.get("places", [])
	for p: Dictionary in (towns if not towns.is_empty() else [place]):
		if p.has("x") and p.has("z"):
			labels.append({"what": "place", "type": int(p.get("type", 1)), "text": String(p.get("name", "")), "x": float(p["x"]), "z": float(p["z"]), "cell": p.get("cell", Vector2i.ZERO), "slot": int(p.get("slot", 0)), "size": float(p.get("population", 0.0)), "data": p})
	for d: Dictionary in raw.get("districts", place.get("districts", [])):
		if d.has("x") and d.has("z") and String(d.get("name", "")) != "":
			labels.append({"what": "district", "text": String(d["name"]), "x": float(d["x"]), "z": float(d["z"])})
	for l: Dictionary in raw.get("landmarks", []):
		if l.has("x") and l.has("z"):
			labels.append({"what": "landmark", "kind": l.get("kind", ""), "text": String(l.get("name", "")), "x": float(l["x"]), "z": float(l["z"]), "data": l})
	out["rings"] = rings
	out["dots"] = dots
	out["grounds"] = grounds
	out["boxes"] = boxes
	out["shapes"] = shapes
	out["rails"] = raw.get("rails", [])
	out["rivers"] = raw.get("rivers", [])
	out["labels"] = labels
	return out


## A street is split wherever another meets it: its pieces are put together again, so that its name is
## written once along the whole of it.
static func _join(title: String, pieces: Array, labels: Array[Dictionary]) -> void:
	while not pieces.is_empty():
		var first: Array = pieces.pop_back()
		var line: PackedFloat64Array = (first[0] as PackedFloat64Array).duplicate()
		var cls := int(first[1])
		var going := true
		while going:
			going = false
			for i in pieces.size():
				var more: PackedFloat64Array = pieces[i][0]
				var n := line.size()
				var m := more.size()
				var tail := Vector2(line[n - 2], line[n - 1])
				var head := Vector2(line[0], line[1])
				var a := Vector2(more[0], more[1])
				var b := Vector2(more[m - 2], more[m - 1])
				if tail.distance_squared_to(a) < 100.0:
					line.append_array(more)
				elif tail.distance_squared_to(b) < 100.0:
					line.append_array(_turned(more))
				elif head.distance_squared_to(b) < 100.0:
					var whole := more.duplicate()
					whole.append_array(line)
					line = whole
				elif head.distance_squared_to(a) < 100.0:
					var whole := _turned(more)
					whole.append_array(line)
					line = whole
				else:
					continue
				cls = mini(cls, int(pieces[i][1]))
				pieces.remove_at(i)
				going = true
				break
		var pts := PackedVector2Array()
		var gone := PackedFloat32Array()
		var total := 0.0
		for i in line.size() / 2:
			var p := Vector2(line[i * 2], line[i * 2 + 1])
			if not pts.is_empty():
				var d := p.distance_to(pts[pts.size() - 1])
				if d < 4.0:
					continue
				total += d
			pts.append(p)
			gone.append(total)
		var box := Rect2(pts[0], Vector2.ZERO) if not pts.is_empty() else Rect2()
		for p in pts:
			box = box.expand(p)
		labels.append({"what": "road", "text": title, "points": pts, "gone": gone, "length": total, "class": cls, "key": first[2], "box": box, "shield": is_number(title)})


## Whether a road's name is a number for a shield, such as A7 or M 25.
static func is_number(title: String) -> bool:
	var i := 0
	while i < title.length() and title[i] >= "A" and title[i] <= "Z":
		i += 1
	if i < 1 or i > 2:
		return false
	var rest := title.substr(i).strip_edges(true, false)
	return rest != "" and rest.is_valid_int()


static func _turned(line: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(line.size())
	var n := line.size() / 2
	for i in n:
		out[i * 2] = line[(n - 1 - i) * 2]
		out[i * 2 + 1] = line[(n - 1 - i) * 2 + 1]
	return out


static func _lot(lot: Dictionary, use: String, grounds: PackedFloat64Array, boxes: PackedFloat64Array) -> void:
	if not lot.has("x") or not lot.has("z") or not lot.has("w") or not lot.has("d"):
		return
	var what: Array = LOTS.get(use, LOTS["house"])
	var x := float(lot["x"])
	var z := float(lot["z"])
	var yaw := float(lot.get("yaw", 0.0)) + PI # yaw turns +z to the street; here the street is on the side of -z
	var w := float(lot["w"])
	var d := float(lot.get("d", w))
	if int(what[0]) >= 0:
		grounds.append_array(PackedFloat64Array([x, z, yaw, w, d, float(what[0])]))
	if int(what[1]) < 0:
		return
	# No two houses in a row are quite alike.
	var h := hash(int(lot.get("seed", int(x * 7.0 + z * 13.0))))
	var a := float(h % 97) / 96.0
	var b := float((h / 97) % 89) / 88.0
	var c := float((h / 8633) % 83) / 82.0
	var fill := float(what[3])
	var hw := maxf(minf(w - 1.0, w * (fill + 0.16 * a)), 3.0)
	var hd := maxf(minf(d - 1.0, d * (fill - 0.12 + 0.2 * b)), 3.0)
	if use in ["house", "terrace"]:
		hd = clampf(hd, 6.0, 12.0)
		hw = minf(hw, 14.0) if use == "house" else maxf(hw, w - 0.4)
	var tall := float(lot.get("height", float(what[2]) * (0.75 + 0.6 * c)))
	var back := -(d - hd) * 0.5 * (0.45 if use == "house" else 0.75)
	var cx := x + sin(yaw) * back
	var cz := z + cos(yaw) * back
	boxes.append_array(PackedFloat64Array([cx, cz, yaw, hw, hd, tall, float(what[1]), a]))
	if a > 0.45 and hw > 8.0 and use != "terrace":
		# A lower wing behind.
		var ww := hw * (0.35 + 0.2 * b)
		var wd := minf((d - hd) * 0.5, hd * 0.7)
		if wd > 2.5:
			var side := (hw - ww) * (0.5 if c > 0.5 else -0.5)
			var off := (hd + wd) * 0.5 - 0.3
			boxes.append_array(PackedFloat64Array([cx + cos(yaw) * side + sin(yaw) * off, cz - sin(yaw) * side + cos(yaw) * off, yaw, ww, wd, tall * 0.6, float(what[1]), b]))


static func _site(s: Dictionary, grounds: PackedFloat64Array, boxes: PackedFloat64Array, roads: Array) -> void:
	var x := float(s["x"])
	var z := float(s["z"])
	var ux := float(s["ux"])
	var uz := float(s["uz"])
	var vx := float(s["vx"])
	var vz := float(s["vz"])
	var half_u := float(s["half_u"])
	var half_v := float(s["half_v"])
	var yaw := atan2(-uz, ux)
	var kind := int(s["kind"])
	grounds.append_array(PackedFloat64Array([x, z, yaw, half_u * 2.0, half_v * 2.0, float([G_NONE, G_AIRFIELD, G_QUARRY, G_SPORT][clampi(kind, 0, 3)])]))
	if kind == 1:
		var strip := PackedFloat64Array()
		for t: float in [-385.0, 385.0]:
			strip.append_array(PackedFloat64Array([x + ux * t + vx * 24.0, z + uz * t + vz * 24.0]))
		roads.append({"points": strip, "half_width": 15.0, "map_class": RUNWAY})
		grounds.append_array(PackedFloat64Array([x - vx * 38.0, z - vz * 38.0, yaw, 140.0, 40.0, float(G_PAVED)]))
		for t: float in [-50.0, 50.0]:
			boxes.append_array(PackedFloat64Array([x + ux * t - vx * 51.0, z + uz * t - vz * 51.0, yaw, 24.0, 18.0, 9.0, float(H_WORKS), 0.5]))
	elif kind == 3:
		var line := Landmarks.line_of(s)
		var pts := PackedFloat64Array()
		for p in line:
			pts.append_array(PackedFloat64Array([p.x, p.y]))
		if not line.is_empty():
			pts.append_array(PackedFloat64Array([line[0].x, line[0].y]))
			roads.append({"points": pts, "half_width": 6.0, "map_class": RUNWAY})
