class_name TownBuilder
extends RefCounted
## Puts up what stands on the lots that the world generator lays out: houses,
## shops, flats, towers, churches, yards and parks, a square of the town at a
## time, with street lamps, trees, signs and places to park. Runs on a worker
## thread: it touches nothing in the scene.

const STEP := 6.0
const STOREY := 3.0
const TILE := 256.0 # a town is built in squares of this size
# Layers of the wall sheet and of the roof sheet (see tools/art/build_buildings.py).
const BRICK := 0
const CONCRETE := 1
const PLASTER := 2
const YELLOW := 3
const STONE := 4
const PLANKS := 5
const SLATE := 0
const TILES := 1
const IRON := 2
const PAVING := 3
const KERB := 0.13
const PASTELS := [Color(1.72, 1.7, 1.62), Color(1.7, 1.62, 1.4), Color(1.62, 1.44, 1.3), Color(1.4, 1.52, 1.62), Color(1.52, 1.62, 1.44), Color(1.7, 1.52, 1.2), Color(1.3, 1.3, 1.3)]


## A mesh being put together.
class Surf:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var custom := PackedFloat32Array()

	func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, col: Color, cu: Vector4) -> void:
		# Godot draws the side on which the corners run clockwise.
		if (b - a).cross(c - a).dot(n) > 0.0:
			var t := b
			b = c
			c = t
			var tu := ub
			ub = uc
			uc = tu
		verts.append(a)
		verts.append(b)
		verts.append(c)
		uvs.append(ua)
		uvs.append(ub)
		uvs.append(uc)
		for k in 3:
			normals.append(n)
			colors.append(Color(col.r * 0.5, col.g * 0.5, col.b * 0.5))
			custom.append(cu.x)
			custom.append(cu.y)
			custom.append(cu.z)
			custom.append(cu.w)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, col: Color, cu: Vector4) -> void:
		tri(a, b, c, n, ua, ub, uc, col, cu)
		tri(a, c, d, n, ua, uc, ud, col, cu)

	func arrays() -> Array:
		if verts.is_empty():
			return []
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = normals
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_COLOR] = colors
		arr[Mesh.ARRAY_CUSTOM0] = custom
		return arr


## Plain sheets of asphalt or paint: only places matter, the shader works from the world position.
class Sheet:
	var verts := PackedVector3Array()

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
		if (b - a).cross(c - a).y > 0.0: # clockwise from above
			verts.append_array([a, c, b, a, d, c])
		else:
			verts.append_array([a, b, c, a, c, d])

	func arrays() -> Array:
		if verts.is_empty():
			return []
		var n := verts.size()
		var normals := PackedVector3Array()
		normals.resize(n)
		normals.fill(Vector3.UP)
		var uv := PackedVector2Array()
		uv.resize(n)
		var uv2 := PackedVector2Array()
		uv2.resize(n)
		uv2.fill(Vector2(100.0, 1.0)) # as wide as can be: no edge to crumble
		var colors := PackedColorArray()
		colors.resize(n)
		colors.fill(Color(0.0, 0.0, 1.0, 1.0))
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = normals
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_COLOR] = colors
		return arr


## Position, direction and height of a road at a point between its samples.
static func road_at(d: Dictionary, f: float) -> Dictionary:
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	var banks: PackedFloat32Array = d["bank"]
	var n := pts.size() / 2
	f = clampf(f, 0.0, n - 1.001)
	var i := int(f)
	var t := f - i
	var ax := pts[i * 2]
	var az := pts[i * 2 + 1]
	var bx := pts[i * 2 + 2]
	var bz := pts[i * 2 + 3]
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 2, n - 1)
	var dir := Vector2(pts[i1 * 2] - pts[i0 * 2], pts[i1 * 2 + 1] - pts[i0 * 2 + 1]).normalized()
	return {"x": lerpf(ax, bx, t), "z": lerpf(az, bz, t), "tx": dir.x, "tz": dir.y, "y": lerpf(ys[i], ys[i + 1], t), "bank": lerpf(banks[i], banks[i + 1], t)}


## Shares out what a cell holds among squares of the map: Vector2i -> what stands there.
## roads: the cell's roads as get_road gives them.
static func sort_cell(gen: WorldGen, cell: Dictionary, roads: Array, drive_side: float) -> Dictionary:
	var tiles := {}
	for l: Dictionary in cell["lots"]:
		_tile(tiles, float(l["x"]), float(l["z"]))["lots"].append(l)
	for l: Dictionary in cell["facilities"]:
		_tile(tiles, float(l["x"]), float(l["z"]))["lots"].append(l)
	for b: Dictionary in cell["blocks"]:
		_plant_block(gen, tiles, b)
	for d: Dictionary in roads:
		if not d.get("exists", false):
			continue
		if d["in_town"]:
			_furnish(tiles, d, drive_side)
		else:
			_town_signs(gen, tiles, d, drive_side)
			_farms(tiles, d)
	return tiles


static func _tile(tiles: Dictionary, x: float, z: float) -> Dictionary:
	var id := Vector2i(int(floor(x / TILE)), int(floor(z / TILE)))
	if not tiles.has(id):
		tiles[id] = {"lots": [], "farms": [], "signs": [], "spots": [], "lamps": PackedFloat64Array(), "trees": PackedFloat64Array()}
	return tiles[id]


