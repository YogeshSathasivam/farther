class_name TownBuilder
extends RefCounted
## Works out what stands along one built-up stretch of a road (houses, paving,
## street lamps, signs, parking places) and builds the meshes for it. Runs on
## a worker thread: it touches nothing in the scene.

const STEP := 6.0
const STOREY := 3.0
# Layers of the wall sheet and of the roof sheet (see tools/build_buildings.py).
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
const PARK_W := 2.5 # parking strip beside the road in towns
const PAVE_W := 2.7 # pavement beyond it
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


static func build(gen: WorldGen, d: Dictionary, i0: int, i1: int, kind: int, seed_value: int, drive_side: float) -> Dictionary:
	var pts: PackedFloat64Array = d["points"]
	var built: PackedByteArray = d["built"]
	var bridge: PackedByteArray = d["bridge"]
	var n := pts.size() / 2
	var hw := float(d["half_width"])
	var ax := pts[i0 * 2]
	var az := pts[i0 * 2 + 1]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var walls := Surf.new()
	var roofs := Surf.new()
	var ground := Surf.new()
	var boxes: Array = []
	var lamps := PackedFloat32Array()
	var signs: Array = []
	var spots: Array = []
	var ground_faces := PackedVector3Array()
	var paved := kind == 2 or kind == 3
	# Which end the settlement's own junction is at, and how far from it this stretch begins.
	var at_a := i0 == 0
	var node_radius := float(d["a_radius"] if at_a else d["b_radius"])
	var skip := int(ceil((node_radius + 9.0) / STEP)) if kind != 4 else 0
	var reach := float(RoadCursor.TOWN_REACH[kind]) if kind < 4 else 1.0
	var from := i0 + skip if at_a else i0
	var to := i1 if at_a else i1 - skip
	if kind == 4:
		from = i0
		to = i1
	if to - from < 2:
		return {"empty": true}

	# Paving, lamps and parking follow the road point by point.
	if paved:
		for side: float in [-1.0, 1.0]:
			var prev: Array = []
			for i in range(from, to + 1):
				var here: Array = []
				if bridge[i] == 0 and built[i] == kind:
					var r := road_at(d, float(i))
					var right := Vector2(-float(r["tz"]), float(r["tx"])) * side
					var outer_x: float = float(r["x"]) + right.x * (hw + PARK_W + PAVE_W)
					var outer_z: float = float(r["z"]) + right.y * (hw + PARK_W + PAVE_W)
					var s := gen.surface_at(outer_x, outer_z)
					if s[4] >= hw + PARK_W + PAVE_W - 0.9 and s[1] >= 0.0 and s[3] < 11.9:
						var lat_c := side * (hw + 1.6)
						var y: float = float(r["y"]) + float(r["bank"]) * lat_c
						here = [Vector3(float(r["x"]) - ax, y, float(r["z"]) - az), Vector3(right.x, 0.0, right.y), float(i - from) * STEP]
						# A lamp every thirty metres, on alternate sides.
						if (i - from) % 5 == 2 and (((i - from) / 5) % 2 == 0) == (side > 0.0):
							var lp: Vector3 = here[0] + here[1] * (hw + PARK_W + 0.35) + Vector3(0.0, KERB, 0.0)
							lamps.append_array([lp.x, lp.y, lp.z, atan2(-right.x, -right.y)])
						# A place to park in each gap between lamps.
						var r_spot := rng.randf()
						if not prev.is_empty() and (i - from) % 5 != 2:
							var mid: Vector3 = ((here[0] as Vector3) + (prev[0] as Vector3)) * 0.5 + (here[1] as Vector3) * (hw + 1.32) + Vector3(0.0, 0.04, 0.0)
							var along := Vector3(float(r["tx"]), 0.0, float(r["tz"])) * side * drive_side
							spots.append([mid, along, r_spot, rng.randf()])
				if not prev.is_empty() and not here.is_empty():
					_paving(ground, ground_faces, prev, here, hw)
				prev = here

	# Buildings, lot by lot, down each side.
	var rural_side := 1.0 if rng.randf() < 0.5 else -1.0
	for side: float in [-1.0, 1.0]:
		if kind == 4 and side != rural_side:
			continue
		var pos := float(from) * STEP
		var limit := float(to) * STEP
		var guard := 0
		while pos < limit - 5.0 and guard < 400:
			guard += 1
			var centre_i := int(pos / STEP)
			var from_node := (pos - float(i0) * STEP) if at_a else (float(i1) * STEP - pos)
			var central := clampf(1.0 - from_node / reach, 0.0, 1.0) if kind < 4 else 0.0
			var lot := _choose(kind, central, rng)
			var w: float = lot["w"]
			if pos + w > limit:
				break
			var setback: float = lot["setback"]
			var depth: float = lot["depth"]
			var p0 := road_at(d, pos / STEP)
			var p1 := road_at(d, (pos + w) / STEP)
			var r0 := Vector2(-float(p0["tz"]), float(p0["tx"])) * side
			var r1 := Vector2(-float(p1["tz"]), float(p1["tx"])) * side
			var fa := Vector2(float(p0["x"]), float(p0["z"])) + r0 * (hw + setback)
			var fb := Vector2(float(p1["x"]), float(p1["z"])) + r1 * (hw + setback)
			var ba := Vector2(float(p0["x"]), float(p0["z"])) + r0 * (hw + setback + depth)
			var bb := Vector2(float(p1["x"]), float(p1["z"])) + r1 * (hw + setback + depth)
			var along2 := (fb - fa).normalized()
			var width := minf((fb - fa).length(), (bb - ba).length()) - 0.04
			var out2 := Vector2(-along2.y, along2.x)
			if out2.dot(r0) < 0.0:
				out2 = -out2
			var front_mid := (fa + fb) * 0.5
			var c2 := front_mid + out2 * (depth * 0.5)
			var ok := width >= 5.0 and bridge[clampi(centre_i, 0, n - 1)] == 0 and built[clampi(centre_i, 0, n - 1)] == kind
			var lo := 1e9
			var hi := -1e9
			if ok:
				# The plot must be this road's own ground, clear of every other road, and fairly level.
				for corner: Array in [[-0.5, 0.0], [0.5, 0.0], [-0.5, 1.0], [0.5, 1.0], [0.0, 0.5]]:
					var q := front_mid + along2 * (width * float(corner[0])) + out2 * (depth * float(corner[1]))
					var s := gen.surface_at(q.x, q.y)
					var want := hw + setback + depth * float(corner[1])
					if s[4] < want - 2.6 or s[6] < 1.2 or s[7] > 0.5 or (s[1] >= 0.0 and s[3] >= 11.9 and s[4] < 16.0):
						ok = false
						break
					lo = minf(lo, s[6])
					hi = maxf(hi, s[6])
				if hi - lo > 2.2:
					ok = false
			if not ok:
				pos += 5.0
				continue
			var floor_y := hi + 0.12
			var c := Vector3(c2.x - ax, floor_y, c2.y - az)
			var a3 := Vector3(along2.x, 0.0, along2.y)
			var o3 := Vector3(out2.x, 0.0, out2.y)
			lot["w"] = width
			var top := _building(walls, roofs, c, a3, o3, lot, lo - 0.6, rng)
			boxes.append([Vector3(c.x, (lo - 0.6 + top) * 0.5, c.z), a3, o3, Vector3(width, top - lo + 0.6, depth)])
			if kind == 4 and not bool(lot.get("barn", false)):
				# A farm has a barn beside the house and a truck in the yard.
				var yard := front_mid + along2 * (width * 0.5 + 5.0) + out2 * 2.0
				var ys := gen.surface_at(yard.x, yard.y)
				spots.append([Vector3(yard.x - ax, ys[6] + 0.03, yard.y - az), o3, rng.randf() * 0.5, 0.6])
			elif kind == 1 and rng.randf() < 0.4:
				var q := front_mid - out2 * (setback - 1.5)
				var s := gen.surface_at(q.x, q.y)
				spots.append([Vector3(q.x - ax, s[6] + 0.03, q.y - az), a3 * side * drive_side, rng.randf(), rng.randf()])
			pos += width + float(lot["gap"])

	# Lamps in villages: a few near the middle, on one side.
	if kind == 1:
		for i in range(from + 2, to, 7):
			if bridge[i] != 0:
				continue
			var r := road_at(d, float(i))
			var right := Vector2(-float(r["tz"]), float(r["tx"]))
			var q := Vector2(float(r["x"]), float(r["z"])) + right * (hw + 2.0)
			var s := gen.surface_at(q.x, q.y)
			if s[4] > hw + 1.4:
				lamps.append_array([q.x - ax, s[6], q.y - az, atan2(-right.x, -right.y)])

	# Speed limit signs where the built-up stretch begins.
	if kind >= 1 and kind <= 3:
		var edge := i1 if at_a else i0
		if edge > 2 and edge < n - 3:
			var r := road_at(d, float(edge))
			var t := Vector2(float(r["tx"]), float(r["tz"]))
			var inbound := -t if at_a else t
			for which in 2:
				var travel := inbound if which == 0 else -inbound
				var right := Vector2(-travel.y, travel.x) * drive_side
				var q := Vector2(float(r["x"]), float(r["z"])) + right * (hw + 1.5)
				var s := gen.surface_at(q.x, q.y)
				var text := "50" if which == 0 else str(int(d["speed_limit"]))
				signs.append([Vector3(q.x - ax, s[6], q.y - az), Vector3(-travel.x, 0.0, -travel.y), text])

	var mid := road_at(d, float(i0 + i1) * 0.5)
	return {"ox": ax, "oz": az, "walls": walls.arrays(), "roofs": roofs.arrays(), "ground": ground.arrays(), "ground_faces": ground_faces, "boxes": boxes, "lamps": lamps, "signs": signs, "spots": spots, "kind": kind, "mx": float(mid["x"]), "mz": float(mid["z"])}


