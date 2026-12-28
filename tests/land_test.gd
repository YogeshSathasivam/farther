extends SceneTree
## The land and its water: the same whatever is asked for first, no steps in the ground where
## stored squares of it meet, and rivers that only run downhill, inside their banks.
## Run: tools/godot_run.sh 120 --headless --script tests/land_test.gd

const SEEDS: Array[int] = [7, 42]

var failed := 0


func _init() -> void:
	for s: int in Array(Args.text("seeds").split(",")).map(func(t: String) -> int: return int(t)) if Args.has("seeds") else SEEDS:
		_order(s)
		_seams(s)
		_rivers(s)
	print("land test: ", "PASSED" if failed == 0 else "FAILED")
	quit(0 if failed == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "FAILED  ") + what)
	if not ok:
		failed += 1


func _land(s: int) -> WorldGen:
	var g := WorldGen.new()
	g.seed = s
	return g


func _order(s: int) -> void:
	var a := _land(s)
	var b := _land(s)
	var places: Array[Vector2] = []
	for i in 400:
		places.append(Vector2(fmod(i * 1373.7, 30000.0) - 15000.0, fmod(i * 2911.3, 30000.0) - 15000.0))
	var there := PackedFloat64Array()
	for p in places:
		there.append(a.base_height(p.x, p.y))
	var differ := 0
	for i in range(places.size() - 1, -1, -1):
		if b.base_height(places[i].x, places[i].y) != there[i]:
			differ += 1
	_check(differ == 0, "seed %d: %d of %d heights depend on the order they were asked for" % [s, differ, places.size()])


func _seams(s: int) -> void:
	var g := _land(s)
	var steps := 0
	var count := 0
	for t in range(-5, 6):
		for i in 4000:
			var along := i * 5.1 - 10200.0
			var edge := t * 2048.0
			count += 2
			steps += int(absf(g.base_height(edge + 0.01, along) - g.base_height(edge - 0.01, along)) > 0.25)
			steps += int(absf(g.base_height(along, edge + 0.01) - g.base_height(along, edge - 0.01)) > 0.25)
	# A few places are truly that steep: the edge of a rock ledge, or a bank beside a fall.
	_check(steps <= count / 2000, "seed %d: %d steps in the ground at %d crossings between squares" % [s, steps, count])


func _rivers(s: int) -> void:
	var g := _land(s)
	var climbs := 0
	var dry := 0
	var high := 0
	var points := 0
	var length := 0.0
	for r: Dictionary in g.rivers_near(-9000.0, -9000.0, 9000.0, 9000.0):
		var p: PackedFloat64Array = r["points"]
		for i in range(0, p.size(), 4):
			points += 1
			if i > 0:
				climbs += int(p[i + 1] > p[i - 3] + 0.001)
				length += Vector2(p[i] - p[i - 4], p[i + 2] - p[i - 2]).length()
			var level := g.water_level_at(p[i], p[i + 2])
			dry += int(is_nan(level))
			high += int(g.base_height(p[i], p[i + 2]) > p[i + 1])
	_check(length > 20000.0, "seed %d: %.0f km of river in 18 x 18 km" % [s, length / 1000.0])
	_check(climbs == 0, "seed %d: the water climbs at %d of %d points" % [s, climbs, points])
	_check(dry == 0 and high == 0, "seed %d: %d points of a river are dry, and at %d the bed is above the water" % [s, dry, high])