## Trees inside a block: a few in back gardens, many in parks and on ground nobody could build on.
static func _plant_block(gen: WorldGen, tiles: Dictionary, b: Dictionary) -> void:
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
	var use := int(b["use"])
	var gap := 26.0 if use == LotUse.GARDEN else (13.0 if use == LotUse.WOOD else 17.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(b["seed"])
	var y := lo.y + gap * 0.5
	while y < hi.y:
		var x := lo.x + gap * 0.5
		while x < hi.x:
			var p := Vector2(x + rng.randf_range(-0.45, 0.45) * gap, y + rng.randf_range(-0.45, 0.45) * gap)
			var size := rng.randf_range(0.5, 1.0) * (0.8 if use == LotUse.GARDEN else 1.0)
			if Geometry2D.is_point_in_polygon(p, poly):
				var s := gen.surface_at(ox + p.x, oz + p.y)
				if s[4] > 7.0 and s[6] > 1.0 and s[7] < 0.7:
					var trees: PackedFloat64Array = _tile(tiles, ox + p.x, oz + p.y)["trees"]
					trees.append_array([ox + p.x, s[6], oz + p.y, size])
					_tile(tiles, ox + p.x, oz + p.y)["trees"] = trees
			x += gap
		y += gap


## Lamps, street trees and places to park along a street.
static func _furnish(tiles: Dictionary, d: Dictionary, drive_side: float) -> void:
	var length := float(d["length"])
	var n: int = (d["y"] as PackedFloat32Array).size()
	if n < 2:
		return
	var per := (n - 1) / length
	var hw := float(d["half_width"])
	var park := float(d["park"])
	var pave := float(d["pave"])
	var kerb := hw + park
	var s0 := float(d["a_radius"]) + 7.0
	var s1 := length - float(d["b_radius"]) - 7.0
	var district := int(d["district"])
	var bridge: PackedByteArray = d["bridge"]
	var h := absi(hash([d["a_node"], d["b_node"]]))
	var rng := RandomNumberGenerator.new()
	rng.seed = h
	if pave > 1.0:
		# Lamps stand at the kerb: on both sides of a wide street, by turns along a narrow one.
		var wide := kerb > 7.0
		var gap := 34.0 if wide else (30.0 if district in [2, 3, 4] else 38.0)
		var count := maxi(1, int((s1 - s0) / gap))
		if s1 - s0 > 8.0:
			for i in count:
				var r := road_at(d, (s0 + (s1 - s0) * (i + 0.5) / count) * per)
				for side: float in [-1.0, 1.0]:
					if not wide and (i % 2 == 0) != (side > 0.0):
						continue
					var right := Vector2(-float(r["tz"]), float(r["tx"])) * side
					var x := float(r["x"]) + right.x * (kerb + 0.45)
					var z := float(r["z"]) + right.y * (kerb + 0.45)
					var t := _tile(tiles, x, z)
					var lamps: PackedFloat64Array = t["lamps"]
					lamps.append_array([x, float(r["y"]) + float(r["bank"]) * side * hw + KERB, z, atan2(-right.x, -right.y)])
					t["lamps"] = lamps
		# Trees in rows down avenues, and here and there in other streets.
		if pave > 2.4 and (int(d["rank"]) <= 2 or h % 3 == 0) and district != 7:
			var step := 12.0
			var s := s0 + 6.0
			while s < s1 - 3.0:
				var r := road_at(d, s * per)
				if bridge[clampi(int(s * per), 0, n - 1)] == 0:
					for side: float in [-1.0, 1.0]:
						if rng.randf() < 0.15:
							continue
						var right := Vector2(-float(r["tz"]), float(r["tx"])) * side
						var x := float(r["x"]) + right.x * (kerb + 0.8)
						var z := float(r["z"]) + right.y * (kerb + 0.8)
						var t := _tile(tiles, x, z)
						var trees: PackedFloat64Array = t["trees"]
						trees.append_array([x, float(r["y"]) + KERB, z, rng.randf_range(0.42, 0.62)])
						t["trees"] = trees
				s += step
	if park > 1.5:
		# One car to a bay (road.gdshader draws them 5.8 metres long, counted from the start of the street).
		var bay := int(ceil((s0 + 2.0) / 5.8))
		while (bay + 1) * 5.8 < s1 - 2.0:
			var r := road_at(d, (bay + 0.5) * 5.8 * per)
			for side: float in [-1.0, 1.0]:
				var right := Vector2(-float(r["tz"]), float(r["tx"])) * side
				var x := float(r["x"]) + right.x * (hw + park * 0.5)
				var z := float(r["z"]) + right.y * (hw + park * 0.5)
				var along := Vector3(float(r["tx"]), 0.0, float(r["tz"])) * side * drive_side
				_tile(tiles, x, z)["spots"].append([x, float(r["y"]) + float(r["bank"]) * side * hw + 0.03, z, along, rng.randf(), rng.randf()])
			bay += 1


## Where a road from the country comes into a settlement: the limit there, and the end of it on the way out.
static func _town_signs(gen: WorldGen, tiles: Dictionary, d: Dictionary, drive_side: float) -> void:
	var n: int = (d["y"] as PackedFloat32Array).size()
	var per := (n - 1) / float(d["length"])
	for start: bool in [true, false]:
		var type := int(d["a_type"] if start else d["b_type"])
		if type < 1 or type > 3 or float(d["length"]) < 120.0:
			continue
		var s := (float(d["a_radius"]) + 24.0) * per
		var r := road_at(d, s if start else n - 1.0 - s)
		var inbound := Vector2(float(r["tx"]), float(r["tz"])) * (-1.0 if start else 1.0)
		for which in 2:
			var travel := inbound if which == 0 else -inbound
			var right := Vector2(-travel.y, travel.x) * drive_side
			var x := float(r["x"]) + right.x * (float(d["half_width"]) + 1.5)
			var z := float(r["z"]) + right.y * (float(d["half_width"]) + 1.5)
			_tile(tiles, x, z)["signs"].append([x, gen.surface_at(x, z)[6], z, Vector3(-travel.x, 0.0, -travel.y), "50" if which == 0 else str(int(d["speed_limit"]))])


## Farms beside open roads, which the generator marks along the road.
static func _farms(tiles: Dictionary, d: Dictionary) -> void:
	var built: PackedByteArray = d["built"]
	var pts: PackedFloat64Array = d["points"]
	var i := 0
	while i < built.size():
		if built[i] != 4:
			i += 1
			continue
		var j := i
		while j + 1 < built.size() and built[j + 1] == 4:
			j += 1
		if j - i >= 3:
			var m := (i + j) / 2
			_tile(tiles, pts[m * 2], pts[m * 2 + 1])["farms"].append([d, i, j])
		i = j + 1


## Everything on one square of the map. lod 0: near, with things to bump into; 1: across town; 2: the skyline.
static func build(gen: WorldGen, id: Vector2i, tile: Dictionary, lod: int) -> Dictionary:
	var k := Yard.new()
	k.gen = gen
	k.ox = (id.x + 0.5) * TILE
	k.oz = (id.y + 0.5) * TILE
	k.lod = lod
	for l: Dictionary in tile["lots"]:
		k.lot(l)
	for f: Array in tile["farms"]:
		k.farm(f[0], f[1], f[2])
	var out := {"ox": k.ox, "oz": k.oz, "lod": lod, "empty": false}
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var meshes := {}
	for part: Array in [["walls", k.walls], ["shops", k.shops], ["roofs", k.roofs]]:
		var arr: Array = (part[1] as Surf).arrays()
		if not arr.is_empty():
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
			meshes[part[0]] = mesh
	for part: Array in [["tar", k.tar], ["paint", k.paint]]:
		var arr: Array = (part[1] as Sheet).arrays()
		if not arr.is_empty():
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			meshes[part[0]] = mesh
	out["meshes"] = meshes
	if lod > 0:
		return out
	for b: Array in k.boxes:
		var shape := BoxShape3D.new()
		shape.size = b[3]
		b[3] = shape
	out["boxes"] = k.boxes
	if not k.faces.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(k.faces)
		out["ground"] = shape
	var trees: PackedFloat32Array = k.trees
	var far: PackedFloat64Array = tile["trees"]
	for i in range(0, far.size(), 4):
		trees.append_array([far[i] - k.ox, far[i + 1], far[i + 2] - k.oz, far[i + 3]])
	out["trees"] = trees
	var lamps := PackedFloat32Array()
	var posts: PackedFloat64Array = tile["lamps"]
	for i in range(0, posts.size(), 4):
		lamps.append_array([posts[i] - k.ox, posts[i + 1], posts[i + 2] - k.oz, posts[i + 3]])
	out["lamps"] = lamps
	var signs: Array = []
	for s: Array in tile["signs"]:
		signs.append([Vector3(float(s[0]) - k.ox, s[1], float(s[2]) - k.oz), s[3], s[4]])
	out["signs"] = signs
	var spots: Array = k.spots
	for s: Array in tile["spots"]:
		spots.append([Vector3(float(s[0]) - k.ox, s[1], float(s[2]) - k.oz), s[3], s[4], s[5]])
	out["spots"] = spots
	return out


## One square of a town being built. Lots are laid out in their own measure: u metres to the
## right along the street, v metres from the middle towards the street.
class Yard:
	var gen: WorldGen
	var ox := 0.0
	var oz := 0.0
	var lod := 0
	var walls := Surf.new()
	var shops := Surf.new()
	var roofs := Surf.new()
	var tar := Sheet.new()
	var paint := Sheet.new()
	var faces := PackedVector3Array()
	var boxes: Array = []
	var trees := PackedFloat32Array()
	var spots: Array = []
	var rng := RandomNumberGenerator.new()
	# The lot in hand.
	var mid := Vector3.ZERO
	var a := Vector3.RIGHT # along the street
	var o := Vector3.BACK # away from the street
	var w := 10.0
	var d := 10.0

	func at(u: float, v: float, up: float = 0.0) -> Vector3:
		return mid + a * u - o * v + Vector3(0.0, up, 0.0)

	func lot(l: Dictionary) -> void:
		var use := int(l["use"])
		if lod == 2 and not use in [LotUse.FLATS, LotUse.OFFICE, LotUse.TOWER, LotUse.CHURCH, LotUse.HOSPITAL, LotUse.HOTEL, LotUse.STADIUM, LotUse.FACTORY, LotUse.WAREHOUSE, LotUse.SHOP, LotUse.TERRACE, LotUse.HALL, LotUse.STATION, LotUse.DEPOT, LotUse.BUS_DEPOT]:
			return
		rng.seed = int(l["seed"]) + 77
		var yaw := float(l["yaw"])
		var front := Vector3(sin(yaw), 0.0, cos(yaw))
		o = -front
		a = Vector3(o.z, 0.0, -o.x)
		mid = Vector3(float(l["x"]) - ox, float(l["y"]), float(l["z"]) - oz)
		w = float(l["w"])
		d = float(l["d"])
		var where := int(l["district"])
		if where in [2, 3, 4] and not use in [LotUse.PARK, LotUse.HOUSE, LotUse.BUS_STOP, LotUse.TAXI_RANK]:
			_slab(0.0, 0.6, w + 0.6, d + 1.8) # paved from the street to the yard behind
		match use:
			LotUse.HOUSE:
				_house(where)
			LotUse.TERRACE:
				_terrace(where)
			LotUse.FLATS:
				_flats(where)
			LotUse.SHOP, LotUse.CAFE:
				_shop(where, use == LotUse.CAFE)
			LotUse.OFFICE, LotUse.HOTEL:
				_office(where, use == LotUse.HOTEL)
			LotUse.TOWER:
				_tower()
			LotUse.SCHOOL, LotUse.HOSPITAL:
				_wings(use == LotUse.HOSPITAL)
			LotUse.CHURCH:
				_church()
			LotUse.STATION, LotUse.HALL:
				_hall(use == LotUse.STATION)
			LotUse.STADIUM:
				_stadium()
			LotUse.FACTORY, LotUse.WAREHOUSE, LotUse.BARN:
				_shed(use)
			LotUse.PARK, LotUse.SQUARE:
				_open(use == LotUse.SQUARE)
			LotUse.CAR_PARK:
				_floor(0.0, 0.0, w, d)
				_spaces(l)
			LotUse.FUEL:
				_fuel()
			LotUse.SERVICES:
				_floor(0.0, 0.0, w, d)
				_spaces(l)
				_block(0.0, -d * 0.5 + 9.0, minf(w * 0.6, 40.0), 14.0, 1, CONCRETE, {"height": 5.0, "shops": true})
			LotUse.DEPOT, LotUse.BUS_DEPOT:
				_floor(0.0, 0.0, w, d)
				_block(0.0, -d * 0.5 + d * 0.15, w - 4.0, d * 0.3 - 1.0, 0, IRON + 100, {"height": 8.5, "flat": true, "roof": IRON})
				for bay: Dictionary in l.get("bays", []):
					var p := Vector3(float(bay["x"]) - ox, float(bay["y"]) + 0.07, float(bay["z"]) - oz)
					for side: float in [-1.95, 1.95]:
						_line(p + a * side, p + a * side - o * 15.0)
			LotUse.BUS_STOP:
				_shelter()

	## A building that stands u, v from the middle of the lot. more: extra keys for _building.
	func _block(u: float, v: float, wide: float, deep: float, storeys: int, wall: int, more: Dictionary = {}) -> float:
		var b := {"w": wide, "depth": deep, "storeys": storeys, "wall": wall, "roof": PAVING, "seed": rng.randf(), "flat": true}
		b.merge(more, true)
		if lod > 0:
			b["plain"] = true
		var c := at(u, v, 0.1)
		var base := mid.y - 1.2
		var top := TownBuilder._building(shops if b.get("shops", false) else walls, roofs, c, a, o, b, base, rng)
		if lod == 0:
			boxes.append([Vector3(c.x, (base + top) * 0.5, c.z), a, o, Vector3(wide, top - base, deep)])
		return top

	func _house(where: int) -> void:
		var wide := clampf(w - rng.randf_range(3.0, 6.0), 6.5, 13.0)
		var deep := minf(rng.randf_range(7.0, 9.0), d - 4.0)
		var v := d * 0.5 - rng.randf_range(4.5, 6.5) - deep * 0.5
		v = maxf(v, -d * 0.5 + deep * 0.5)
		var wall: int = [PLASTER, PLASTER, YELLOW, STONE, STONE, BRICK, PLANKS][rng.randi() % 7] if where != 6 else [BRICK, BRICK, PLASTER, YELLOW, PLASTER][rng.randi() % 5]
		var u := rng.randf_range(-0.5, 0.5) * (w - wide - 1.0)
		_block(u, v, wide, deep, 1 if rng.randf() < 0.3 else 2, wall, {"flat": false, "roof": TILES if rng.randf() < 0.6 else SLATE, "pitch": rng.randf_range(0.6, 0.85), "chimney": rng.randf() < 0.7})
		if w - wide > 4.6 and rng.randf() < 0.55:
			# A drive beside the house, often with a car on it.
			var side := -signf(u) if absf(u) > 0.2 else 1.0
			var du := side * (w * 0.5 - 1.7)
			_floor(du, d * 0.5 - 4.0, 2.8, 8.0)
			spots.append([at(du, d * 0.5 - 4.2, 0.08), o if rng.randf() < 0.7 else -o, rng.randf() * 0.8, rng.randf()])

	func _terrace(where: int) -> void:
		var deep := minf(rng.randf_range(9.0, 11.0), d - 0.5)
		var set_back := 0.2 if where in [2, 3, 4] else minf(2.5, d - deep)
		_block(0.0, d * 0.5 - set_back - deep * 0.5, w - 0.04, deep, 3 if rng.randf() < 0.35 else 2, [BRICK, BRICK, PLASTER, PLASTER, YELLOW, STONE][rng.randi() % 6], {"flat": rng.randf() < 0.1, "roof": SLATE if rng.randf() < 0.55 else TILES, "pitch": rng.randf_range(0.55, 0.8), "street_ridge": true, "chimney": rng.randf() < 0.6})

	func _flats(where: int) -> void:
		var deep := minf(13.0, d - 3.0)
		var floors := 3 + rng.randi() % 3 + (2 if where == 3 else 0) + (rng.randi() % 5 if where == 5 else 0)
		_block(0.0, d * 0.5 - deep * 0.5 - (0.3 if where in [3, 4] else minf(5.0, d - deep)), w - (0.04 if where in [3, 4] else 4.0), deep, floors, [CONCRETE, BRICK, PLASTER, PLASTER, YELLOW][rng.randi() % 5], {"plant": true})

	func _shop(where: int, cafe: bool) -> void:
		var deep := minf(rng.randf_range(11.0, 14.0), d - 0.5)
		var floors := 2 + rng.randi() % 2 + (1 + rng.randi() % 3 if where == 3 else 0)
		if cafe:
			floors = 2
		var steep := where != 3 and rng.randf() < 0.75
		_block(0.0, d * 0.5 - 0.2 - deep * 0.5, w - 0.04, deep, floors, [PLASTER, BRICK, STONE, YELLOW, PLASTER, BRICK][rng.randi() % 6], {"shops": true, "flat": not steep, "street_ridge": true, "roof": (SLATE if rng.randf() < 0.5 else TILES) if steep else PAVING, "pitch": 0.65, "plant": floors > 3, "chimney": steep and rng.randf() < 0.6})

	func _office(where: int, hotel: bool) -> void:
		var deep := minf(18.0, d - 1.0)
		var floors := 4 + rng.randi() % 4 + (rng.randi() % 5 if where == 3 else 0)
		_block(0.0, d * 0.5 - 0.3 - deep * 0.5, w - 0.04, deep, floors, [CONCRETE, CONCRETE, STONE, PLASTER][rng.randi() % 4] if not hotel else PLASTER, {"shops": true, "plant": true})

	func _tower() -> void:
		var wide := minf(w - 1.0, 40.0)
		var deep := minf(d - 1.0, 34.0)
		_block(0.0, d * 0.5 - 0.5 - deep * 0.5, wide, deep, 3, CONCRETE, {"shops": true})
		var floors := 11 + rng.randi() % 14
		_block(rng.randf_range(-0.1, 0.1) * wide, d * 0.5 - 0.5 - deep * 0.5, minf(wide * 0.72, 27.0), minf(deep * 0.75, 23.0), floors, CONCRETE if rng.randf() < 0.7 else STONE, {"plant": true})

	func _wings(hospital: bool) -> void:
		_floor(0.0, d * 0.5 - 7.0, w - 2.0, 14.0)
		var floors := 5 + rng.randi() % 3 if hospital else 2 + rng.randi() % 2
		var wall: int = [PLASTER, CONCRETE][rng.randi() % 2] if hospital else [BRICK, YELLOW][rng.randi() % 2]
		var deep := minf(15.0, d * 0.35)
		_block(0.0, d * 0.5 - 15.0 - deep * 0.5, w - 5.0, deep, floors, wall, {"plant": true})
		var back := d - 15.0 - deep - 2.0
		if back > 9.0:
			_block(-w * 0.5 + 2.5 + 7.0, -d * 0.5 + 1.0 + back * 0.5, 14.0, back, maxi(floors - 1, 1), wall)
			if hospital and w > 45.0:
				_block(w * 0.5 - 9.5, -d * 0.5 + 1.0 + back * 0.5, 14.0, back, floors + 2, wall, {"plant": true})

	func _church() -> void:
		var wide := minf(11.0, w - 3.0)
		var deep := minf(24.0, d - 9.0)
		var wall: int = STONE if rng.randf() < 0.75 else BRICK
		# The nave runs back from the street, with the tower before it.
		_block(0.0, d * 0.5 - 8.0 - deep * 0.5, wide, deep, 0, wall, {"height": 8.5, "flat": false, "roof": SLATE, "pitch": 1.2})
		var c := at(0.0, d * 0.5 - 6.0, 0.1)
		var high := rng.randf_range(16.0, 21.0)
		_block(0.0, d * 0.5 - 6.0, 6.2, 6.2, 0, wall, {"height": high})
		if rng.randf() < 0.7:
			var tip := c + Vector3(0.0, high + rng.randf_range(9.0, 15.0), 0.0)
			var ring: Array[Vector3] = [c - a * 3.1 - o * 3.1, c + a * 3.1 - o * 3.1, c + a * 3.1 + o * 3.1, c - a * 3.1 + o * 3.1]
			for i in 4:
				var p := ring[i] + Vector3(0.0, high + 0.3, 0.0)
				var q := ring[(i + 1) % 4] + Vector3(0.0, high + 0.3, 0.0)
				var n := (q - p).cross(tip - p).normalized()
				if n.dot((p + q) * 0.5 - c) < 0.0:
					n = -n
				roofs.tri(p, q, tip, n, Vector2.ZERO, Vector2(6.0, 0.0), Vector2(3.0, 12.0), Color(0.8, 0.85, 0.85), Vector4(SLATE, 0.0, 0.0, 0.0))

	func _hall(station: bool) -> void:
		_floor(0.0, d * 0.5 - 6.0, w - 1.0, 12.0)
		var wide := minf(w - 4.0, 60.0 if station else 30.0)
		var deep := minf(16.0, d - 14.0)
		var v := d * 0.5 - 12.5 - deep * 0.5
		_block(0.0, v, wide, deep, 2 if station else 3, [STONE, YELLOW, BRICK][rng.randi() % 3], {"flat": false, "street_ridge": true, "roof": SLATE, "pitch": 0.7, "shops": station})
		_block((wide * 0.5 - 4.0) if station else 0.0, v + (0.0 if station else deep * 0.5 - 2.4), 5.6, 5.6, 0, STONE, {"height": 19.0 if station else 23.0})
		if station:
			# Platforms behind, under a long roof.
			var y := -d * 0.5 + 6.0
			if v - deep * 0.5 - y > 4.0:
				_canopy(0.0, y, minf(w - 4.0, 110.0), 7.0, 5.0)

	func _stadium() -> void:
		_floor(0.0, 0.0, w, d)
		var rx := w * 0.5 - 4.0
		var rz := d * 0.5 - 4.0
		var sides := 36
		var high := clampf(minf(w, d) * 0.17, 9.0, 26.0)
		var grey := Color(1.1, 1.1, 1.12)
		for i in sides:
			var p: Array[Vector3] = []
			for k in 2:
				var t := TAU * (i + k) / sides
				# Between an ellipse and a box, as stands are.
				var x := signf(cos(t)) * pow(absf(cos(t)), 0.72)
				var y := signf(sin(t)) * pow(absf(sin(t)), 0.72)
				p.append(at(x * rx, y * rz))
				p.append(at(x * rx * 0.62, y * rz * 0.62))
			var out := (p[0] + p[2] - mid * 2.0).normalized()
			out.y = 0.0
			var up := Vector3(0.0, high, 0.0)
			var len := (p[2] - p[0]).length()
			walls.quad(p[0] - Vector3(0.0, 1.0, 0.0), p[2] - Vector3(0.0, 1.0, 0.0), p[2] + up, p[0] + up, out, Vector2(0.0, -1.0), Vector2(len, -1.0), Vector2(len, high), Vector2(0.0, high), grey, Vector4(CONCRETE, len, 0.0, 0.5))
			var slope := (Vector3.UP * (rx * 0.38) - out * high).normalized()
			roofs.quad(p[0] + up, p[2] + up, p[3] + Vector3(0.0, 1.2, 0.0), p[1] + Vector3(0.0, 1.2, 0.0), slope, Vector2.ZERO, Vector2(len, 0.0), Vector2(len, 20.0), Vector2(0.0, 20.0), Color(0.35, 0.45, 0.75), Vector4(IRON, 0.0, 0.0, 0.0))
			# A roof over the stands.
			var r0 := p[0] + up + Vector3(0.0, 4.0, 0.0)
			var r1 := p[2] + up + Vector3(0.0, 4.0, 0.0)
			var r2 := p[3].lerp(p[2], 0.35) + up + Vector3(0.0, 5.0, 0.0)
			var r3 := p[1].lerp(p[0], 0.35) + up + Vector3(0.0, 5.0, 0.0)
			roofs.quad(r0, r1, r2, r3, Vector3.UP, Vector2.ZERO, Vector2(len, 0.0), Vector2(len, 14.0), Vector2(0.0, 14.0), grey, Vector4(IRON, 0.0, 0.0, 0.0))
			roofs.quad(r0, r1, r2, r3, Vector3.DOWN, Vector2.ZERO, Vector2(len, 0.0), Vector2(len, 14.0), Vector2(0.0, 14.0), grey * 0.5, Vector4(IRON, 0.0, 0.0, 0.0))
			walls.quad(p[0] + up, p[2] + up, r1, r0, out, Vector2(0.0, 0.0), Vector2(len, 0.0), Vector2(len, 4.0), Vector2(0.0, 4.0), Color(0.5, 0.55, 0.7), Vector4(CONCRETE, len, 0.0, 0.5))
			if lod == 0:
				var c := (p[0] + p[1] + p[2] + p[3]) * 0.25
				var side := Vector3(out.z, 0.0, -out.x)
				boxes.append([c + up * 0.5, side, out, Vector3(len + 1.0, high, (p[0] - p[1]).length())])
		# The pitch.
		var turf := Color(0.35, 0.75, 0.2)
		roofs.quad(at(-rx * 0.5, -rz * 0.5, 0.15), at(rx * 0.5, -rz * 0.5, 0.15), at(rx * 0.5, rz * 0.5, 0.15), at(-rx * 0.5, rz * 0.5, 0.15), Vector3.UP, Vector2.ZERO, Vector2(60.0, 0.0), Vector2(60.0, 90.0), Vector2(0.0, 90.0), turf, Vector4(PAVING, 0.0, 0.0, 0.0))

	func _shed(use: int) -> void:
		if use == LotUse.BARN:
			_block(0.0, d * 0.5 - 5.0 - minf(10.0, d - 6.0) * 0.5, minf(w - 2.0, 18.0), minf(10.0, d - 6.0), 0, PLANKS if rng.randf() < 0.6 else IRON + 100, {"height": rng.randf_range(4.0, 5.4), "flat": false, "roof": IRON, "pitch": 0.4})
			return
		var yard := clampf(d * 0.28, 8.0, 20.0)
		_floor(0.0, d * 0.5 - yard * 0.5, w - 1.0, yard)
		var deep := d - yard - 2.0
		var high := rng.randf_range(6.5, 11.0)
		if use == LotUse.WAREHOUSE:
			_block(0.0, -d * 0.5 + 1.0 + deep * 0.5, w - 4.0, deep, 0, IRON + 100, {"height": high, "flat": false, "roof": IRON, "pitch": 0.16})
			return
		# A works: an office at the front, a long shed behind and a chimney.
		_block(0.0, -d * 0.5 + 1.0 + deep * 0.5, w - 4.0, deep, 0, BRICK if rng.randf() < 0.6 else IRON + 100, {"height": high, "flat": false, "roof": IRON, "pitch": 0.24})
		_block(-w * 0.25, d * 0.5 - yard + 1.0, minf(16.0, w * 0.4), 9.0, 2, BRICK, {})
		if rng.randf() < 0.45:
			_block(w * 0.5 - 5.0, -d * 0.5 + 6.0, 2.2, 2.2, 0, BRICK, {"height": rng.randf_range(20.0, 32.0)})

	func _open(square: bool) -> void:
		if square:
			_slab(0.0, 0.0, w, d)
			_block(0.0, 0.0, 3.4, 3.4, 0, STONE, {"height": 1.1})
			_block(0.0, 0.0, 1.1, 1.1, 0, STONE, {"height": 5.5})
		else:
			_slab(0.0, 0.0, 2.4, d)
			_slab(0.0, 0.0, w, 2.4)
		if lod > 0:
			return
		var count := int(w * d / (260.0 if square else 120.0))
		for i in mini(count, 60):
			var u := rng.randf_range(-0.46, 0.46) * w
			var v := rng.randf_range(-0.46, 0.46) * d
			if square:
				# In rows round the edge.
				if rng.randf() < 0.5:
					u = signf(u) * (w * 0.5 - 3.0)
				else:
					v = signf(v) * (d * 0.5 - 3.0)
			elif absf(u) < 3.0 or absf(v) < 3.0:
				continue
			var p := at(u, v)
			trees.append_array([p.x, mid.y, p.z, rng.randf_range(0.55, 1.0)])

	func _fuel() -> void:
		_floor(0.0, 0.0, w, d)
		_block(0.0, -d * 0.5 + 5.0, minf(w * 0.55, 18.0), 8.0, 1, PLASTER, {"height": 4.2, "shops": true})
		var wide := minf(w * 0.6, 22.0)
		_canopy(0.0, d * 0.12, wide, 9.0, 5.2)
		for u: float in [-wide * 0.28, wide * 0.28]:
			_slab(u, d * 0.12, 1.4, 7.0)
			for v: float in [-2.0, 2.0]:
				_block(u, d * 0.12 + v, 0.7, 1.0, 0, IRON + 100, {"height": 1.7})

	func _shelter() -> void:
		# The lot is a strip of the pavement: a roof, a back wall and a post.
		_canopy(0.0, 0.0, 4.2, 1.5, 2.5)
		_block(0.0, -0.75, 4.0, 0.08, 0, IRON + 100, {"height": 2.3})

	## A flat roof on posts.
	func _canopy(u: float, v: float, wide: float, deep: float, high: float) -> void:
		var c := at(u, v, high)
		var r := a * wide * 0.5
		var f := o * deep * 0.5
		var up := Vector3(0.0, 0.5 if deep > 3.0 else 0.12, 0.0)
		var tint := Color(1.2, 1.2, 1.2)
		var cu := Vector4(IRON, 0.0, 0.0, 0.0)
		var q: Array[Vector3] = [c - r - f, c + r - f, c + r + f, c - r + f]
		roofs.quad(q[0] + up, q[1] + up, q[2] + up, q[3] + up, Vector3.UP, Vector2.ZERO, Vector2(wide, 0.0), Vector2(wide, deep), Vector2(0.0, deep), tint, cu)
		roofs.quad(q[0], q[1], q[2], q[3], Vector3.DOWN, Vector2.ZERO, Vector2(wide, 0.0), Vector2(wide, deep), Vector2(0.0, deep), tint * 0.7, cu)
		var n: Array[Vector3] = [-o, a, o, -a]
		for i in 4:
			roofs.quad(q[i], q[(i + 1) % 4], q[(i + 1) % 4] + up, q[i] + up, n[i], Vector2.ZERO, Vector2(1.0, 0.0), Vector2(1.0, 0.2), Vector2(0.0, 0.2), Color(0.8, 0.2, 0.15), cu)
		var posts := maxi(2, int(wide / 9.0) + 1)
		var thick := 0.3 if deep > 3.0 else 0.08
		for i in posts:
			var pu := u - wide * 0.5 + thick + (wide - thick * 2.0) * i / (posts - 1)
			TownBuilder._box(walls, roofs, at(pu, v), a, o, thick, thick, high, CONCRETE, Color(0.8, 0.82, 0.85))
			if lod == 0:
				boxes.append([at(pu, v, high * 0.5), a, o, Vector3(thick, high, thick)])

	## Asphalt over a part of the lot, solid under wheels.
	func _floor(u: float, v: float, wide: float, deep: float) -> void:
		if lod == 2:
			return
		var p := at(u - wide * 0.5, v + deep * 0.5, 0.05)
		var q := at(u + wide * 0.5, v + deep * 0.5, 0.05)
		var r := at(u + wide * 0.5, v - deep * 0.5, 0.05)
		var s := at(u - wide * 0.5, v - deep * 0.5, 0.05)
		tar.quad(p, q, r, s)
		if lod == 0:
			faces.append_array([p, r, q, p, s, r])

	func _slab(u: float, v: float, wide: float, deep: float) -> void:
		if lod == 2:
			return
		var p := at(u - wide * 0.5, v + deep * 0.5, 0.08)
		var q := at(u + wide * 0.5, v + deep * 0.5, 0.08)
		var r := at(u + wide * 0.5, v - deep * 0.5, 0.08)
		var s := at(u - wide * 0.5, v - deep * 0.5, 0.08)
		roofs.quad(p, q, r, s, Vector3.UP, Vector2.ZERO, Vector2(wide, 0.0), Vector2(wide, deep), Vector2(0.0, deep), Color(1.0, 1.0, 0.98), Vector4(PAVING, 0.0, 0.0, 1.5))

	func _line(p: Vector3, q: Vector3) -> void:
		if lod > 0:
			return
		var side := Vector3(p.z - q.z, 0.0, q.x - p.x).normalized() * 0.05
		paint.quad(p - side, p + side, q + side, q - side)

	func _spaces(l: Dictionary) -> void:
		for s: Dictionary in l.get("spaces", []):
			var p := Vector3(float(s["x"]) - ox, float(s["y"]) + 0.07, float(s["z"]) - oz)
			var yaw := float(s["yaw"])
			var nose := Vector3(sin(yaw), 0.0, cos(yaw))
			var side := Vector3(nose.z, 0.0, -nose.x) * float(s["w"]) * 0.5
			var half := nose * float(s["d"]) * 0.5
			_line(p - side - half, p - side + half)
			_line(p + side - half, p + side + half)
			spots.append([p, nose, rng.randf(), rng.randf()])

	## A farm beside an open road: the house, the barns and a truck in the yard.
	func farm(road: Dictionary, i0: int, i1: int) -> void:
		if lod == 2:
			return
		var pts: PackedFloat64Array = road["points"]
		rng.seed = hash([road["a_node"], road["b_node"], i0])
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var hw := float(road["half_width"])
		var pos := float(i0)
		var first := true
		while pos < i1 - 2.0:
			var house := first or rng.randf() < 0.3
			var wide := rng.randf_range(10.0, 12.0) if house else rng.randf_range(14.0, 17.0)
			var deep := 7.5 if house else 9.0
			var r := TownBuilder.road_at(road, pos + wide / STEP * 0.5)
			var out := Vector2(-float(r["tz"]), float(r["tx"])) * side
			var along := Vector2(float(r["tx"]), float(r["tz"]))
			var back := hw + rng.randf_range(11.0, 13.0) + deep * 0.5
			var c := Vector2(float(r["x"]), float(r["z"])) + out * back
			var lo := 1e9
			var hi := -1e9
			for e: Array in [[-0.5, -0.5], [0.5, -0.5], [-0.5, 0.5], [0.5, 0.5]]:
				var q := c + along * (wide * float(e[0])) + out * (deep * float(e[1]))
				var s := gen.surface_at(q.x, q.y)
				if s[4] < hw + 8.0 or s[6] < 1.2 or s[7] > 0.5:
					hi = 1e9
				lo = minf(lo, s[6])
				hi = maxf(hi, s[6])
			if hi - lo > 2.2:
				pos += 1.0
				continue
			mid = Vector3(c.x - ox, hi, c.y - oz)
			o = Vector3(out.x, 0.0, out.y)
			a = Vector3(o.z, 0.0, -o.x)
			w = wide
			d = deep
			if house:
				_block(0.0, 0.0, wide, deep, 2, [PLASTER, STONE, BRICK][rng.randi() % 3], {"flat": false, "roof": TILES if rng.randf() < 0.5 else SLATE, "pitch": 0.7, "chimney": true})
			else:
				_block(0.0, 0.0, wide, deep, 0, PLANKS if rng.randf() < 0.6 else IRON + 100, {"height": rng.randf_range(4.4, 5.4), "flat": false, "roof": IRON, "pitch": 0.4})
			if first and lod == 0:
				var yard := c + along * (wide * 0.5 + 5.0)
				spots.append([Vector3(yard.x - ox, gen.surface_at(yard.x, yard.y)[6] + 0.03, yard.y - oz), o, rng.randf() * 0.5, 0.6])
			first = false
			pos += (wide + 10.0) / STEP


static func _tint(wall: int, rng: RandomNumberGenerator) -> Color:
	var g := rng.randf_range(0.88, 1.1)
	match wall:
		PLASTER:
			var p: Color = PASTELS[rng.randi() % PASTELS.size()]
			return Color(p.r * g, p.g * g, p.b * g)
		YELLOW:
			return Color(1.3 * g, 1.22 * g, 1.05 * g)
		PLANKS:
			if rng.randf() < 0.35:
				return [Color(1.1, 0.5, 0.42), Color(0.55, 0.75, 0.95), Color(1.5, 1.5, 1.45), Color(0.6, 0.8, 0.6)][rng.randi() % 4]
			return Color(g * 0.9, g * 0.9, g * 0.9)
		CONCRETE:
			return Color(1.1 * g, 1.1 * g, 1.14 * g)
	return Color(g, g, g)


## One building. Returns the height of its highest point.
static func _building(walls: Surf, roofs: Surf, c: Vector3, a: Vector3, o: Vector3, lot: Dictionary, base_y: float, rng: RandomNumberGenerator) -> float:
	var w: float = lot["w"]
	var depth: float = lot["depth"]
	var storeys: int = lot["storeys"]
	var wall: int = lot["wall"]
	var seed_w: float = clampf(float(lot["seed"]), 0.001, 0.999)
	var tint := _tint(wall, rng)
	var iron_walls := wall >= 100
	var wall_surf := roofs if iron_walls else walls
	if iron_walls:
		wall = wall - 100
		tint = Color(0.8, 0.82, 0.8)
	var flat: bool = lot.get("flat", false)
	var wall_h: float = float(lot.get("height", storeys * STOREY + 0.25))
	var y1 := c.y + wall_h + (0.35 if flat else 0.0)
	var hw := w * 0.5
	var hd := depth * 0.5
	# Four walls: the street front first.
	var corners := [c - a * hw - o * hd, c + a * hw - o * hd, c + a * hw + o * hd, c - a * hw + o * hd]
	var normals := [-o, a, o, -a]
	for k in 4:
		var p0: Vector3 = corners[k]
		var p1: Vector3 = corners[(k + 1) % 4]
		var length := (p1 - p0).length()
		var cu := Vector4(wall, length, storeys, seed_w + (1.0 if k == 0 else 0.0))
		var b0 := Vector3(p0.x, base_y, p0.z)
		var b1 := Vector3(p1.x, base_y, p1.z)
		var t0 := Vector3(p0.x, y1, p0.z)
		var t1 := Vector3(p1.x, y1, p1.z)
		wall_surf.quad(b0, b1, t1, t0, normals[k], Vector2(0.0, base_y - c.y), Vector2(length, base_y - c.y), Vector2(length, y1 - c.y), Vector2(0.0, y1 - c.y), tint, cu)
	var plain: bool = lot.get("plain", false)
	if storeys >= 2 and flat and not plain:
		_front_trim(walls, corners[0], a, -o, w, y1, storeys, rng)
	if storeys >= 3 and flat and not plain and seed_w > 0.35 and seed_w < 0.72:
		_balconies(walls, corners[0], a, -o, w, c.y, storeys, seed_w)
	if storeys >= 2 and not plain and bool(lot.get("shops", false)):
		_awnings(roofs, corners[0], a, -o, w, c.y, seed_w, rng)
	var roof_layer: int = lot["roof"]
	var roof_tint := Color(1.0, 1.0, 1.0) * rng.randf_range(0.85, 1.05)
	var top := y1
	if flat:
		roofs.quad(Vector3(corners[0].x, y1, corners[0].z), Vector3(corners[1].x, y1, corners[1].z), Vector3(corners[2].x, y1, corners[2].z), Vector3(corners[3].x, y1, corners[3].z), Vector3.UP, Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, depth), Vector2(0.0, depth), Color(0.5, 0.5, 0.52), Vector4(PAVING, 0.0, 0.0, 0.0))
		if lot.get("plant", false):
			# Stair head or plant room on the roof.
			var pc := c + a * rng.randf_range(-hw * 0.4, hw * 0.4) + o * rng.randf_range(-hd * 0.3, hd * 0.3)
			pc.y = y1
			_box(walls, roofs, pc, a, o, rng.randf_range(3.0, 5.0), rng.randf_range(3.0, 4.0), 2.6, CONCRETE, Color(1.0, 1.0, 1.02))
			top = y1 + 2.6
		return top
	# Pitched roof. The ridge runs along the street in terraces, otherwise along the longer side.
	var street_ridge: bool = lot.get("street_ridge", false) or w >= depth
	var ridge := a if street_ridge else o
	var span := o if street_ridge else a
	var hl := hw if street_ridge else hd
	var hs := hd if street_ridge else hw
	var pitch: float = lot.get("pitch", 0.7)
	var rise := hs * pitch
	var eave := 0.38
	var verge := 0.22
	var yr := y1 + rise
	var slope_len := sqrt(1.0 + pitch * pitch)
	for sgn: float in [-1.0, 1.0]:
		var e0 := c + span * sgn * (hs + eave) - ridge * (hl + verge)
		var e1 := c + span * sgn * (hs + eave) + ridge * (hl + verge)
		e0.y = y1 - eave * pitch
		e1.y = e0.y
		var r0 := c - ridge * (hl + verge)
		var r1 := c + ridge * (hl + verge)
		r0.y = yr
		r1.y = yr
		var nrm := (Vector3.UP + span * sgn * pitch).normalized()
		var run := (hs + eave) * slope_len
		var length := (hl + verge) * 2.0
		roofs.quad(e0, e1, r1, r0, nrm, Vector2(0.0, 0.0), Vector2(length, 0.0), Vector2(length, run), Vector2(0.0, run), roof_tint, Vector4(roof_layer, 0.0, 0.0, 0.0))
		if plain:
			continue
		# The underside, so the eaves are not see-through from the street.
		roofs.quad(e0, e1, r1, r0, -nrm, Vector2(0.0, 0.0), Vector2(length, 0.0), Vector2(length, run), Vector2(0.0, run), Color(0.25, 0.23, 0.21), Vector4(PAVING, 0.0, 0.0, 0.0))
	# Gable ends.
	for sgn: float in [-1.0, 1.0]:
		var g0 := c + ridge * sgn * hl - span * hs
		var g1 := c + ridge * sgn * hl + span * hs
		var g2 := c + ridge * sgn * hl
		g0.y = y1
		g1.y = y1
		g2.y = yr
		wall_surf.tri(g0, g1, g2, ridge * sgn, Vector2(0.0, y1 - c.y), Vector2(hs * 2.0, y1 - c.y), Vector2(hs, yr - c.y), tint, Vector4(wall, hs * 2.0, 0.0, seed_w))
	top = yr
	if lot.get("chimney", false):
		var cc := c + ridge * (hl * rng.randf_range(0.35, 0.7) * (1.0 if rng.randf() < 0.5 else -1.0)) + span * 0.5
		cc.y = y1 + rise * 0.6
		_box(walls, roofs, cc, a, o, 0.6, 0.6, rise * 0.4 + 0.9, BRICK, Color(0.85, 0.8, 0.8))
		top = yr + 0.9
	return top


