extends SceneTree
## Every road that meets a river or a lake crosses it on a bridge, clear of the water, and
## places stand on dry ground. Run: tools/godot_run.sh 120 --headless -s tests/bridge_test.gd

const SEEDS: Array[int] = [1, 7, 42]
const REACH := 5

var failed := 0


func _init() -> void:
	for s: int in Array(Args.text("seeds").split(",")).map(func(t: String) -> int: return int(t)) if Args.has("seeds") else SEEDS:
		_world(s)
	print("bridge test: ", "PASSED" if failed == 0 else "FAILED")
	quit(0 if failed == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "FAILED  ") + what)
	if not ok:
		failed += 1


func _world(s: int) -> void:
	var g := WorldGen.new()
	g.seed = s
	var roads := 0
	var bridges := 0
	var wet := 0
	var low := 0
	var drowned := 0
	var along := 0
	var where := ""
	for cj in range(-REACH, REACH):
		for ci in range(-REACH, REACH):
			var n := g.get_node(ci, cj)
			if n["exists"] and not is_nan(g.water_level_at(float(n["x"]), float(n["z"]))):
				drowned += 1
			for dir: int in g.get_cell(ci, cj)["roads"]:
				roads += 1
				var r := g.get_road(ci, cj, dir)
				var p: PackedFloat64Array = r["points"]
				var y: PackedFloat32Array = r["y"]
				var bridge: PackedByteArray = r["bridge"]
				var tunnel: PackedByteArray = r["tunnel"]
				var run := 0
				for i in y.size():
					if bridge[i] == 1:
						bridges += int(run == 0)
						run += 1
						along = maxi(along, run)
					else:
						run = 0
					if tunnel[i] == 1:
						continue
					var level := g.water_level_at(p[i * 2], p[i * 2 + 1])
					if is_nan(level):
						continue
					if bridge[i] == 0 and bridge[maxi(i - 1, 0)] == 0 and bridge[mini(i + 1, y.size() - 1)] == 0:
						wet += 1
						where = "%.0f, %.0f" % [p[i * 2], p[i * 2 + 1]]
					elif y[i] < level + 1.2:
						low += 1
						where = "%.0f, %.0f" % [p[i * 2], p[i * 2 + 1]]
	_check(bridges > 5, "seed %d: %d roads, %d bridges, the longest %d m" % [s, roads, bridges, along * 6])
	_check(wet == 0, "seed %d: %d points of road in water without a bridge %s" % [s, wet, where])
	_check(low == 0, "seed %d: %d points of a bridge less than 1.2 m above the water %s" % [s, low, where])
	_check(drowned == 0, "seed %d: %d junctions in water" % [s, drowned])
