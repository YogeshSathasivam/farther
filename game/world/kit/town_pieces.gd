class_name TownPieces
extends RefCounted
## Turns what TownPlan put on one square of a town (or on a group of squares seen from far away) into
## meshes, shapes and rows of instances. Runs on a worker thread and hands back plain things to put up.

const SOLID_LAYER := 4 # things to bump into

static var shadow_lod := 0 # shadows come from buildings at least this plain, 0 to 2

## Trees of each kind of the kit: which of the woods' own trees stand in for them.
const TREES := [["fir", 0], ["broadleaf", 1], ["broadleaf", 3], ["acacia", 1], ["pine", 0]]


## what: from TownPlan.sort_cell, or several of them. lod: 0 near, 1 middle, 2 far.
static func build(squares: Array, ox: float, oz: float, lod: int) -> Dictionary:
	var lots: Array = []
	var streets: Array = []
	for what: Dictionary in squares:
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
	var out := BuildingKit.new().build_all(lots, streets, ox, oz, lod, shadow_lod)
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
