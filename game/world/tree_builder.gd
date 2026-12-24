class_name TreeBuilder
extends RefCounted
## Makes tree and bush meshes: a trunk and limbs, and branches drawn on flat
## cards (see tools/build_foliage.py). Each kind comes in a few shapes.

const KINDS := ["fir", "broadleaf", "pine", "acacia", "bush", "willow"]
const VARIANTS := 3
# Nominal size of each kind in metres (height, crown width), before the
# per-tree scale. Also the size of its far-away picture.
const SIZE := {
	"fir": Vector2(19.0, 9.5), "broadleaf": Vector2(12.5, 11.5), "pine": Vector2(13.5, 11.0),
	"acacia": Vector2(7.0, 10.5), "bush": Vector2(1.9, 2.8), "willow": Vector2(3.4, 3.6),
}
const TRUNK_RADIUS := {"fir": 0.3, "broadleaf": 0.34, "pine": 0.27, "acacia": 0.22, "bush": 0.0, "willow": 0.0}


class Build:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func arrays() -> Array:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_INDEX] = indices
		return a


## A tapering tube along a path. Colour red carries how much the wind moves it.
static func _tube(b: Build, path: PackedVector3Array, radii: PackedFloat32Array, sides: int, sway: PackedFloat32Array) -> void:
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
			b.verts.append(path[i] + n * radii[i])
			b.normals.append(n)
			b.uvs.append(Vector2(float(s) / sides * 2.0, length * 0.45))
			b.colors.append(Color(sway[i], 0.0, 0.0, 1.0))
	for i in path.size() - 1:
		for s in sides:
			var p := start + i * (sides + 1) + s
			var q := p + sides + 1
			b.indices.append_array(PackedInt32Array([p, q, p + 1, p + 1, q, q + 1]))


## One branch card, base at a point, growing along a direction.
## The atlas holds four branch pictures in a 2 by 2 grid.
static func _card(b: Build, base: Vector3, dir: Vector3, face: Vector3, length: float, width: float, cell: int, centre: Vector3, round_normals: float, sway: float, phase: float, shade: float, droop: float = 0.0) -> void:
	dir = dir.normalized()
	var side := dir.cross(face).normalized()
	if side.length() < 0.5:
		side = dir.cross(Vector3.UP).normalized()
	var n := side.cross(dir).normalized()
	var start := b.verts.size()
	var u0 := (cell % 2) * 0.5
	var v0 := (cell / 2) * 0.5
	const ROWS := 3
	for r in ROWS:
		var t := float(r) / (ROWS - 1)
		var p := base + dir * (length * t) + Vector3(0.0, -droop * t * t * length, 0.0) + n * (sin(t * PI) * length * 0.06)
		for s in 2:
			var x := (float(s) - 0.5)
			var v := p + side * (x * width)
			b.verts.append(v)
			var out := (v - centre).normalized()
			b.normals.append(n.lerp(out, round_normals).normalized())
			b.uvs.append(Vector2(u0 + 0.004 + (1.0 - float(s)) * 0.492, v0 + 0.496 - t * 0.492))
			b.colors.append(Color(sway * (0.35 + 0.65 * t), phase, t, shade))
	for r in ROWS - 1:
		var p0 := start + r * 2
		b.indices.append_array(PackedInt32Array([p0, p0 + 2, p0 + 1, p0 + 1, p0 + 2, p0 + 3]))


static func _limb(b: Build, rng: RandomNumberGenerator, from: Vector3, to: Vector3, r0: float, r1: float, sides: int, sway0: float, sway1: float, wobble: float) -> void:
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var sway := PackedFloat32Array()
	const N := 4
	for i in N + 1:
		var t := float(i) / N
		var p := from.lerp(to, t)
		if i > 0 and i < N:
			p += Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.4, 0.6), rng.randf_range(-1.0, 1.0)) * wobble
		path.append(p)
		radii.append(lerpf(r0, r1, pow(t, 0.8)))
		sway.append(lerpf(sway0, sway1, t))
	_tube(b, path, radii, sides, sway)