## A slab standing out from the street front: from `left` along the wall, `y0` to `y1` high.
static func _slab(surf: Surf, left: Vector3, a: Vector3, out: Vector3, w: float, y0: float, y1: float, jut: float, layer: int, tint: Color) -> void:
	var l0 := Vector3(left.x, y0, left.z)
	var l1 := Vector3(left.x, y1, left.z)
	var r := a * w
	var o := out * jut
	var cu := Vector4(layer, w, 0.0, 0.5)
	surf.quad(l0 + o, l0 + o + r, l1 + o + r, l1 + o, out, Vector2(0.0, y0), Vector2(w, y0), Vector2(w, y1), Vector2(0.0, y1), tint, cu)
	surf.quad(l1, l1 + r, l1 + r + o, l1 + o, Vector3.UP, Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, jut), Vector2(0.0, jut), tint, cu)
	surf.quad(l0, l0 + r, l0 + r + o, l0 + o, Vector3.DOWN, Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, jut), Vector2(0.0, jut), tint * 0.7, cu)
	surf.quad(l0, l0 + o, l1 + o, l1, -a, Vector2(0.0, y0), Vector2(jut, y0), Vector2(jut, y1), Vector2(0.0, y1), tint, cu)
	surf.quad(l0 + r, l0 + r + o, l1 + r + o, l1 + r, a, Vector2(0.0, y0), Vector2(jut, y0), Vector2(jut, y1), Vector2(0.0, y1), tint, cu)


