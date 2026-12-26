extends Node
## Is every bridge open to drive over, and closed at its edges? Builds every bridge of a stretch of
## world and pushes a box as wide as the road (never narrower than a lorry) and as high as a lorry
## along every road there: nothing may stand in it. No bend may be too tight for that lorry. Then feels along both edges of every deck: a wall
## has to stop a car wherever there is a drop.
##   tools/godot_run.sh 300 --headless res://tests/deck_test.tscn [-- --seeds=20261224,7 --reach=5]

const LORRY := 2.55 # metres wide
const HIGH := 3.9
const LOW := 0.35 # what a wheel climbs over anyway
const STEP := 2.0
## Corners left as they are, since a town's streets and lots were laid out by them. A car gets round, a bus or a
## lorry with a trailer does not: WorldGen says so in the road's "tightest".
const LEFT := {20261224: ["0,7,1"], 1: ["5,-9,0", "-5,4,3", "-5,5,0", "-5,5,2"], 2: ["4,-3,0"], 3: ["-1,8,1"],
		7: ["3,5,0", "3,5,1", "-4,-8,1", "0,-1,1", "-5,8,0"], 42: ["-7,-8,0", "-8,-8,0"]}
const DROP := 1.2 # where the finished ground lies deeper than this beside the road, a wall is needed

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	var seeds: Array = [20261224, 7]
	if Args.has("seeds"):
		seeds = Array(Args.text("seeds").split(",")).map(func(t: String) -> int: return int(t))
	for s: int in seeds:
		await _world(s, int(Args.number("reach", 9.0)))
	print("DECK TEST PASSED" if failures == 0 else "DECK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _world(s: int, reach: int) -> void:
	var gen := WorldGen.new()
	gen.seed = s
	var maker := Bridges.new()
	var bodies: Array[Node] = []
	var roads: Array = [] # [name, data]
	var decks := 0
	for cj in range(-reach, reach):
		for ci in range(-reach, reach):
			for dir: int in gen.get_cell(ci, cj)["roads"]:
				var d := gen.get_road(ci, cj, dir)
				roads.append(["%d,%d,%d" % [ci, cj, dir], d])
				for run: Array in Bridges.runs(d):
					var built := maker.build(gen, d, run[0], run[1])
					var body := StaticBody3D.new()
					var col := CollisionShape3D.new()
					col.shape = built["shape"]
					body.add_child(col)
					body.position = Vector3(built["ox"], 0.0, built["oz"])
					add_child(body)
					bodies.append(body)
					decks += 1
	maker.free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_viewport().find_world_3d().direct_space_state
	var box := BoxShape3D.new()
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	var places := 0
	var edges := 0
	var stuck: Dictionary = {} # road -> [how often, where]
	var open: Dictionary = {}
	var sharp: Dictionary = {}
	for road: Array in roads:
		var d: Dictionary = road[1]
		var hw := float(d["half_width"])
		var bridge: PackedByteArray = d["bridge"]
		var n := bridge.size()
		if not bool(d["in_town"]) and int(d["kind"]) < 2: # motorway_test measures those
			_bends(sharp, road[0], d)
		var fast := int(d["kind"]) >= 2
		var lanes: Dictionary = {} # sample a bridge begins at -> the roads that run beside it
		# A slip road parts from a motorway where a wall of that may just have ended.
		var f := 0.34 if int(d["kind"]) == 3 else 0.0
		while f < n - 1.01:
			var at := TownBuilder.curve_at(d, f)
			var o := Vector3(at["x"], at["y"], at["z"])
			var right := Vector3(-float(at["tz"]), float(at["bank"]), float(at["tx"])).normalized()
			var rise := (float(d["y"][int(f) + 1]) - float(d["y"][int(f)])) / 6.0
			var back := -Vector3(at["tx"], rise, at["tz"]).normalized()
			var up := back.cross(right).normalized()
			query.transform = Transform3D(Basis(right, up, back).orthonormalized(), o + up * (LOW + HIGH) * 0.5)
			# On motorways and slip roads the hard shoulder has to be free too.
			var i := int(f)
			var wide := minf(minf(d["left"][i], d["left"][i + 1]), minf(d["right"][i], d["right"][i + 1])) if fast else hw + 1.0
			box.size = Vector3(maxf(wide, LORRY * 0.5) * 2.0, HIGH - LOW, STEP * 1.1)
			places += 1
			if not space.intersect_shape(query, 1).is_empty():
				_note(stuck, road[0], o, f)
			if bridge[int(f)] == 1 and bridge[int(f) + 1] == 1:
				for side: float in [-1.0, 1.0]:
					var out := o + right * side * (_edge(d, f, side) + 4.0)
					edges += 1
					if o.y - gen.height(out.x, out.z) < DROP or _on_road(d, out, f):
						continue
					if fast:
						var from := i
						while from > 0 and bridge[from - 1] == 1:
							from -= 1
						if not lanes.has(from):
							var to := i
							while to < n - 1 and bridge[to + 1] == 1:
								to += 1
							lanes[from] = Roadside.others(gen, d, from, to)
						if Roadside.on_lane(lanes[from], o + right * side * (_edge(d, f, side) + 0.7)):
							continue # another road's tarmac lies there
					# An opening counts from 1.2 m: no vehicle is so narrow, and none has to be found twice.
					if _free(space, d, f, side) and ((_free(space, d, f + 0.1, side) and _free(space, d, f + 0.2, side)) or (f >= 0.2 and _free(space, d, f - 0.1, side) and _free(space, d, f - 0.2, side))):
						_note(open, road[0], o, f)
			f += STEP / 6.0
	for body in bodies:
		body.queue_free()
	check(decks > 5 and places > 1000, "seed %d: %d roads, %d bridges, %d places tried" % [s, roads.size(), decks, places])
	_tell(s, stuck, "seed %d: nothing stands in the way of a car or a lorry on a bridge" % s)
	_tell(s, sharp, "seed %d: no bend in open country tighter than half of what its kind of road may have" % s, true)
	_tell(s, open, "seed %d: a wall wherever the deck has an edge (%d places)" % [s, edges])


## How far the paving reaches on one side.
func _edge(d: Dictionary, f: float, side: float) -> float:
	return Bridges.wall_at(d, f, side) - Bridges.BESIDE_RAIL if int(d["kind"]) >= 2 else float(d["half_width"])


## Whether nothing stands beside the edge of the road. In the crook of a sharp corner the two walls meet well over
## four metres from it.
func _free(space: PhysicsDirectSpaceState3D, d: Dictionary, f: float, side: float) -> bool:
	var at := TownBuilder.curve_at(d, f)
	var edge := _edge(d, f, side)
	var out := Vector3(-float(at["tz"]), float(at["bank"]), float(at["tx"])).normalized() * side
	var from := Vector3(at["x"], float(at["y"]) + 0.3, at["z"])
	var ray := PhysicsRayQueryParameters3D.create(from + out * (edge + 0.2), from + out * (edge + 5.5))
	ray.hit_back_faces = true
	return space.intersect_ray(ray).is_empty()


## Bends no lorry could follow, measured over 6 m and over 12 m each way. The junctions themselves are left out.
func _bends(sharp: Dictionary, name: String, d: Dictionary) -> void:
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	var least: float = [33.0, 27.0, 17.0][int(d["cls"])] * 0.5
	for i in range(4, n - 4):
		var here := Vector2(pts[i * 2], pts[i * 2 + 1])
		for k: int in [1, 2]:
			var a := here - Vector2(pts[(i - k) * 2], pts[(i - k) * 2 + 1])
			var b := Vector2(pts[(i + k) * 2], pts[(i + k) * 2 + 1]) - here
			if (a.length() + b.length()) * 0.5 / maxf(absf(a.angle_to(b)), 0.0001) < least:
				_note(sharp, name, Vector3(here.x, 0.0, here.y), i)
				break


## Whether the same road comes by there, at about this height.
func _on_road(d: Dictionary, p: Vector3, f: float) -> bool:
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	for j in range(maxi(int(f) - 40, 0), mini(int(f) + 40, ys.size() - 1)):
		var a := Vector2(pts[j * 2], pts[j * 2 + 1])
		var b := Vector2(pts[j * 2 + 2], pts[j * 2 + 3])
		if absf(ys[j] - p.y) < 2.0 and Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), a, b).distance_to(Vector2(p.x, p.z)) < float(d["half_width"]) + 2.3: # its wall and coping included
			return true
	return false


func _note(where: Dictionary, road: String, o: Vector3, f: float) -> void:
	if not where.has(road):
		where[road] = [0, "%.0f, %.0f (sample %.0f)" % [o.x, o.z, f]]
	where[road][0] += 1


func _tell(s: int, found: Dictionary, what: String, some_left: bool = false) -> void:
	for road: String in found.keys():
		if some_left and road in LEFT.get(s, []):
			print("  left  seed %d, road %s: %d places, the first at %s" % [s, road, found[road][0], found[road][1]])
			found.erase(road)
	check(found.is_empty(), what)
	for road: String in found:
		print("        road %s: %d places, the first at %s" % [road, found[road][0], found[road][1]])
