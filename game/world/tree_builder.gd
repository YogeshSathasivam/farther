class_name TreeBuilder
extends RefCounted
## Makes tree and bush meshes: a trunk and limbs, and branches drawn on flat
## cards (see tools/art/build_foliage.py). Each kind comes in a few shapes.

const KINDS := ["fir", "broadleaf", "pine", "acacia", "bush", "willow"]
const VARIANTS := 4
# Nominal size of each kind in metres (height, crown width), before the
# per-tree scale. Also the size of its far-away picture.
const SIZE := {
	"fir": Vector2(19.0, 9.5), "broadleaf": Vector2(14.0, 12.5), "pine": Vector2(14.0, 11.0),
	"acacia": Vector2(7.0, 10.5), "bush": Vector2(1.9, 2.8), "willow": Vector2(3.4, 3.6),
}
const TRUNK_RADIUS := {"fir": 0.3, "broadleaf": 0.34, "pine": 0.27, "acacia": 0.22, "bush": 0.0, "willow": 0.0}


class Build:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var tangents := PackedFloat32Array() # along the width of each card, for the leaf directions
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func arrays() -> Array:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_COLOR] = colors
		if not tangents.is_empty():
			a[Mesh.ARRAY_TANGENT] = tangents
		a[Mesh.ARRAY_INDEX] = indices
		return a


## A tapering tube along a path. Colour red carries how much the wind moves it.
## Blue carries how pale the bark is; `flare` spreads the foot into roots.
static func _tube(b: Build, path: PackedVector3Array, radii: PackedFloat32Array, sides: int, sway: PackedFloat32Array, pale: float = 0.0, flare: float = 0.0) -> void:
	var start := b.verts.size()
	var length := 0.0
	for i in path.size():
		var dir: Vector3
		if i == 0:
			dir = path[1] - path[0]
		elif i == path.size() - 1:
			dir = path[i] - path[i - 1]
		else:
			dir = path[i + 1] - path[i - 1]
		dir = dir.normalized()
		if i > 0:
			length += path[i].distance_to(path[i - 1])
		var side := dir.cross(Vector3(0.0, 0.0, 1.0) if absf(dir.z) < 0.9 else Vector3(1.0, 0.0, 0.0)).normalized()
		var fwd := side.cross(dir).normalized()
		for s in sides + 1:
			var a := TAU * s / sides
			var n := side * cos(a) + fwd * sin(a)
			var r := radii[i]
			if flare > 0.0 and i < 3:
				# Buttresses: the foot of the trunk is lobed, not round.
				r *= 1.0 + flare * [1.0, 0.45, 0.12][i] * (0.75 + 0.5 * sin(a * 3.0 + radii[1] * 90.0) + 0.3 * sin(a * 5.0 + 1.7))
			b.verts.append(path[i] + n * r)
			b.normals.append(n)
			b.uvs.append(Vector2(float(s) / sides * 2.0, length * 0.45))
			b.colors.append(Color(sway[i], 0.0, pale, clampf(0.45 + path[i].y * 0.5, 0.45, 1.0)))
	for i in path.size() - 1:
		for s in sides:
			var p := start + i * (sides + 1) + s
			var q := p + sides + 1
			b.indices.append_array(PackedInt32Array([p, q, p + 1, p + 1, q, q + 1]))


