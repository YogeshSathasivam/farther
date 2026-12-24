class_name RimShape
extends RefCounted
## The shape of a steering wheel's rim, measured from its model, so hands fit any wheel: round or
## flat at the bottom, thin or thick, small or as big as a bus has.

const N := 96

## Radius of the middle of the rim, half its thickness and its height, all the way round from the top.
var radius := PackedFloat32Array()
var thick := PackedFloat32Array()
var height := PackedFloat32Array()
var size := 0.185 ## average radius
## Where the spokes meet the rim: x the middle (clockwise from the top), y half the width. In radians.
var spokes: Array[Vector2] = []

static var _known := {}


static func of(mesh: Mesh) -> RimShape:
	var key := mesh.get_rid()
	if not _known.has(key):
		_known[key] = RimShape.new(mesh)
	return _known[key]


func _init(mesh: Mesh) -> void:
	radius.resize(N)
	thick.resize(N)
	height.resize(N)
	var near := PackedFloat32Array()
	var far := PackedFloat32Array()
	var low := PackedFloat32Array()
	var high := PackedFloat32Array()
	for a: PackedFloat32Array in [near, low]:
		a.resize(N)
		a.fill(9.0)
	for a: PackedFloat32Array in [far, high]:
		a.resize(N)
		a.fill(-9.0)
	var others: Array[PackedVector3Array] = []
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		var v: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		if m == null or not m.resource_name in ["wheel_leather", "wheel_grip"]:
			others.append(v)
			continue
		for p in v:
			var i := posmod(int(floorf(atan2(p.x, p.y) / TAU * N)), N)
			var r := Vector2(p.x, p.y).length()
			near[i] = minf(near[i], r)
			far[i] = maxf(far[i], r)
			low[i] = minf(low[i], p.z)
			high[i] = maxf(high[i], p.z)
	for i in N:
		var a := 9.0
		var b := -9.0
		var c := 9.0
		var d := -9.0
		for k in range(-2, 3): # a slice may hold few points: look at its neighbours too
			var j := posmod(i + k, N)
			a = minf(a, near[j])
			b = maxf(b, far[j])
			c = minf(c, low[j])
			d = maxf(d, high[j])
		if b < 0.0:
			a = 0.168
			b = 0.202
			c = -0.017
			d = 0.017
		radius[i] = (a + b) * 0.5
		thick[i] = minf((b - a) * 0.5, (d - c) * 0.5)
		height[i] = (c + d) * 0.5
	for a: PackedFloat32Array in [radius, thick, height]:
		_soften(a)
	size = 0.0
	for r in radius:
		size += r / N
	_find_spokes(others)


static func _soften(a: PackedFloat32Array) -> void:
	for times in 6:
		var b := a.duplicate()
		for i in N:
			a[i] = (b[posmod(i - 1, N)] + b[i] * 2.0 + b[(i + 1) % N]) * 0.25


func _find_spokes(parts: Array[PackedVector3Array]) -> void:
	const FINE := 240
	var hit := PackedByteArray()
	hit.resize(FINE)
	for v in parts:
		for p in v:
			var a := atan2(p.x, p.y)
			var r := Vector2(p.x, p.y).length()
			if r > value(radius, a) - value(thick, a) - 0.016 and absf(p.z) < 0.03: # paddles further off do not count
				hit[posmod(int(floorf(a / TAU * FINE)), FINE)] = 1
	var start := hit.find(0)
	if start < 0:
		return
	var first := -1
	var last := -1
	for k in range(1, FINE + 1):
		var i := start + k
		if hit[i % FINE] == 1:
			if first < 0:
				first = i
			last = i
		elif first >= 0 and i - last > 6:
			spokes.append(Vector2(wrapf((first + last + 1) * 0.5 / FINE * TAU, -PI, PI), (last + 1 - first) * 0.5 / FINE * TAU))
			first = -1


## A measurement at any angle, smooth from one slice to the next.
static func value(a: PackedFloat32Array, angle: float) -> float:
	var x := fposmod(angle / TAU * N - 0.5, float(N))
	var i := int(x)
	var t := x - i
	var p0 := a[posmod(i - 1, N)]
	var p1 := a[i % N]
	var p2 := a[(i + 1) % N]
	var p3 := a[(i + 2) % N]
	return p1 + 0.5 * t * (p2 - p0 + t * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3 + t * (3.0 * (p1 - p2) + p3 - p0)))


## The middle of the rim at an angle, in the wheel's own axes (x right, y up, z to the driver).
func point(angle: float) -> Vector3:
	var r := value(radius, angle)
	return Vector3(sin(angle) * r, cos(angle) * r, value(height, angle))


## How a hand on that side holds it there: x out of the back of a right hand, y along the rim to its thumb.
func hold(angle: float, turned: float, side: float) -> Transform3D:
	# `angle` is where on the wheel as it is seen; the rim itself has turned by `turned`.
	var a := angle - turned
	var along := (point(a + 0.02) - point(a - 0.02)).normalized() # clockwise
	var y := along * -side
	var z := Vector3.BACK
	z = (z - y * z.dot(y)).normalized()
	var x := y.cross(z)
	return Transform3D(Basis(Vector3.BACK, -turned), Vector3.ZERO) * Transform3D(Basis(x, y, z), point(a))