## Returns [wood arrays, leaf arrays] for one tree, standing at the origin.
static func build(kind: String, variant: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind) * 31 + variant * 977 + 5
	var wood := Build.new()
	var leaf := Build.new()
	var size: Vector2 = SIZE[kind]
	var h := size.x * rng.randf_range(0.94, 1.06)
	match kind:
		"fir":
			_fir(wood, leaf, rng, h, size.y * 0.5)
		"broadleaf":
			_crown_tree(wood, leaf, rng, h, 0.34, Vector3(size.y * 0.5, h * 0.3, size.y * 0.5), 0.66, 150, 3.3, 0.38, 0.75)
		"pine":
			_crown_tree(wood, leaf, rng, h, 0.27, Vector3(size.y * 0.5, h * 0.17, size.y * 0.5), 0.84, 95, 3.4, 0.6, 0.6)
		"acacia":
			_crown_tree(wood, leaf, rng, h, 0.22, Vector3(size.y * 0.5, h * 0.16, size.y * 0.5), 0.86, 80, 3.2, 0.3, 0.5)
		"bush", "willow":
			_bush(leaf, rng, h, size.y * 0.5)
	return [wood.arrays() if wood.verts.size() > 0 else [], leaf.arrays()]


static func _fir(wood: Build, leaf: Build, rng: RandomNumberGenerator, h: float, reach: float) -> void:
	var lean := Vector3(rng.randf_range(-0.3, 0.3), 0.0, rng.randf_range(-0.3, 0.3))
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var sway := PackedFloat32Array()
	const RINGS := 7
	for i in RINGS:
		var t := float(i) / (RINGS - 1)
		path.append(Vector3(lean.x * t * t, h * t - 0.3 * (1.0 - t), lean.z * t * t))
		radii.append(lerpf(0.3, 0.025, pow(t, 0.9)) * (1.25 if i == 0 else 1.0))
		sway.append(t * t * 0.5)
	_tube(wood, path, radii, 8, sway)
	var y := h * rng.randf_range(0.13, 0.2)
	var turn := rng.randf() * TAU
	while y < h * 0.985:
		var t := y / h
		var trunk := Vector3(lean.x * t * t, y, lean.z * t * t)
		var len_here := reach * (pow(1.0 - t, 0.82) * 0.94 + 0.06) * rng.randf_range(0.82, 1.1)
		var count := 6 if t < 0.8 else 4
		turn += rng.randf_range(0.4, 1.2)
		for i in count:
			var az := turn + TAU * i / count + rng.randf_range(-0.25, 0.25)
			# Low boughs hang, high ones reach up.
			var pitch := lerpf(-0.32, 0.55, pow(t, 1.4)) + rng.randf_range(-0.1, 0.1)
			var dir := Vector3(cos(az) * cos(pitch), sin(pitch), sin(az) * cos(pitch))
			var roll := 0.55
			var up := Vector3.UP
			var l := len_here * rng.randf_range(0.85, 1.1)
			var shade := lerpf(0.62, 1.0, t) * rng.randf_range(0.9, 1.0)
			# Two cards per bough, tilted like a shallow roof, so it shows from every side.
			for s: float in [-1.0, 1.0]:
				var face := (up + dir.cross(up).normalized() * s * roll).normalized()
				_card(leaf, trunk, dir, face, l, l * 0.92, rng.randi() % 4, Vector3(trunk.x, y - l * 0.6, trunk.z), 0.45, t * 0.5 + 0.3, rng.randf(), shade, 0.1 * (1.0 - t))
		y += lerpf(0.95, 0.5, t) * rng.randf_range(0.85, 1.15)
	# The leader at the top.
	_card(leaf, Vector3(lean.x, h - 1.3, lean.z), Vector3.UP, Vector3(1.0, 0.0, 0.0), 2.0, 1.6, 0, Vector3(lean.x, h - 2.0, lean.z), 0.3, 0.9, 0.0, 1.0)
	_card(leaf, Vector3(lean.x, h - 1.3, lean.z), Vector3.UP, Vector3(0.0, 0.0, 1.0), 2.0, 1.6, 1, Vector3(lean.x, h - 2.0, lean.z), 0.3, 0.9, 0.0, 1.0)


