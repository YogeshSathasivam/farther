class_name TownBuilder
extends RefCounted
## Sheets of corrugated iron for the hangars, and how to find a place along a road. The buildings themselves
## are made by the kit in game/world/kit.

const IRON := 2 # Layer of the roof sheet (see tools/art/build_buildings.py)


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


## The same, along the smooth curve the road's surface is built on (road_curve in world_gen.cpp): for whatever
## has to stand along its edge without a step, also in a bend.
static func curve_at(d: Dictionary, f: float) -> Dictionary:
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	var banks: PackedFloat32Array = d["bank"]
	var n := pts.size() / 2
	f = clampf(f, 0.0, n - 1.001)
	var i := int(f)
	var t := f - i
	var h := maxi(i - 1, 0)
	var k := mini(i + 2, n - 1)
	var t2 := t * t
	var t3 := t2 * t
	var w0 := -0.5 * t + t2 - 0.5 * t3
	var w1 := 1.0 - 2.5 * t2 + 1.5 * t3
	var w2 := 0.5 * t + 2.0 * t2 - 1.5 * t3
	var w3 := -0.5 * t2 + 0.5 * t3
	var d0 := -0.5 + 2.0 * t - 1.5 * t2
	var d1 := -5.0 * t + 4.5 * t2
	var d2 := 0.5 + 4.0 * t - 4.5 * t2
	var d3 := -t + 1.5 * t2
	var dir := Vector2(pts[h * 2] * d0 + pts[i * 2] * d1 + pts[i * 2 + 2] * d2 + pts[k * 2] * d3,
			pts[h * 2 + 1] * d0 + pts[i * 2 + 1] * d1 + pts[i * 2 + 3] * d2 + pts[k * 2 + 1] * d3).normalized()
	return {"x": pts[h * 2] * w0 + pts[i * 2] * w1 + pts[i * 2 + 2] * w2 + pts[k * 2] * w3,
			"z": pts[h * 2 + 1] * w0 + pts[i * 2 + 1] * w1 + pts[i * 2 + 3] * w2 + pts[k * 2 + 1] * w3, "tx": dir.x, "tz": dir.y,
			"y": ys[h] * w0 + ys[i] * w1 + ys[i + 1] * w2 + ys[k] * w3, "bank": banks[h] * w0 + banks[i] * w1 + banks[i + 1] * w2 + banks[k] * w3}
