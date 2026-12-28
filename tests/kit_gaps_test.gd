extends Node
## Can one look through a building where two of its parts do not meet? Shoots rays from the height of a
## driver, a lorry and a hill at the edges of everything big, in every use, style, size and distance: whatever
## a ray meets first must show its front. The back of a wall can only be seen through a gap.
##   godot --headless --path . res://tests/kit_gaps_test.tscn [--only=house] [--rays=300]

const Kit := preload("res://tests/kit_test.gd")
const LEAST := 0.35 # shorter edges are knobs and leaves, metres
const KNOB := 0.3 # and so are whole faces no larger than this, metres
const BESIDE := 0.012 # how far beside an edge a ray goes, metres
const FROM := [4.0, 60.0, 330.0] # nobody sees a plainer building from nearer than this, metres
const DEEP := [0.03, 0.3, 0.6] # the back of a thin edge no deeper than this is less than a dot on the screen
const DOT := [0.02, 0.05, 0.25] # a gap narrower than this is less than a dot on the screen from there
const PAST := 1.0 # behind the back of something thin there must be something else within this, metres
const FEW := 1 # rays of some 28000 that may find a way in, for each use: a fold in a round roof, a corner of a step

var failures := 0
var finished := false
var _last := "" # size in cm and front of the face whose back was seen last


func _ready() -> void:
	_run.call_deferred()
	_end.call_deferred()


func _run() -> void:
	var only := ""
	var rays := 260
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		elif a.begins_with("--rays="):
			rays = int(a.trim_prefix("--rays="))
	var kit := BuildingKit.new()
	var names := kit.use_names()
	for name in names:
		if not Kit.SIZES.has(name) or (only != "" and name != only):
			continue
		var shot := 0
		var wrong: Array = []
		for size: Vector2 in Kit.SIZES[name]:
			for style in 6:
				for seed_value: int in [3, 40, 77]:
					var lot := {"w": size.x, "d": size.y, "use": names.find(name), "seed": seed_value + style, "left": seed_value == 40, "right": seed_value == 77, "district": [3, 4, 2, 5, 7, 3][(style + seed_value) % 6]}
					for lod in 3:
						var found := _look(kit.build(lot, style, lod), size, rays, lod, hash([name, style, seed_value, lod, size]))
						shot += int(found[0])
						for w: Array in found[1]:
							wrong.append([style, seed_value, lod, int(size.x)] + w)
		var ok := wrong.size() <= FEW
		print("  %s  %-10s %d rays, %d find a way in" % ["ok  " if ok else "FAIL", name, shot, wrong.size()])
		if not ok or only != "":
			failures += 0 if ok else 1
			_tell(wrong)
	finished = true


## Where the gaps are: style, seed, distance, width of the lot, then the place aimed at and what was seen.
func _tell(wrong: Array) -> void:
	var by := {}
	print("        by distance: %s" % [[0, 1, 2].map(func(l: int) -> int: return wrong.filter(func(w: Array) -> bool: return w[2] == l).size())])
	for w: Array in wrong:
		var key := "style %d seed %d lod %d width %d" % [w[0], w[1], w[2], w[3]]
		if not by.has(key):
			by[key] = []
		by[key].append("%s sees %s of %s" % [w[4], w[5], w[6]])
	var keys := by.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return (by[a] as Array).size() > (by[b] as Array).size())
	for k: String in keys.slice(0, 8):
		print("        %s: %d, as %s" % [k, (by[k] as Array).size(), (by[k] as Array).slice(0, 5)])