## One branch card, base at a point, growing along a direction. The atlas holds
## four branch pictures in a 2 by 2 grid. `round_dir` is the way this part of the
## crown faces: light falls on a tree by its masses, not by each flat card.
static func _card(b: Build, base: Vector3, dir: Vector3, face: Vector3, length: float, width: float, cell: int, round_dir: Vector3, roundness: float, sway: float, phase: float, shade0: float, shade1: float, droop: float = 0.0) -> void:
	dir = dir.normalized()
	var side := dir.cross(face).normalized()
	if side.length() < 0.5:
		side = dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var n := side.cross(dir).normalized()
	var hand := -1.0
	if n.dot(round_dir) < 0.0:
		n = -n
		hand = 1.0
	var start := b.verts.size()
	var u0 := (cell % 2) * 0.5
	var v0 := (cell / 2) * 0.5
	const ROWS := 2
	for r in ROWS:
		var t := float(r) / (ROWS - 1)
		var p := base + dir * (length * t) + Vector3(0.0, -droop * t * t * length, 0.0)
		for s in 2:
			var x := (float(s) - 0.5)
			b.verts.append(p + side * (x * width))
			b.normals.append((n * (1.0 - roundness) + round_dir * roundness + side * (x * 0.35)).normalized())
			b.tangents.append_array(PackedFloat32Array([-side.x, -side.y, -side.z, hand]))
			b.uvs.append(Vector2(u0 + 0.004 + (1.0 - float(s)) * 0.492, v0 + 0.496 - t * 0.492))
			b.colors.append(Color(sway * (0.35 + 0.65 * t), phase, t, lerpf(shade0, shade1, t)))
	for r in ROWS - 1:
		var p0 := start + r * 2
		b.indices.append_array(PackedInt32Array([p0, p0 + 2, p0 + 1, p0 + 1, p0 + 2, p0 + 3]))


## A limb that leaves the trunk outward and bends up towards the light.
static func _limb(b: Build, rng: RandomNumberGenerator, from: Vector3, to: Vector3, r0: float, r1: float, sides: int, sway0: float, sway1: float, wobble: float, pale: float, arch: float) -> void:
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var sway := PackedFloat32Array()
	const N := 3
	for i in N + 1:
		var t := float(i) / N
		var p := from.lerp(to, t)
		p.y -= sin(t * PI) * arch * from.distance_to(to)
		if i > 0 and i < N:
			p += Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.6, 0.6), rng.randf_range(-1.0, 1.0)) * wobble
		path.append(p)
		radii.append(lerpf(r0, r1, pow(t, 0.8)))
		sway.append(lerpf(sway0, sway1, t))
	_tube(b, path, radii, sides, sway, pale)


# How each broad-crowned tree is put together. Four shapes of each kind:
# [height share, crown half-width, crown half-height share, crown centre share, masses, cards per mass, card length, mass radius, pale bark, openness]
const CROWNS := {
	"broadleaf": [
		[0.9, 5.9, 0.33, 0.62, 15, 15, 2.5, 1.9, 0.0, 0.0], # spreading, like an oak
		[1.0, 4.1, 0.38, 0.6, 14, 14, 2.3, 1.6, 0.0, 0.0], # tall oval, like a lime
		[0.96, 2.7, 0.39, 0.58, 17, 11, 2.0, 1.15, 1.0, 0.25], # slender and pale, like a birch
		[0.8, 4.7, 0.34, 0.6, 12, 15, 2.4, 1.75, 0.15, 0.1], # lopsided field tree
	],
	"pine": [
		[1.0, 4.6, 0.17, 0.82, 9, 11, 2.5, 1.7, 0.0, 0.3],
		[0.94, 3.6, 0.26, 0.74, 10, 10, 2.3, 1.45, 0.0, 0.35],
		[1.0, 3.9, 0.21, 0.79, 8, 11, 2.5, 1.55, 0.0, 0.3],
		[0.8, 4.8, 0.15, 0.82, 9, 11, 2.4, 1.6, 0.0, 0.25],
	],
	"acacia": [
		[1.0, 4.9, 0.13, 0.84, 11, 9, 2.2, 1.35, 0.1, 0.3],
		[0.86, 4.2, 0.15, 0.82, 9, 9, 2.1, 1.3, 0.1, 0.3],
		[0.95, 3.6, 0.18, 0.8, 8, 9, 2.1, 1.3, 0.0, 0.35],
		[0.75, 4.6, 0.14, 0.82, 10, 8, 2.1, 1.25, 0.1, 0.3],
	],
}


