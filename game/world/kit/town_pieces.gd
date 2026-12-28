class_name TownPieces
extends RefCounted
## Turns what TownPlan put on one square of a town (or on a group of squares seen from far away) into
## meshes, shapes and rows of instances. Runs on a worker thread and hands back plain things to put up.

const SOLID_LAYER := 4 # things to bump into

const FEET := 12 # places looked at under a car, see BuildingKit.wheels_of
const UNEVEN := 0.012 # a parked car's wheels may be this far off the ground, metres
const STEEP := 0.18 # and the ground this steep under it

static var shadow_lod := 0 # shadows come from buildings at least this plain, 0 to 2

## Trees of each kind of the kit: which of the woods' own trees stand in for them.
const TREES := [["fir", 0], ["broadleaf", 1], ["broadleaf", 3], ["acacia", 1], ["pine", 0]]


## what: from TownPlan.sort_cell, or several of them. lod: 0 near, 1 middle, 2 far. With `gen`, drives lie on the
## real ground and "stands" comes with it: where a car can be parked, see stand().
static func build(squares: Array, ox: float, oz: float, lod: int, gen: WorldGen = null) -> Dictionary:
	var lots: Array = []
	var streets: Array = []
	var parked := PackedFloat32Array()
	for what: Dictionary in squares:
		if gen != null and lod < 2:
			for lot: Dictionary in what["lots"]:
				if lot["name"] in ["house", "semi"]:
					lot = lot.duplicate()
					lot["lay"] = gen.lay_of_lot(lot["x"], lot["z"], lot["y"], lot["yaw"], lot["w"], lot["d"])
				lots.append(lot)
			for s: Array in what["spots"]:
				var nose: Vector3 = s[3]
				parked.append_array([float(s[0]) - ox, s[1], float(s[2]) - oz, atan2(nose.x, nose.z), s[4], s[5]])
		else:
			lots.append_array(what["lots"])
		for s: Dictionary in what["streets"]:
			var points: PackedFloat64Array = s["points"]
			var kerb := PackedVector3Array()
			kerb.resize(points.size() / 3)
			for i in kerb.size():
				kerb[i] = Vector3(points[i * 3] - ox, points[i * 3 + 1], points[i * 3 + 2] - oz)
			var one := s.duplicate()
			one["kerb"] = kerb
			streets.append(one)
	var out := BuildingKit.new().build_all(lots, streets, ox, oz, lod, shadow_lod, parked)
	if gen != null and lod < 2:
		out["stands"] = stand(out["cars"], out["wheels"], out["tops"], gen.drawn_heights(out["wheels"], ox, oz), out["drives"], ox, oz)
	out["ox"] = ox
	out["oz"] = oz
	var trees: PackedFloat32Array = out["trees"]
	for what: Dictionary in squares:
		var more: PackedFloat64Array = what["trees"]
		for i in range(0, more.size(), 4):
			trees.append_array([more[i] - ox, more[i + 1], more[i + 2] - oz, more[i + 3], 1.0])
	out["rows"] = _tree_rows(trees)
	if lod == 2:
		return out
	# Shapes to bump into, and paving to drive on.
	var shapes: Array[Shape3D] = []
	var places: Array[Transform3D] = []
	var boxes: PackedFloat32Array = out["boxes"]
	for i in range(0, boxes.size(), 7):
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(boxes[i + 4], 0.05), maxf(boxes[i + 5], 0.05), maxf(boxes[i + 6], 0.05))
		shapes.append(box)
		places.append(Transform3D(Basis(Vector3.UP, boxes[i + 3]), Vector3(boxes[i], boxes[i + 1], boxes[i + 2])))
	if lod == 0:
		for i in range(0, trees.size(), 5):
			var trunk := CylinderShape3D.new()
			trunk.radius = 0.2
			trunk.height = 4.0
			shapes.append(trunk)
			places.append(Transform3D(Basis.IDENTITY, Vector3(trees[i], trees[i + 1] + 2.0, trees[i + 2])))
	out["shapes"] = shapes
	out["places"] = places
	var faces: PackedVector3Array = out["faces"]
	if not faces.is_empty():
		var ground := ConcavePolygonShape3D.new()
		ground.set_faces(faces)
		out["ground"] = ground
	if lod == 0:
		var rows := {}
		var props: PackedFloat32Array = out["props"]
		for i in range(0, props.size(), 6):
			var c := cos(props[i + 4])
			var s := sin(props[i + 4])
			var kind := int(props[i])
			var row: PackedFloat32Array = rows.get(kind, PackedFloat32Array())
			row.append_array([c, 0.0, s, props[i + 1], 0.0, 1.0, 0.0, props[i + 2], -s, 0.0, c, props[i + 3]])
			rows[kind] = row
		out["prop_rows"] = rows
	return out


