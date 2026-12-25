extends Node
## Where a jump, a reset and a start set a vehicle down: in a lane, facing the way that lane is driven, clear of every
## junction. Aims at the very middle of cities, towns and villages in three worlds, at their junctions, and at random
## places in the country. --all aims at more of them.

const SEEDS := [20261224, 11, 4242]
const CITIES := 50
const KINDS := ["", "village", "town", "city"] # as in WorldGen.get_place()

var _bad := 0
var _checked := 0
var _worst := 0.0


func _ready() -> void:
	for on_right: float in [1.0, -1.0]:
		RoadCursor.side = on_right
		for number: int in SEEDS:
			var gen := WorldGen.new()
			gen.set_seed(number)
			var world := World.new()
			world.gen = gen
			var seen := [0, 0, 0, 0]
			var ring := 0
			while seen[3] < (CITIES if on_right > 0.0 else 8) and ring < 160:
				for cell: Vector2i in _ring(ring):
					var place := gen.get_place(cell.x, cell.y)
					if place.is_empty():
						continue
					var kind := int(place["type"])
					var most: int = CITIES if on_right > 0.0 else 8
					if seen[kind] >= (most if kind == 3 else most / 3):
						continue
					seen[kind] += 1
					_try(world, float(place["x"]), float(place["z"]), "%s of world %d" % [KINDS[kind], number])
				ring += 1
			var rng := RandomNumberGenerator.new()
			rng.seed = number
			for i in 40:
				_try(world, rng.randf_range(-30000.0, 30000.0), rng.randf_range(-30000.0, 30000.0), "country of world %d" % number)
			print("  world %d, driving on the %s: %d cities, %d towns, %d villages" % [number, "right" if on_right > 0.0 else "left", seen[3], seen[2], seen[1]])
			if on_right > 0.0:
				_expect(seen[3] >= CITIES, "%d cities found in world %d" % [seen[3], number])
			world.free()
	RoadCursor.side = 1.0
	_expect(_bad == 0, "%d places, %d of them wrong; %.1f m from a junction at the least" % [_checked, _bad, _worst])
	print("lane test: ", "PASSED" if _failed == 0 else "%d FAILED" % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


var _failed := 0


func _expect(ok: bool, what: String) -> void:
	print("  ", "ok    " if ok else "FAIL  ", what)
	if not ok:
		_failed += 1


func _ring(r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in range(-r, r + 1):
		for j in range(-r, r + 1):
			if maxi(absi(i), absi(j)) == r:
				out.append(Vector2i(i, j))
	return out


func _try(world: World, x: float, z: float, where: String) -> void:
	for facing: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT]:
		for what: String in ["teleport", "recover"]:
			var at := Transform3D(Basis.looking_at(facing, Vector3.UP), Vector3(x, 0.0, z))
			var spot := world.find_spot(what, at, facing, 3000.0)
			if spot.get("road", false):
				_check(world.gen, spot, "%s, %s" % [where, what])


## Checked against the roads themselves, not against how the place was chosen.
func _check(gen: WorldGen, spot: Dictionary, where: String) -> void:
	_checked += 1
	var p := Vector2(spot["x"], spot["z"])
	var facing := Vector2((spot["facing"] as Vector3).x, (spot["facing"] as Vector3).z)
	var wrong: PackedStringArray = []
	var hit := gen.nearest_road(p.x, p.y, 60.0)
	if not hit.get("found", false):
		_bad += 1
		print("  FAIL  no road at ", where)
		return
	var road := gen.get_road(int(hit["ci"]), int(hit["cj"]), int(hit["dir"]))
	var way := Vector2(hit["tx"], hit["tz"])
	var along := facing.dot(way)
	if absf(along) < 0.95:
		wrong.append("stands across the road (%.2f)" % along)
	var lateral := float(hit["lateral"]) * signf(along) # to the right of the way it faces
	var width := float(road["lane_width"])
	if bool(road["one_way"]):
		if (along > 0.0) != (RoadCursor.side > 0.0):
			wrong.append("against a one-way road")
		if absf(lateral) > int(road["lanes"]) * width * 0.5:
			wrong.append("beside the lanes")
	else:
		var off := lateral * RoadCursor.side
		var edge := float(road["median"]) * 0.5 + int(road["lanes"]) * width
		if off < float(road["median"]) * 0.5 + 0.8 or off > maxf(edge, float(road["half_width"])) - 0.8:
			wrong.append("%.1f m from the middle, lanes from %.1f to %.1f" % [off, float(road["median"]) * 0.5, edge])
	# Every junction near it, whichever road it belongs to.
	var pts: PackedFloat64Array = road["points"]
	var from_a := 0.0
	var to_b := 0.0
	for i in range(1, pts.size() / 2):
		var step := Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length()
		if i <= int(hit["index"]):
			from_a += step
		elif i == int(hit["index"]) + 1:
			from_a += step * float(hit["t"])
			to_b += step * (1.0 - float(hit["t"]))
		else:
			to_b += step
	var clear := minf(from_a - float(road["a_radius"]), to_b - float(road["b_radius"]))
	if _checked == 1 or clear < _worst:
		_worst = clear
	if clear < 11.5:
		wrong.append("%.1f m from a junction, on a road of %.0f m" % [clear, from_a + to_b])
	if not wrong.is_empty():
		_bad += 1
		if _bad <= 12:
			print("  FAIL  %s: %s at %.0f, %.0f" % [where, "; ".join(wrong), p.x, p.y])