## Returns [wood arrays, leaf arrays] for one tree, standing at the origin.
static func build(kind: String, variant: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind) * 31 + variant * 977 + 5
	var wood := Build.new()
	var leaf := Build.new()
	var size: Vector2 = SIZE[kind]
	match kind:
		"fir":
			_fir(wood, leaf, rng, size.x, size.y * 0.5, variant)
		"broadleaf", "pine", "acacia":
			_crown_tree(wood, leaf, rng, kind, size.x, CROWNS[kind][variant])
		"bush", "willow":
			_bush(leaf, rng, size.x * rng.randf_range(0.85, 1.05), size.y * 0.5)
	return [wood.arrays() if wood.verts.size() > 0 else [], leaf.arrays()]


static func _fir(wood: Build, leaf: Build, rng: RandomNumberGenerator, full_h: float, full_reach: float, variant: int) -> void:
	# Broad old spruce, narrow spire, dense young tree, and a tall one bare lower down.
	var h: float = full_h * [0.97, 1.0, 0.7, 0.98][variant]
	var reach: float = full_reach * [0.98, 0.66, 0.74, 0.8][variant]
	var bare: float = [0.07, 0.1, 0.03, 0.27][variant]
	var spacing: float = [1.0, 0.95, 0.85, 1.15][variant]
	var lean := Vector3(rng.randf_range(-0.35, 0.35), 0.0, rng.randf_range(-0.35, 0.35))
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var sway := PackedFloat32Array()
	const RINGS := 8
	for i in RINGS:
		var t := pow(float(i) / (RINGS - 1), 1.35)
		path.append(Vector3(lean.x * t * t, h * t - 0.3 * (1.0 - t), lean.z * t * t))
		radii.append(lerpf(0.29, 0.02, pow(t, 0.85)))
		sway.append(t * t * 0.5)
	_tube(wood, path, radii, 7, sway, 0.0, 0.7)
	var y := h * bare + 0.5
	var turn := rng.randf() * TAU
	while y < h * 0.985:
		var t := y / h
		var trunk := Vector3(lean.x * t * t, y, lean.z * t * t)
		# Widest a little above the lowest boughs, tapering in a slightly uneven cone.
		var open := smoothstep(0.0, 0.12, t - bare * 0.7)
		var len_here := reach * (pow(1.0 - t, 0.86) * 0.95 + 0.05) * lerpf(0.65, 1.0, open)
		var count := 6 if t < 0.55 else (5 if t < 0.82 else 4)
		turn += rng.randf_range(0.4, 1.2)
		for i in count:
			if rng.randf() < 0.07 and t < 0.8:
				continue # a gap where a bough was lost
			var az := turn + TAU * i / count + rng.randf_range(-0.28, 0.28)
			# Low boughs hang and sweep up at the tip, high ones reach up.
			var pitch := lerpf(-0.22, 0.75, pow(t, 1.7)) + rng.randf_range(-0.12, 0.12)
			var dir := Vector3(cos(az) * cos(pitch), sin(pitch), sin(az) * cos(pitch))
			var out := Vector3(cos(az), 0.0, sin(az))
			var l := len_here * rng.randf_range(0.74, 1.12)
			var round_dir := (out * 0.75 + Vector3.UP * 0.65).normalized()
			var tip_light := lerpf(0.8, 1.0, t)
			# Two cards per bough, tilted like a shallow roof, so it shows from every side.
			for s: float in [-1.0, 1.0]:
				var face := (Vector3.UP + dir.cross(Vector3.UP).normalized() * s * 0.62).normalized()
				_card(leaf, trunk + out * 0.05, dir, face, l, l * 0.86, rng.randi() % 4, round_dir, 0.6, t * 0.5 + 0.3, rng.randf(), 0.22 + 0.2 * t, tip_light, 0.16 * (1.0 - t))
		y += lerpf(0.98, 0.42, t) * spacing * rng.randf_range(0.8, 1.2)
	# The leader at the top.
	for a: float in [0.3, 1.87]:
		_card(leaf, Vector3(lean.x, h - 1.5, lean.z), Vector3.UP, Vector3(cos(a), 0.0, sin(a)), 1.9, 0.95, rng.randi() % 4, Vector3.UP, 0.4, 0.9, 0.0, 0.8, 1.0)