## Cornice under the parapet, and a string course above the ground floor.
static func _front_trim(walls: Surf, left: Vector3, a: Vector3, out: Vector3, w: float, top: float, storeys: int, rng: RandomNumberGenerator) -> void:
	var pale := Color(1.25, 1.22, 1.16) * rng.randf_range(0.85, 1.05)
	_slab(walls, left, a, out, w, top - 0.55, top - 0.2, 0.32, CONCRETE, pale)
	_slab(walls, left, a, out, w, top - 0.2, top + 0.06, 0.45, CONCRETE, pale)
	if storeys >= 3:
		var foot := top - 0.35 - storeys * STOREY - 0.25
		_slab(walls, left, a, out, w, foot + STOREY - 0.02, foot + STOREY + 0.2, 0.14, CONCRETE, pale)


## Balconies in one or two columns up the front: a slab and a solid railing.
static func _balconies(walls: Surf, left: Vector3, a: Vector3, out: Vector3, w: float, floor_y: float, storeys: int, seed_w: float) -> void:
	# The same bays as the windows (see building.gdshader).
	var bays := maxf(1.0, floorf(w / lerpf(2.5, 3.3, seed_w)))
	var bay := w / bays
	for which: int in ([1, int(bays) - 2] if bays >= 5.0 else [int(bays) / 2]):
		for level in range(1, storeys):
			var at := left + a * (bay * which + 0.25)
			var y := floor_y + level * STOREY + 0.62
			_slab(walls, at, a, out, bay - 0.5, y, y + 0.13, 1.0, CONCRETE, Color(1.1, 1.1, 1.1))
			_slab(walls, at + out * 0.94, a, out, bay - 0.5, y + 0.13, y + 0.78, 0.06, CONCRETE, Color(0.5, 0.52, 0.55))


