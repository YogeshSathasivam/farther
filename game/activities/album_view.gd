class_name AlbumView
extends RefCounted
## Where to stand for the album's picture of a place: many spots round it are compared by how much of the place can be
## seen past the trees and the hills, and the best few are handed back.

const TREE_TILE := 128.0 # the generator's nearest pieces of land
## Of each kind: how wide and how high the place is, the nearest and the farthest to stand, and how high to look.
const SHAPE := {
	Sights.LIGHTHOUSE: [6.0, 20.0, 30.0, 62.0, 10.0], Sights.CHAPEL: [8.0, 9.0, 21.0, 36.0, 3.5],
	Sights.CASTLE: [13.0, 8.0, 36.0, 54.0, 3.0], Sights.STONES: [10.0, 3.0, 17.0, 30.0, 1.2],
	Sights.CAFE: [9.0, 4.5, 19.0, 32.0, 2.0], Sights.MAST: [3.0, 52.0, 48.0, 95.0, 25.0],
	Sights.VIEW: [8.0, 1.5, 9.0, 16.0, -5.0], Sights.WIND: [6.0, 80.0, 0.0, 0.0, 45.0],
}
const HEIGHTS := [3.0, 5.5, 9.0, 14.0]


## Trees near a place, as egg shapes: [middle x, y, z, half width, half height] each, all in the world's own metres.
static func trees(gen: WorldGen, middle: Vector2, reach: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for iz in range(floori((middle.y - reach) / TREE_TILE), floori((middle.y + reach) / TREE_TILE) + 1):
		for ix in range(floori((middle.x - reach) / TREE_TILE), floori((middle.x + reach) / TREE_TILE) + 1):
			var solid: PackedFloat32Array = gen.build_plants(0, ix, iz).get("solid", PackedFloat32Array())
			for i in range(0, solid.size(), 5):
				if solid[i] < 0.0: # a stone
					continue
				var size: Vector2 = TreeBuilder.SIZE[TreeBuilder.KINDS[int(solid[i])]] * solid[i + 4]
				out.append_array([ix * TREE_TILE + solid[i + 1], solid[i + 2] + size.y * 0.56, iz * TREE_TILE + solid[i + 3], size.x * 0.46, size.y * 0.44])
	return out


## What of a place should be in the picture, seen from one side: points in the world.
static func points(s: Dictionary, hubs: Array, from: Vector3, look: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var kind := int(s["kind"])
	var foot := Vector3(float(s["x"]), float(s["y"]), float(s["z"]))
	var ahead := Vector3(look.x - from.x, 0.0, look.z - from.z).normalized()
	var side := Vector3(-ahead.z, 0.0, ahead.x)
	if kind == Sights.WIND:
		for hub: Vector3 in hubs:
			if (hub - from).normalized().dot((look - from).normalized()) > 0.8:
				out.append_array([hub, hub + side * 24.0, hub - side * 24.0, hub + Vector3.DOWN * 24.0, hub + Vector3.DOWN * 45.0, hub + Vector3.DOWN * 62.0])
		return out
	var shape: Array = SHAPE[kind]
	for across: float in [-0.9, -0.45, 0.0, 0.45, 0.9]:
		for up: float in [0.25, 0.6, 0.95]:
			out.append(foot + side * across * float(shape[0]) + Vector3.UP * up * float(shape[1]))
	if kind == Sights.VIEW: # and the country beyond
		for far: float in [60.0, 130.0, 260.0]:
			for across: float in [-0.35, 0.0, 0.35]:
				out.append(foot + (ahead + side * across) * far + Vector3.UP * 3.0)
	return out


## The share of the points that can be seen from a spot, 0 to 1.
static func seen(gen: WorldGen, wood: PackedFloat64Array, from: Vector3, aims: PackedVector3Array) -> float:
	if aims.is_empty():
		return 0.0
	var clear := 0
	for aim in aims:
		var way := aim - from
		var long := way.length()
		var hidden := false
		for t in range(0, wood.size(), 5):
			var to := Vector3(wood[t] - from.x, wood[t + 1] - from.y, wood[t + 2] - from.z)
			# Squeezed so that the egg is a ball of one metre.
			var k := Vector3(1.0 / wood[t + 3], 1.0 / wood[t + 4], 1.0 / wood[t + 3])
			var d := way * k
			var c := to * k
			var on := clampf(c.dot(d) / d.length_squared(), 0.0, 1.0)
			if (d * on - c).length_squared() < 1.0:
				hidden = true
				break
		if not hidden:
			for step in range(1, int(long / 12.0)):
				var p := from + way * (step * 12.0 / long)
				if gen.height(p.x, p.z) > p.y + 0.3:
					hidden = true
					break
		if not hidden:
			clear += 1
	return float(clear) / aims.size()


## Where the picture was taken before anything was compared: a little beside the gate.
static func by_gate(gen: WorldGen, s: Dictionary, hubs: Array) -> Array:
	var middle := Vector2(float(s["x"]), float(s["z"]))
	var gate := Vector2(float(s["gate_x"]), float(s["gate_z"]))
	var out := (gate - middle).normalized()
	var tall := int(s["kind"]) in Sights.TALL
	var at := gate + out * (26.0 if tall else 9.0) + out.orthogonal() * 13.0
	return [_eye(gen, at, 3.0 if tall else 5.5), _look(s, hubs, at)]


static func _eye(gen: WorldGen, at: Vector2, up: float) -> Vector3:
	var ground: float = gen.surface_at(at.x, at.y)[6]
	var water: float = gen.water_level_at(at.x, at.y)
	return Vector3(at.x, maxf(ground, 0.0 if is_nan(water) else water) + up, at.y)


static func _look(s: Dictionary, hubs: Array, at: Vector2) -> Vector3:
	var best := Vector3(float(s["x"]), float(s["y"]) + float(SHAPE[int(s["kind"])][4]), float(s["z"]))
	if int(s["kind"]) == Sights.WIND: # towards the nearest one that is not overhead
		var near := INF
		for hub: Vector3 in hubs:
			var d := Vector2(hub.x, hub.z).distance_to(at)
			if d > 110.0 and d < near:
				near = d
				best = hub + Vector3.DOWN * 18.0
	elif int(s["kind"]) == Sights.VIEW: # over the wall and out into the country
		var middle := Vector2(best.x, best.z)
		var out := (middle - Vector2(float(s["gate_x"]), float(s["gate_z"]))).normalized() * 45.0
		best += Vector3(out.x, 0.0, out.y)
	return best


## How much of the picture trees close by take up, 0 to 1.
static func crowded(wood: PackedFloat64Array, from: Vector3, look: Vector3, room: float) -> float:
	var ahead := (look - from).normalized()
	var side := ahead.cross(Vector3.UP).normalized()
	var up := side.cross(ahead)
	var hit := 0
	for x in range(-3, 4):
		for y in range(-1, 2):
			var way := (ahead + side * x * 0.26 + up * y * 0.3).normalized() * room
			for t in range(0, wood.size(), 5):
				var k := Vector3(1.0 / wood[t + 3], 1.0 / wood[t + 4], 1.0 / wood[t + 3])
				var c := Vector3(wood[t] - from.x, wood[t + 1] - from.y, wood[t + 2] - from.z) * k
				var d := way * k
				if (d * clampf(c.dot(d) / d.length_squared(), 0.0, 1.0) - c).length_squared() < 1.0:
					hit += 1 if absi(x) == 3 else 2 # less harm at the edges
					break
	return hit / 36.0


## The best spots, the best first: [[from, look at, share of the place in sight], ...]. For a thread.
static func find(gen: WorldGen, s: Dictionary, hubs: Array, sun: Vector3 = Vector3.UP) -> Array:
	var kind := int(s["kind"])
	var middle := Vector2(float(s["x"]), float(s["z"]))
	var gate := Vector2(float(s["gate_x"]), float(s["gate_z"]))
	var front := (gate - middle).normalized()
	var shape: Array = SHAPE[kind]
	var wind := kind == Sights.WIND
	var wood := trees(gen, middle, float(shape[3]) + 20.0 if not wind else middle.distance_to(gate) + 150.0)
	var spots: Array = []
	var stands: Array = [] # [place, how far round from the front, 0 to 1]
	if wind:
		for along in range(-6, 7):
			for out: float in [-60.0, -20.0, 8.0, 30.0, 70.0]:
				stands.append([gate + front * out + front.orthogonal() * along * 18.0, absf(along) / 12.0])
	else:
		var round_it := 4 if kind == Sights.VIEW else 11 # of 24 parts of the circle, to each side
		for a in range(-round_it, round_it + 2 if round_it == 11 else round_it + 1):
			for d in 3:
				stands.append([middle + front.rotated(a * TAU / 24.0 + 0.12) * lerpf(float(shape[2]), float(shape[3]), d / 2.0), absf(absf(a) - 1.5) / 12.0]) # a little from the side looks best
	# The likeliest first, and no further once nothing that is left can be better than what there is.
	var tries: Array = [] # [how good it could be at most, from, look]
	for stand: Array in stands:
		var at: Vector2 = stand[0]
		var ground := _eye(gen, at, 0.0)
		var look := _look(s, hubs, at)
		var flat := Vector2(look.x - ground.x, look.z - ground.z).normalized()
		var behind := -flat.dot(Vector2(sun.x, sun.z)) # the sun at one's back lights the place
		for up: float in HEIGHTS:
			if up > 6.0 and kind == Sights.VIEW:
				continue
			tries.append([1.0 - 0.12 * float(stand[1]) - 0.006 * up + 0.05 * behind, ground + Vector3.UP * up, look])
	tries.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for one: Array in tries:
		if spots.size() >= 4 and float(spots[3][3]) >= float(one[0]):
			break
		var from: Vector3 = one[1]
		var look: Vector3 = one[2]
		var ahead := (look - from) * Vector3(1.0, 0.0, 1.0)
		var far := ahead.length() + 30.0
		ahead = ahead.normalized()
		var before := PackedFloat64Array() # only what stands on this side of the place
		var inside := false
		for t in range(0, wood.size(), 5):
			var off := Vector3(wood[t] - from.x, wood[t + 1] - from.y, wood[t + 2] - from.z)
			if (off / Vector3(wood[t + 3] + 2.5, wood[t + 4] + 2.0, wood[t + 3] + 2.5)).length_squared() < 1.0:
				inside = true # leaves in front of the lens
				break
			var along := off.dot(ahead)
			if along > -wood[t + 3] and along < far:
				before.append_array(wood.slice(t, t + 5))
		if inside:
			continue
		var clear := seen(gen, before, from, points(s, hubs, from, look))
		var room := 40.0 if wind or kind == Sights.VIEW else maxf(from.distance_to(look) - float(shape[0]), 8.0)
		var good := float(one[0]) - (1.0 - clear) - 0.4 * crowded(before, from, look, room)
		spots.append([from, look, clear, good])
		spots.sort_custom(func(a: Array, b: Array) -> bool: return a[3] > b[3])
		if spots.size() > 8:
			spots.pop_back()
	return spots