## Trunk, limbs, and a crown made of separate masses of leaves, with sky between them.
static func _crown_tree(wood: Build, leaf: Build, rng: RandomNumberGenerator, kind: String, full_h: float, p: Array) -> void:
	var h: float = full_h * float(p[0]) * rng.randf_range(0.97, 1.03)
	var half := Vector3(float(p[1]), h * float(p[2]), float(p[1]))
	var masses: int = p[4]
	var per: int = p[5]
	var card_len: float = p[6]
	var mass_r: float = p[7]
	var pale: float = p[8]
	var open: float = p[9]
	var trunk_r: float = TRUNK_RADIUS[kind] * (0.62 if pale > 0.5 else 1.0)
	var lean := Vector3(rng.randf_range(-0.7, 0.7), 0.0, rng.randf_range(-0.7, 0.7))
	var centre := Vector3(lean.x, h * float(p[3]), lean.z)
	# The trunk carries on up into the crown, thinning as limbs leave it.
	var top := centre + Vector3(rng.randf_range(-0.4, 0.4), half.y * 0.75, rng.randf_range(-0.4, 0.4))
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var sway := PackedFloat32Array()
	const RINGS := 9
	for i in RINGS:
		var t := pow(float(i) / (RINGS - 1), 1.3)
		var q := Vector3(top.x * t * t, lerpf(-0.3, top.y, t), top.z * t * t)
		if i > 2:
			q += Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * trunk_r * 0.55
		path.append(q)
		radii.append(trunk_r * lerpf(1.0, 0.14, pow(t, 0.95)))
		sway.append(t * t * 0.45)
	_tube(wood, path, radii, 7, sway, pale, 0.75 if pale < 0.5 else 0.45)
	# Leaf masses spread evenly over the crown (a golden-angle spiral), more on top than below.
	var turn := rng.randf() * TAU
	for m in masses:
		var u := (m + 0.5) / masses
		var dy := lerpf(0.98, -0.72, pow(u, 0.9)) + rng.randf_range(-0.12, 0.12)
		dy = clampf(dy, -0.85, 1.0)
		var ring := sqrt(maxf(1.0 - dy * dy, 0.0))
		var az := turn + m * 2.399963 + rng.randf_range(-0.35, 0.35)
		var d := Vector3(cos(az) * ring, dy, sin(az) * ring)
		var deep := rng.randf_range(0.55, 0.86) if m % 4 != 3 else rng.randf_range(0.2, 0.45)
		var at := centre + Vector3(d.x * half.x, d.y * half.y, d.z * half.z) * deep
		var r := mass_r * rng.randf_range(0.78, 1.22)
		# A limb from lower on the trunk out to this mass.
		var from_y := clampf(at.y - rng.randf_range(0.8, 1.9) * (1.0 + deep), h * 0.24, top.y * 0.96)
		var ft := clampf((from_y + 0.3) / (top.y + 0.3), 0.0, 1.0)
		var from := Vector3(top.x * ft * ft, from_y, top.z * ft * ft)
		_limb(wood, rng, from, at, trunk_r * lerpf(0.5, 0.2, ft), trunk_r * 0.07, 3, ft * 0.3, 0.5, 0.18, pale, 0.12)
		var crown_out := Vector3(d.x / half.x, d.y / half.y, d.z / half.z).normalized()
		for i in per:
			var e := Vector3(rng.randfn(), rng.randfn() * 0.8 + 0.25, rng.randfn()).normalized()
			var share := rng.randf_range(0.35, 1.0)
			var dir := (e + crown_out * 0.45 + Vector3(0.0, 0.25, 0.0) + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.25).normalized()
			var l := card_len * rng.randf_range(0.72, 1.15)
			var tip := at + Vector3(e.x * r, e.y * r * 0.78, e.z * r) * share + dir * l * 0.3
			var base := tip - dir * l * 0.85
			var face := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized().lerp(e, 0.4).normalized()
			var round_dir := (e * 0.75 + crown_out * 0.55 + Vector3(0.0, 0.3, 0.0)).normalized()
			# Undersides, and leaves deep in the crown, see little sky.
			var lit := clampf(0.5 + 0.35 * e.y + 0.28 * crown_out.y + 0.32 * (deep * 0.8 + share * 0.2 - 0.45) + open * 0.3, 0.2, 1.0)
			_card(leaf, base, dir, face, l, l * 0.95, rng.randi() % 4, round_dir, 0.7, 0.35 + 0.65 * deep, rng.randf(), lit * 0.55, lit, 0.1)