## Parking strip, kerb and pavement between two road points on one side.
static func _paving(ground: Surf, faces: PackedVector3Array, a: Array, b: Array, hw: float) -> void:
	var pa: Vector3 = a[0]
	var pb: Vector3 = b[0]
	var ra: Vector3 = a[1]
	var rb: Vector3 = b[1]
	var ua: float = a[2]
	var ub: float = b[2]
	var up := Vector3.UP
	# Distances from the centre line, heights above the road edge, and shade.
	var cols := [[hw - 0.05, 0.03, 0.3], [hw + PARK_W, 0.03, 0.3], [hw + PARK_W, KERB, 1.25], [hw + PARK_W + 0.16, KERB, 1.25], [hw + PARK_W + 0.16, KERB, 1.0], [hw + PARK_W + PAVE_W, KERB, 1.0], [hw + PARK_W + PAVE_W, -0.5, 0.8]]
	for k in cols.size() - 1:
		var c0: Array = cols[k]
		var c1: Array = cols[k + 1]
		var v0 := pa + ra * float(c0[0]) + up * float(c0[1])
		var v1 := pa + ra * float(c1[0]) + up * float(c1[1])
		var v2 := pb + rb * float(c1[0]) + up * float(c1[1])
		var v3 := pb + rb * float(c0[0]) + up * float(c0[1])
		var flat := absf(float(c0[1]) - float(c1[1])) < 0.001
		var nrm := up if flat else (-ra if float(c1[1]) > float(c0[1]) else ra)
		var shade := float(c1[2])
		var col := Color(shade, shade, shade * (0.98 if shade > 0.5 else 1.04))
		ground.quad(v0, v1, v2, v3, nrm, Vector2(ua, float(c0[0])), Vector2(ua, float(c1[0])), Vector2(ub, float(c1[0])), Vector2(ub, float(c0[0])), col, Vector4(PAVING, 0.0, 0.0, 2.0 if shade < 0.5 else 1.5))
		if k < 5:
			faces.append_array([v0, v2, v1, v0, v3, v2])