## Parking places that are flat enough for a car, each [x, y, z, how it stands, how often there is one, which one]:
## with all four wheels on what is highest under them, the land or street (`ground`) or what the kit laid (`tops`).
## Nobody parks before a drive.
static func stand(cars: PackedFloat32Array, wheels: PackedVector3Array, tops: PackedFloat32Array, ground: PackedFloat32Array, drives: PackedFloat32Array, ox: float, oz: float) -> Array:
	var list: Array = []
	for i in cars.size() / 6:
		var shut_in := false
		for j in range(0, drives.size(), 6):
			shut_in = shut_in or Vector2(cars[i * 6] - drives[j + 3], cars[i * 6 + 2] - drives[j + 5]).length() < 3.9
		if shut_in:
			continue
		var y: Array[float] = []
		for k in FEET:
			y.append(maxf(tops[i * FEET + k], ground[i * FEET + k]))
		var left := y[0] + y[2]
		var right := y[1] + y[3]
		# How far off the plane through all four each wheel is: the same for each of them.
		if absf(y[0] - y[1] - y[2] + y[3]) * 0.25 > UNEVEN:
			continue
		var a := wheels[i * FEET]
		var forward := a - wheels[i * FEET + 2]
		var side := wheels[i * FEET + 1] - a
		var climb := (y[0] + y[1] - y[2] - y[3]) * 0.5
		var lean := (right - left) * 0.5
		if absf(climb) > STEEP * forward.length() or absf(lean) > STEEP * 0.6 * side.length():
			continue
		# And the wheels of a larger and a smaller car: no kerb or planter there.
		var flat := true
		for k in range(4, FEET):
			var out := wheels[i * FEET + k] - a
			flat = flat and absf(y[0] + out.dot(forward) / forward.length_squared() * climb + out.dot(side) / side.length_squared() * lean - y[k]) < UNEVEN * 1.5
		if not flat:
			continue
		forward = Vector3(forward.x, climb, forward.z).normalized()
		side = Vector3(side.x, lean, side.z).normalized()
		var basis := Basis(side, side.cross(forward).normalized(), -forward).orthonormalized()
		list.append([ox + cars[i * 6], (left + right) * 0.25, oz + cars[i * 6 + 2], basis, cars[i * 6 + 4], cars[i * 6 + 5]])
	return list


## Signs of some squares: [where, which way it faces, what it says] each.
static func signs(squares: Array, ox: float, oz: float) -> Array:
	var list: Array = []
	for what: Dictionary in squares:
		for s: Array in what["signs"]:
			list.append([Vector3(float(s[0]) - ox, s[1], float(s[2]) - oz), s[3], s[4]])
	return list


## Instances of each kind of tree, as the woods' own shaders read them (see Scatter).
static func _tree_rows(trees: PackedFloat32Array) -> Dictionary:
	var rows := {}
	for i in range(0, trees.size(), 5):
		var p := Vector3(trees[i], trees[i + 1] - 0.08, trees[i + 2])
		var size := trees[i + 3]
		var h := absi(hash(Vector2(snappedf(p.x, 0.01), snappedf(p.z, 0.01))))
		var kind := clampi(int(trees[i + 4]), 0, TREES.size() - 1)
		if kind == 1 and h % 3 == 0:
			kind = 2
		var r1 := float(h % 1000) / 1000.0
		var r2 := float((h >> 10) % 900) / 1000.0
		var c := cos(r1 * TAU) * size * 0.9
		var s := sin(r1 * TAU) * size * 0.9
		var row: PackedFloat32Array = rows.get(kind, PackedFloat32Array())
		row.append_array([c, 0.0, s, p.x, 0.0, size, 0.0, p.y, -s, 0.0, c, p.z, r1, r2, (int(TREES[kind][1]) + 0.5) / TreeBuilder.VARIANTS, 0.0])
		rows[kind] = row
	return rows