## Sloping cloth awnings over some of the shop windows.
static func _awnings(roofs: Surf, left: Vector3, a: Vector3, out: Vector3, w: float, floor_y: float, seed_w: float, rng: RandomNumberGenerator) -> void:
	var bays := maxf(1.0, floorf(w / lerpf(2.5, 3.3, seed_w)))
	var bay := w / bays
	var cloth: Color = [Color(0.75, 0.12, 0.1), Color(0.1, 0.32, 0.2), Color(0.12, 0.2, 0.42), Color(1.4, 1.3, 1.1), Color(0.8, 0.5, 0.12)][rng.randi() % 5]
	for i in int(bays):
		if i == int(floorf(bays * 0.5)) or rng.randf() > 0.55:
			continue
		var p0 := left + a * (bay * i + 0.15)
		p0.y = floor_y + 2.75
		var p1 := p0 + a * (bay - 0.3)
		var d := out * 1.15 + Vector3(0.0, -0.5, 0.0)
		var n := (Vector3.UP + out * 0.45).normalized()
		var cu := Vector4(PAVING, 0.0, 0.0, 1.95)
		for side: float in [1.0, -1.0]:
			roofs.quad(p0, p1, p1 + d, p0 + d, n * side, Vector2.ZERO, Vector2(bay, 0.0), Vector2(bay, 1.2), Vector2(0.0, 1.2), cloth if side > 0.0 else cloth * 0.6, cu)
			roofs.quad(p0 + d, p1 + d, p1 + d + Vector3(0.0, -0.22, 0.0), p0 + d + Vector3(0.0, -0.22, 0.0), out * side, Vector2.ZERO, Vector2(bay, 0.0), Vector2(bay, 0.2), Vector2(0.0, 0.2), cloth, cu)


## A plain box standing on a point: chimneys and roof plant.
static func _box(walls: Surf, roofs: Surf, c: Vector3, a: Vector3, o: Vector3, w: float, depth: float, height: float, layer: int, tint: Color) -> void:
	var hw := w * 0.5
	var hd := depth * 0.5
	var corners := [c - a * hw - o * hd, c + a * hw - o * hd, c + a * hw + o * hd, c - a * hw + o * hd]
	var normals := [-o, a, o, -a]
	var up := Vector3(0.0, height, 0.0)
	for k in 4:
		var p0: Vector3 = corners[k]
		var p1: Vector3 = corners[(k + 1) % 4]
		var length := (p1 - p0).length()
		walls.quad(p0, p1, p1 + up, p0 + up, normals[k], Vector2(0.0, 0.0), Vector2(length, 0.0), Vector2(length, height), Vector2(0.0, height), tint, Vector4(layer, length, 0.0, 0.5))
	roofs.quad(corners[0] + up, corners[1] + up, corners[2] + up, corners[3] + up, Vector3.UP, Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, depth), Vector2(0.0, depth), Color(0.4, 0.4, 0.4), Vector4(PAVING, 0.0, 0.0, 0.0))
