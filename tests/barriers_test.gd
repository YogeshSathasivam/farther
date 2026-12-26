extends Node
## Steel barriers, bridge walls and direction signs once stood right across the roundabouts of motorway junctions, for
## they follow the line of their road to its very end. Nothing solid may stand on the tarmac of another road or a
## roundabout, or in the mouth of its own.
##   tools/godot_run.sh 170 --headless res://tests/barriers_test.tscn -- [--seed=] [--reach=3] [--quit=900]

const NEAR := 32.0

var gen: WorldGen
var failures := 0
var grid := {} # square -> [[from, to, half its width, height, half the width of the strip down its middle, road key]]
var rings: Array[Dictionary] = []


func _ready() -> void:
	gen = WorldGen.new()
	gen.seed = int(Args.number("seed", 20261224))
	RoadCursor.side = -1.0 if Args.has("left") else 1.0
	var reach := int(Args.number("reach", 3))
	var roads := {}
	for ci in range(-reach, reach + 1):
		for cj in range(-reach, reach + 1):
			var cell := gen.get_cell(ci, cj)
			for node: Dictionary in cell["nodes"]:
				if int(node["control"]) == 3:
					rings.append(node)
				for arm: Array in node["arms"]:
					if not roads.has(arm[0]):
						roads[arm[0]] = gen.get_road(arm[0].x, arm[0].y, arm[0].z)
	for key: Vector3i in roads:
		_lay(key, roads[key])
	var world := World.new()
	world.gen = gen
	var side: Node3D = preload("res://game/world/roadside.gd").new()
	side.set("world", world)
	var fast := 0
	var spent := 0.0 # milliseconds
	var looked := {"barriers": 0, "bridge walls": 0}
	var bad := {"barriers": {}, "bridge walls": {}}
	for key: Vector3i in roads:
		var d: Dictionary = roads[key]
		var pts: PackedFloat64Array = d["points"]
		var n := pts.size() / 2
		if int(d["kind"]) >= 2:
			fast += 1
		var began := Time.get_ticks_usec()
		var made: Dictionary = side.call("_work", d, key, 0, n - 1)
		if int(d["kind"]) >= 2:
			spent += (Time.get_ticks_usec() - began) / 1000.0
		var rails: PackedFloat32Array = made["lists"][2]
		for i in range(0, rails.size(), 12):
			var p := Vector3(rails[i + 3] + float(made["ox"]), rails[i + 7], rails[i + 11] + float(made["oz"]))
			looked["barriers"] += 1
			_judge(p, key, bad["barriers"])
		if d["in_town"]:
			continue
		for run: Array in Bridges.runs(d):
			if Args.has("list") and int(d["kind"]) >= 2:
				print("    bridge of road %s, kind %d, points %d to %d, at (%.0f, %.0f), half width %.1f, edges %.1f %.1f" % [key, d["kind"], run[0], run[1], pts[int(run[0]) * 2], pts[int(run[0]) * 2 + 1], d["half_width"], d["left"][run[0]], d["right"][run[0]]])
			var ends := Bridges.reach(gen, d, int(run[0]), int(run[1]))
			var lanes: Array = Roadside.others(gen, d, int(run[0]), int(run[1])) if int(d["kind"]) >= 2 else []
			for k in int((ends.y - ends.x) * 4.0) + 1:
				var r := TownBuilder.curve_at(d, ends.x + k * 0.25)
				for s: float in [-1.0, 1.0]:
					if not Bridges.walled(d, lanes, ends.x + k * 0.25, s):
						continue
					var lat := s * (Bridges.wall_at(d, ends.x + k * 0.25, s) + Bridges.WALL * 0.5)
					looked["bridge walls"] += 1
					_judge(Vector3(float(r["x"]) - float(r["tz"]) * lat, float(r["y"]), float(r["z"]) + float(r["tx"]) * lat), key, bad["bridge walls"])
	check(fast > 20 and rings.size() > 10, "there are motorways and roundabouts to look at (%d roads, %d of them fast, %d roundabouts)" % [roads.size(), fast, rings.size()])
	for what: String in bad:
		var found: Dictionary = bad[what]
		check(found.is_empty(), "no %s on a road or a roundabout (%d of %d pieces, in %d places)" % [what, found.values().reduce(func(a: int, b: Array) -> int: return a + int(b[0]), 0), looked[what], found.size()])
		for where: String in found.keys().slice(0, 25):
			print("      %s, %d pieces, first at %v" % [where, found[where][0], found[where][1]])
	print("      %.1f ms for the barriers of a whole motorway or slip road on average" % (spent / maxi(fast, 1)))
	print("BARRIERS TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	side.free()
	world.free()
	get_tree().quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _lay(key: Vector3i, d: Dictionary) -> void:
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	var half := float(d["half_width"])
	var left: PackedFloat32Array = d.get("left", PackedFloat32Array())
	var right: PackedFloat32Array = d.get("right", PackedFloat32Array())
	for i in pts.size() / 2 - 1:
		var a := Vector2(pts[i * 2], pts[i * 2 + 1])
		var b := Vector2(pts[i * 2 + 2], pts[i * 2 + 3])
		var piece := [a, b, half, ys[i], float(d["median"]) * 0.5 if float(d["median"]) > 1.0 else 0.0, key,
			maxf(half, minf(left[i], left[i + 1])) if left.size() > i + 1 else half,
			maxf(half, minf(right[i], right[i + 1])) if right.size() > i + 1 else half]
		var square := Vector2i(((a + b) * 0.5 / NEAR).floor())
		if not grid.has(square):
			grid[square] = []
		grid[square].append(piece)


func _judge(p: Vector3, own: Vector3i, bad: Dictionary) -> void:
	var at := Vector2(p.x, p.z)
	var where := ""
	for ring in rings:
		var far := at.distance_to(Vector2(float(ring["x"]), float(ring["z"])))
		if far < float(ring["ring"]) + 3.8 and absf(p.y - float(ring["y"])) < 4.0:
			where = "%s on the roundabout at (%.0f, %.0f)" % [own, ring["x"], ring["z"]]
	var mid := Vector2i((at / NEAR).floor())
	for sx in range(mid.x - 1, mid.x + 2):
		for sz in range(mid.y - 1, mid.y + 2):
			for piece: Array in grid.get(Vector2i(sx, sz), []):
				if piece[5] == own or where != "":
					continue
				var on := Geometry2D.get_closest_point_to_segment(at, piece[0], piece[1])
				var line: Vector2 = piece[1] - piece[0]
				var along := (at - (piece[0] as Vector2)).dot(line) / maxf(line.length_squared(), 0.01)
				if along < 0.0 or along > 1.0:
					continue # past its end, or nearer to its next piece
				var far := on.distance_to(at)
				if far < float(piece[7] if line.cross(at - (piece[0] as Vector2)) > 0.0 else piece[6]) - 0.1 and far >= float(piece[4]) and absf(p.y - float(piece[3])) < 3.0:
					where = "%s on the road %s" % [own, piece[5]]
	if where != "":
		if not bad.has(where):
			bad[where] = [0, p]
		bad[where][0] += 1