## What to put on the next plot.
static func _choose(kind: int, central: float, rng: RandomNumberGenerator) -> Dictionary:
	var lot := {}
	match kind:
		1: # village: detached houses with gardens, now and then a shed
			if rng.randf() < 0.12:
				lot = {"w": rng.randf_range(9.0, 13.0), "depth": rng.randf_range(7.0, 9.0), "storeys": 0, "height": rng.randf_range(3.6, 4.6), "wall": PLANKS, "roof": IRON, "pitch": 0.38, "barn": true}
			else:
				lot = {"w": rng.randf_range(8.0, 12.5), "depth": rng.randf_range(6.5, 8.5), "storeys": 1 if rng.randf() < 0.45 else 2, "wall": [PLASTER, PLASTER, YELLOW, STONE, STONE, BRICK, PLANKS][rng.randi() % 7], "roof": TILES if rng.randf() < 0.6 else SLATE, "pitch": rng.randf_range(0.6, 0.85)}
			lot["setback"] = rng.randf_range(5.0, 8.5)
			lot["gap"] = rng.randf_range(5.0, 15.0)
			lot["chimney"] = rng.randf() < 0.7
		2: # town: terraces, tighter towards the middle
			var tall := 3 if rng.randf() < central else 2
			if central > 0.6 and rng.randf() < 0.3:
				tall = 4
			lot = {"w": rng.randf_range(6.5, 11.5), "depth": rng.randf_range(9.0, 11.5), "storeys": tall, "wall": [BRICK, BRICK, PLASTER, PLASTER, YELLOW, STONE, CONCRETE][rng.randi() % 7], "roof": SLATE if rng.randf() < 0.55 else TILES, "pitch": rng.randf_range(0.55, 0.8)}
			lot["flat"] = rng.randf() < 0.18
			lot["street_ridge"] = true
			lot["setback"] = PARK_W + PAVE_W + 0.25
			lot["gap"] = 0.0 if rng.randf() < 0.45 + 0.4 * central else rng.randf_range(2.5, 7.0)
			lot["chimney"] = rng.randf() < 0.5
		3: # city: blocks, taller towards the middle
			var floors := 3 + int(rng.randf() * 3.0 + central * central * 9.0 * rng.randf_range(0.5, 1.0))
			lot = {"w": rng.randf_range(13.0, 24.0), "depth": rng.randf_range(13.0, 18.0), "storeys": floors, "wall": [CONCRETE, CONCRETE, BRICK, PLASTER, PLASTER, STONE][rng.randi() % 6], "roof": PAVING, "flat": true}
			lot["setback"] = PARK_W + PAVE_W + 0.25
			lot["gap"] = 0.0 if rng.randf() < 0.8 else rng.randf_range(4.0, 8.0)
			lot["plant"] = rng.randf() < 0.6
		_: # farm: the house first, then the barn
			lot = {"w": rng.randf_range(10.0, 12.0), "depth": 7.5, "storeys": 2, "wall": [PLASTER, STONE, BRICK][rng.randi() % 3], "roof": TILES if rng.randf() < 0.5 else SLATE, "pitch": 0.7, "setback": rng.randf_range(11.0, 13.0), "gap": 11.0, "chimney": true}
			if rng.randf() < 0.5:
				lot = {"w": rng.randf_range(14.0, 17.0), "depth": 9.0, "storeys": 0, "height": rng.randf_range(4.4, 5.4), "wall": PLANKS if rng.randf() < 0.6 else IRON + 100, "roof": IRON, "pitch": 0.4, "barn": true, "setback": rng.randf_range(11.0, 13.0), "gap": 9.0}
	lot["seed"] = rng.randf()
	return lot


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