static func _bush(leaf: Build, rng: RandomNumberGenerator, h: float, reach: float) -> void:
	var stems := 5
	for s in stems:
		# Several stems of uneven height rather than one ball.
		var sa := TAU * s / stems + rng.randf_range(-0.5, 0.5)
		var foot := Vector3(cos(sa), 0.0, sin(sa)) * rng.randf_range(0.1, reach * 0.5)
		var tall := h * rng.randf_range(0.6, 1.0)
		for i in 7:
			var az := rng.randf() * TAU
			var pitch := rng.randf_range(0.35, 1.45)
			var dir := Vector3(cos(az) * cos(pitch), sin(pitch), sin(az) * cos(pitch))
			var l := tall * rng.randf_range(0.6, 0.95)
			var base := foot + Vector3(0.0, rng.randf_range(-0.1, tall * 0.22), 0.0)
			var face := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			var out := (foot * 0.6 + dir + Vector3(0.0, 0.35, 0.0)).normalized()
			_card(leaf, base, dir, face, l, l * 0.95, rng.randi() % 4, out, 0.7, 0.6, rng.randf(), 0.25, rng.randf_range(0.8, 1.0), 0.08)


## The far-away stand-in: two crossed upright cards showing a picture of the
## tree. `cell` chooses which of the shapes.
static func impostor_mesh(kind: String) -> ArrayMesh:
	var size: Vector2 = SIZE[kind]
	var w := size.y * 1.12
	var hh := size.x * 1.06
	var b := Build.new()
	for q in 2:
		var right := Vector3(1.0, 0.0, 0.0) if q == 0 else Vector3(0.0, 0.0, 1.0)
		var n := Vector3(0.0, 0.0, 1.0) if q == 0 else Vector3(-1.0, 0.0, 0.0)
		var start := b.verts.size()
		for iy in 2:
			for ix in 2:
				b.verts.append(right * ((ix - 0.5) * w) + Vector3(0.0, iy * hh - hh * 0.03, 0.0))
				b.normals.append(n)
				b.uvs.append(Vector2(float(ix), 1.0 - float(iy)))
				b.colors.append(Color(float(iy), 0.0, 0.0, 1.0))
		b.indices.append_array(PackedInt32Array([start, start + 2, start + 1, start + 1, start + 2, start + 3]))
	var arrays := b.arrays()
	# Tangents: along the card's width.
	var tangents := PackedFloat32Array()
	for q in 2:
		var right := Vector3(1.0, 0.0, 0.0) if q == 0 else Vector3(0.0, 0.0, 1.0)
		for i in 4:
			tangents.append_array(PackedFloat32Array([right.x, right.y, right.z, 1.0]))
	arrays[Mesh.ARRAY_TANGENT] = tangents
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-w, -1.0, -w), Vector3(w * 2.0, hh + 2.0, w * 2.0))
	return mesh