## Trunk, a few limbs and a rounded crown of branch cards.
static func _crown_tree(wood: Build, leaf: Build, rng: RandomNumberGenerator, h: float, trunk_r: float, crown: Vector3, crown_at: float, cards: int, card_len: float, fork_at: float, droop: float) -> void:
	var lean := Vector3(rng.randf_range(-0.6, 0.6), 0.0, rng.randf_range(-0.6, 0.6))
	var fork := Vector3(lean.x * 0.4, h * fork_at, lean.z * 0.4)
	var centre := Vector3(lean.x, h * crown_at, lean.z)
	_limb(wood, rng, Vector3(0.0, -0.3, 0.0), fork, trunk_r * 1.2, trunk_r * 0.72, 9, 0.0, 0.08, trunk_r * 0.5)
	var limbs := 3 + rng.randi() % 3
	var limb_ends: Array[Vector3] = []
	var turn := rng.randf() * TAU
	for i in limbs:
		var az := turn + TAU * i / limbs + rng.randf_range(-0.4, 0.4)
		var reach := rng.randf_range(0.45, 0.8)
		var end := centre + Vector3(cos(az) * crown.x * reach, rng.randf_range(-0.35, 0.3) * crown.y, sin(az) * crown.z * reach)
		limb_ends.append(end)
		_limb(wood, rng, fork, end, trunk_r * 0.6, trunk_r * 0.12, 6, 0.08, 0.4, 0.3)
		# A side limb off each.
		var mid := fork.lerp(end, 0.55)
		var end2 := centre + Vector3(cos(az + 0.9) * crown.x * 0.7, rng.randf_range(0.0, 0.5) * crown.y, sin(az + 0.9) * crown.z * 0.7)
		_limb(wood, rng, mid, end2, trunk_r * 0.3, trunk_r * 0.07, 5, 0.2, 0.5, 0.2)
	_limb(wood, rng, fork, centre + Vector3(0.0, crown.y * 0.55, 0.0), trunk_r * 0.55, trunk_r * 0.08, 6, 0.08, 0.45, 0.3)
	for i in cards:
		# A point in the crown, more of them near the outside.
		var d := Vector3(rng.randfn(), rng.randfn() * 0.9 + 0.1, rng.randfn()).normalized()
		var depth := pow(rng.randf(), 0.55)
		var lumps := 1.0 + 0.16 * sin(d.x * 5.0 + d.z * 3.0 + rng.seed % 7) + 0.12 * sin(d.y * 7.0 + d.z * 4.0)
		var tip := centre + Vector3(d.x * crown.x, d.y * crown.y, d.z * crown.z) * depth * lumps
		var out := Vector3(d.x / crown.x, d.y / crown.y, d.z / crown.z).normalized()
		var l := card_len * rng.randf_range(0.8, 1.2)
		var dir := (out + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.1, 0.5), rng.randf_range(-0.5, 0.5))).normalized()
		var base := tip - dir * l * 0.7
		var face := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized().lerp(out, 0.5).normalized()
		var shade := lerpf(0.5, 1.0, depth) * lerpf(0.82, 1.0, clampf(d.y * 0.5 + 0.5, 0.0, 1.0))
		_card(leaf, base, dir, face, l, l, rng.randi() % 4, centre, 0.72, 0.35 + 0.65 * depth, rng.randf(), shade, droop * 0.12)


static func _bush(leaf: Build, rng: RandomNumberGenerator, h: float, reach: float) -> void:
	var cards := 26
	for i in cards:
		var az := rng.randf() * TAU
		var pitch := rng.randf_range(0.25, 1.4)
		var dir := Vector3(cos(az) * cos(pitch), sin(pitch), sin(az) * cos(pitch))
		var base := Vector3(cos(az), 0.0, sin(az)) * rng.randf_range(0.0, reach * 0.35) + Vector3(0.0, -0.1, 0.0)
		var l := h * rng.randf_range(0.75, 1.15) * lerpf(1.15, 0.9, pitch / 1.4)
		var face := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		_card(leaf, base, dir, face, l, l * 0.95, rng.randi() % 4, Vector3(0.0, h * 0.3, 0.0), 0.75, 0.6, rng.randf(), rng.randf_range(0.7, 1.0), 0.05)


## The far-away stand-in: two crossed upright cards showing a picture of the
## tree. `cell` chooses which of the three shapes.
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