func _look(r: Dictionary, size: Vector2, rays: int, lod: int, seed_value: int) -> Array:
	var faces := PackedVector3Array()
	var one_sided := 0
	for part: String in ["solid", "loose", "cut", "glass"]:
		if r[part] != null:
			var mesh := r[part] as ArrayMesh
			faces.append_array(mesh.get_faces())
		if part == "loose":
			one_sided = faces.size() / 3
	if faces.is_empty():
		return [0, []]
	var tri := TriangleMesh.new()
	if not tri.create_from_faces(faces):
		return [0, []]
	# Cloth and the like are drawn from both sides: two sheets in one place, back to back.
	var sheets := {}
	for i in one_sided:
		sheets[_sheet(faces, i, 1.0)] = true
	# The edges of all that is big, each as often as it is long.
	var ends := PackedInt32Array()
	var sums := PackedFloat32Array()
	var sum := 0.0
	for i in one_sided * 3:
		var j := i + 1 if i % 3 < 2 else i - 2
		var a := faces[i]
		var b := faces[j]
		if a.y < 0.05 and b.y < 0.05:
			continue
		var l := a.distance_to(b)
		if l < LEAST:
			continue
		sum += minf(l, 12.0)
		ends.append(i)
		sums.append(sum)
	if ends.is_empty():
		return [0, []]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var wrong: Array = []
	for n in rays:
		var i := ends[mini(sums.bsearch(rng.randf() * sum), ends.size() - 1)]
		var j := i + 1 if i % 3 < 2 else i - 2
		var at := faces[i].lerp(faces[j], rng.randf_range(0.03, 0.97))
		at += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized() * BESIDE
		if at.y < 0.1:
			continue
		var turn := rng.randf() * TAU
		var away := size.length() * 0.5 + rng.randf_range(float(FROM[lod]), float(FROM[lod]) * 3.0 + 40.0)
		var eye := Vector3(sin(turn) * away, [1.2, 1.2, 2.6, 12.0][n % 4], cos(turn) * away)
		var seen: Variant = _back(tri, faces, sheets, one_sided, eye, at, float(DEEP[lod]))
		if seen == null:
			continue
		# A gap is as wide and as high as what its neighbours see too. Rounding along a seam has no width at all.
		var across := (at - eye).normalized().cross(Vector3.UP).normalized()
		var sure := true
		for way: Vector3 in [across, Vector3.UP]:
			var wide := 0
			for turn_to: float in [1.0, -1.0]:
				for k in range(1, 5):
					if _back(tri, faces, sheets, one_sided, eye, at + way * turn_to * float(k) * float(DOT[lod]) * 0.25, float(DEEP[lod])) == null:
						break
					wide += 1
			sure = sure and wide >= 4
		if sure:
			wrong.append([at.snapped(Vector3.ONE * 0.01), (seen as Vector3).snapped(Vector3.ONE * 0.01), _last])
	return [rays, wrong]


## Where the back of a wall is what one sees first on the way to a point, or null.
func _back(tri: TriangleMesh, faces: PackedVector3Array, sheets: Dictionary, one_sided: int, eye: Vector3, at: Vector3, deep: float) -> Variant:
	var hit := tri.intersect_ray(eye, (at - eye).normalized())
	if hit.is_empty() or int(hit["face_index"]) >= one_sided:
		return null
	var f := int(hit["face_index"]) * 3
	var place: Vector3 = hit["position"]
	var out := (faces[f + 2] - faces[f]).cross(faces[f + 1] - faces[f]) # fronts run with the clock
	var size := faces[f].max(faces[f + 1]).max(faces[f + 2]) - faces[f].min(faces[f + 1]).min(faces[f + 2])
	if place.y > 0.03 and size.length() > KNOB and out.normalized().dot((at - eye).normalized()) > 0.01 and at.distance_to(place) > deep and not sheets.has(_sheet(faces, f / 3, -1.0)):
		# The missing back of a railing right before a wall does no harm. What does is to see far past where a wall should be.
		_last = "%.0v facing %.1v" % [(size * 100.0), out.normalized()]
		var way := (at - eye).normalized()
		var from := place
		for n in 12:
			hit = tri.intersect_ray(from + way * 0.002, way)
			if hit.is_empty():
				return place
			from = hit["position"]
			if from.distance_to(place) > PAST:
				return place
			f = int(hit["face_index"]) * 3
			if f >= one_sided * 3 or (faces[f + 2] - faces[f]).cross(faces[f + 1] - faces[f]).dot(way) < 0.0 or sheets.has(_sheet(faces, f / 3, -1.0)):
				return null
		return place
	return null


## What a triangle has in common with the one on the back of the same sheet: the room it takes and, turned about, its front.
func _sheet(faces: PackedVector3Array, i: int, turn: float) -> int:
	var a := faces[i * 3]
	var b := faces[i * 3 + 1]
	var c := faces[i * 3 + 2]
	var n := (c - a).cross(b - a).normalized() * turn
	return hash([((a.min(b).min(c) + a.max(b).max(c)) * 50.0).round(), (n * 20.0).round() + Vector3.ZERO])


func _end() -> void:
	if not finished:
		failures += 1
		print("  FAIL  the test ran to its end")
	print("%s" % ["PASSED" if failures == 0 else "FAILED (%d)" % failures])
	get_tree().quit(0 if failures == 0 else 1)
