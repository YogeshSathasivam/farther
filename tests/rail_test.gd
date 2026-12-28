extends SceneTree
## Are the railways sound? For several worlds: the same whatever is asked for first, gentle bends and climbs, clear
## of buildings, water only under a bridge, every road that gets across known as a crossing with room enough, the
## road smooth over the rails, and each station beside its track.
##   godot --headless --path . -s tests/rail_test.gd [-- --seeds=20261224+7+99]

const REACH := 9000.0
const LEAST_BEND := 380.0 # metres
const MOST_CLIMB := 0.035

var failures := 0
var levels := 0
var starts := 0 # places where a drive may begin, and how many of them have a line near
var near := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	var seeds := "20261224+7+99"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = a.trim_prefix("--seeds=")
	for text in seeds.split("+"):
		_world(int(text))
	check(levels > 4, "%d level crossings in all these worlds" % levels)
	check(near >= starts * 0.6, "%d of %d starts have a line within %.0f km" % [near, starts, REACH / 1000.0])
	print("RAIL TEST PASSED" if failures == 0 else "RAIL TEST FAILED (%d)" % failures)
	quit(1 if failures > 0 else 0)


static func _gen(world_seed: int) -> WorldGen:
	var gen := WorldGen.new()
	gen.set_seed(world_seed)
	return gen


func _world(world_seed: int) -> void:
	print("World %d" % world_seed)
	var gen := _gen(world_seed)
	for start in range(-1, 9):
		var s := gen.find_spawn(0.0, 0.0, start)
		if s.is_empty():
			continue
		var line := gen.road_line(s["ci"], s["cj"], s["dir"])
		var mid := line.size() / 4 * 2
		starts += 1
		near += int(not gen.get_rails_near(line[mid] - REACH, line[mid + 1] - REACH, line[mid] + REACH, line[mid + 1] + REACH).is_empty())
	var keys: Array = []
	var reach := REACH
	while keys.is_empty() and reach < REACH * 4.0: # few lines run through country that is all mountains
		keys = gen.get_rails_near(-reach, -reach, reach, reach)
		reach += 4000.0
	var lines := {}
	for key: Vector3i in keys:
		lines[key] = gen.get_rail(key.x, key.y, key.z)
	check(not keys.is_empty(), "%d lengths of line within %.0f km" % [keys.size(), (reach - 4000.0) / 1000.0])
	_same(world_seed, lines)
	_together(world_seed, lines)
	_shape(gen, lines)
	_cells(gen, lines)


## Another generator is asked for roads and cells first and for the lines in the opposite order.
func _same(world_seed: int, lines: Dictionary) -> void:
	var other := _gen(world_seed)
	other.get_cell(2, -1)
	var keys := lines.keys()
	keys.reverse()
	var off := 0
	for key: Vector3i in keys:
		var r := other.get_rail(key.x, key.y, key.z)
		var mine: Dictionary = lines[key]
		if r["points"] != mine["points"] or r["y"] != mine["y"] or r["bridge"] != mine["bridge"] or str(r["calls"]) != str(mine["calls"]):
			off += 1
	check(off == 0, "the same lines in whatever order they are asked for (%d differ)" % off)


## Several threads ask a new generator for the same lines and roads at once: nobody may wait for ever, and all get
## what one thread alone would.
func _together(world_seed: int, lines: Dictionary) -> void:
	var gen := _gen(world_seed)
	var keys := lines.keys()
	var off := []
	off.resize(24)
	var work := func(i: int) -> void:
		var bad := 0
		if i % 4 == 3:
			gen.get_cell(i % 3 - 1, i / 8 - 1)
		for n in keys.size():
			var key: Vector3i = keys[(n * (1 if i % 2 == 0 else -1) + i) % keys.size()]
			var r := gen.get_rail(key.x, key.y, key.z)
			bad += int(r["points"] != lines[key]["points"] or r["y"] != lines[key]["y"])
		off[i] = bad
	var group := WorkerThreadPool.add_group_task(work, off.size(), 8)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var sum := 0
	for bad: int in off:
		sum += bad
	check(sum == 0, "and when eight threads ask for them at once (%d differ)" % sum)


func _shape(gen: WorldGen, lines: Dictionary) -> void:
	var bend := INF
	var climb := 0.0
	var bend_at := ""
	var wet := 0
	var joints := 0.0
	var turns := 0.0
	for key: Vector3i in lines:
		var r: Dictionary = lines[key]
		var pts: PackedFloat64Array = r["points"]
		var y: PackedFloat32Array = r["y"]
		var n := y.size()
		for i in range(8, n - 8):
			var a := Vector2(pts[i * 2] - pts[i * 2 - 16], pts[i * 2 + 1] - pts[i * 2 - 15])
			var b := Vector2(pts[i * 2 + 16] - pts[i * 2], pts[i * 2 + 17] - pts[i * 2 + 1])
			var radius := 48.0 / maxf(absf(a.angle_to(b)), 1e-6)
			if radius < bend:
				bend = radius
				bend_at = "%.0f, %.0f" % [pts[i * 2], pts[i * 2 + 1]]
			climb = maxf(climb, absf(y[i + 4] - y[i - 4]) / 48.0)
		for i in range(0, n, 3):
			var level := gen.water_level_at(pts[i * 2], pts[i * 2 + 1])
			if not is_nan(level) and level > gen.base_height(pts[i * 2], pts[i * 2 + 1]) and level > y[i] - 3.0 and r["bridge"][i] == 0 and r["tunnel"][i] == 0:
				wet += 1
		# Where two lengths meet they meet in the same place and the same direction.
		for e in 2:
			if bool(r["ends_b" if e else "ends_a"]):
				continue
			var next: Vector3i = r["next_b" if e else "next_a"]
			var q := gen.get_rail(next.x, next.y, next.z)
			if not bool(q["exists"]):
				failures += 1
				print("  FAIL  length %s leads to nothing at %s" % [key, next])
				continue
			var p2: PackedFloat64Array = q["points"]
			var k := pts.size() - 2 if e else 0
			var k2 := p2.size() - 2 if e else 0
			var s := -2 if e else 2
			var here := Vector2(pts[k], pts[k + 1])
			joints = maxf(joints, here.distance_to(Vector2(p2[k2], p2[k2 + 1])) + absf(y[k / 2] - (q["y"] as PackedFloat32Array)[k2 / 2]))
			turns = maxf(turns, absf((here - Vector2(pts[k + s], pts[k + s + 1])).angle_to(Vector2(p2[k2 + s], p2[k2 + s + 1]) - Vector2(p2[k2], p2[k2 + 1]))))
	check(bend >= LEAST_BEND, "the sharpest bend has a radius of %.0f m (at %s)" % [bend, bend_at])
	check(climb <= MOST_CLIMB, "the steepest climb is %.2f %%" % (climb * 100.0))
	check(wet == 0, "no water over or close under the tracks but where there is a bridge (%d places)" % wet)
	check(joints < 0.05 and turns < 0.02, "lengths meet within %.3f m and %.2f degrees" % [joints, rad_to_deg(turns)])


func _cells(gen: WorldGen, lines: Dictionary) -> void:
	var paths := {}
	var boxes := {}
	for key: Vector3i in lines:
		paths[key] = gen.make_rail_path(key.x, key.y, key.z)
		var pts: PackedFloat64Array = lines[key]["points"]
		var box := Rect2(pts[0], pts[1], 0, 0)
		for i in range(0, pts.size(), 2):
			box = box.expand(Vector2(pts[i], pts[i + 1]))
		boxes[key] = box.grow(80.0)
	var gap := func(x: float, z: float) -> Array:
		var best := INF
		var which := Vector3i.ZERO
		for key: Vector3i in paths:
			if (boxes[key] as Rect2).has_point(Vector2(x, z)):
				var d: float = (paths[key] as RailPath).gap(x, z)
				if d < best:
					best = d
					which = key
		return [best, which]
	var lots := 0
	var lots_bad := PackedStringArray()
	var roads := 0
	var kinds := [0, 0, 0]
	var level: Array[String] = [] # crossings on motorways
	var bridges := 0
	var tight: Array[String] = [] # too little room between road and rails
	var strays := PackedStringArray()
	var rough := PackedStringArray()
	var worst := 0.0
	var low := INF
	var angle := INF
	var close := INF
	var stations := 0
	var odd := PackedStringArray()
	var no_road := PackedStringArray()
	for cj in range(-3, 3):
		for ci in range(-3, 3):
			var cell := gen.get_cell(ci, cj)
			for l: Dictionary in cell.get("lots", []):
				var x := float(l["x"])
				var z := float(l["z"])
				var g: Array = gap.call(x, z)
				lots += 1
				if g[0] < 70.0:
					# The nearest corner of the lot, turned as it stands.
					var yaw := float(l["yaw"])
					var least := INF
					for u: float in [-0.5, 0.0, 0.5]:
						for v: float in [-0.5, 0.0, 0.5]:
							var du := float(l["w"]) * u
							var dv := float(l["d"]) * v
							least = minf(least, gap.call(x + cos(yaw) * du + sin(yaw) * dv, z - sin(yaw) * du + cos(yaw) * dv)[0])
					if least < 5.5:
						lots_bad.append("%.0f, %.0f (%.1f m)" % [x, z, least])
			for f: Dictionary in cell.get("facilities", []):
				if int(f["kind"]) != 9:
					continue
				stations += 1
				var g: Array = gap.call(float(f["x"]), float(f["z"]))
				if not f.has("platforms") or g[0] > 60.0:
					odd.append("%.0f, %.0f" % [f["x"], f["z"]])
				else:
					# Its road has to come by at the gate, or nobody gets there.
					var k: Vector3i = f["road"]
					var by := INF
					for c: Dictionary in gen.get_road(k.x, k.y, k.z).get("rail_crosses", []):
						if bool(c["gate"]):
							by = minf(by, Vector2(float(c["x"]) - float(f["x"]), float(c["z"]) - float(f["z"])).length())
					if by > 190.0:
						no_road.append("%.0f, %.0f" % [f["x"], f["z"]])
					for p: Dictionary in f["platforms"]:
						var d: float = gap.call(float(p["x"]), float(p["z"]))[0]
						if absf(d - 5.9) > 0.6:
							odd.append("platform %.0f, %.0f (%.1f m)" % [p["x"], p["z"], d])
			for dir: int in cell["roads"]:
				var d := gen.get_road(ci, cj, dir)
				if int(d["kind"]) == 1:
					continue # streets
				roads += 1
				var wide := int(d["kind"]) == 2
				var pts: PackedFloat64Array = d["points"]
				var y: PackedFloat32Array = d["y"]
				var n := y.size()
				var crosses: Array = d.get("rail_crosses", [])
				for q: Dictionary in crosses:
					kinds[int(q["kind"])] += 1
					var i := clampi(int(float(q["at"]) / 6.0), 0, n - 2)
					var road_y := lerpf(y[i], y[i + 1], float(q["at"]) / 6.0 - i)
					var way := Vector2(pts[i * 2 + 2] - pts[i * 2], pts[i * 2 + 3] - pts[i * 2 + 1]).normalized()
					var sine := absf(way.cross(Vector2(q["tx"], q["tz"])))
					match int(q["kind"]):
						0:
							if wide:
								level.append("%.0f, %.0f" % [q["x"], q["z"]])
							angle = minf(angle, rad_to_deg(asin(clampf(sine, 0.0, 1.0))))
							close = minf(close, minf(float(q["at"]), (n - 1) * 6.0 - float(q["at"])))
							var kick := _feel(d, q)
							worst = maxf(worst, kick)
							if kick > 0.06 or absf(road_y - float(q["y"])) > 0.12:
								rough.append("%.0f, %.0f (%.3f, %.2f m)" % [q["x"], q["z"], kick, road_y - float(q["y"])])
						1:
							if road_y - float(q["y"]) < 5.0:
								tight.append("%.1f m over at %.0f, %.0f, road %s of kind %d, at %.0f of %.0f" % [road_y - float(q["y"]), q["x"], q["z"], Vector3i(ci, cj, dir), d["kind"], q["at"], (n - 1) * 6.0])
							low = minf(low, road_y - float(q["y"]))
							bridges += int(wide)
						2:
							if float(q["y"]) - road_y < 5.0:
								tight.append("%.1f m under at %.0f, %.0f, road %s of kind %d, at %.0f of %.0f" % [float(q["y"]) - road_y, q["x"], q["z"], Vector3i(ci, cj, dir), d["kind"], q["at"], (n - 1) * 6.0])
							low = minf(low, float(q["y"]) - road_y)
				# Every place where the road comes to a line is one of them.
				var half := float(d["half_width"]) + 3.4
				for i in range(1, n - 1, 2):
					var x := pts[i * 2]
					var z := pts[i * 2 + 1]
					var g: Array = gap.call(x, z)
					if g[0] > half:
						continue
					var found := false
					for q: Dictionary in crosses:
						if absf(float(q["at"]) - i * 6.0) < 45.0:
							found = true
					var up := 0.0
					if not found:
						var path: RailPath = paths[g[1]]
						up = absf(path.pose(path.nearest(x, z), 1, 2.0, 0.0, 0.0).origin.y - y[i])
					if not found and up < 5.5:
						strays.append("%.0f, %.0f on %s" % [x, z, Vector3i(ci, cj, dir)])
						break
	check(lots_bad.is_empty(), "%d lots, none on a line: %s" % [lots, ", ".join(lots_bad.slice(0, 5))])
	check(strays.is_empty(), "%d roads, none gets across a line by accident: %d, %s" % [roads, strays.size(), "; ".join(strays.slice(0, 5))])
	levels += kinds[0]
	check(true, "%d level crossings, %d roads over a line and %d under one" % kinds)
	check(rough.is_empty(), "smooth over the rails: at worst %.3f, %s" % [worst, "; ".join(rough.slice(0, 5))])
	check(level.is_empty(), "%d bridges carry a motorway over a line, and none meets one level: %s" % [bridges, "; ".join(level.slice(0, 5))])
	check(low > 5.0, "where one goes over the other there is %.1f m between them: %s" % [low, "; ".join(tight.slice(0, 6))])
	check(angle > 35.0 and close > 25.0, "level crossings at %.0f degrees or more and %.0f m or more from the end of the road" % [angle, close])
	check(odd.is_empty(), "%d stations, each beside its track: %s" % [stations, "; ".join(odd.slice(0, 5))])
	check(no_road.is_empty(), "and beside the gate of its road: %s" % "; ".join(no_road.slice(0, 5)))


## The greatest change of slope along both wheel tracks of a road over a crossing, from one half metre to the next.
func _feel(d: Dictionary, q: Dictionary) -> float:
	var worst := 0.0
	for side: float in [-0.5, 0.5]:
		var ys := PackedFloat32Array()
		var s := float(q["at"]) - 40.0
		while s < float(q["at"]) + 40.0:
			var at := TownBuilder.road_at(d, s / 6.0)
			ys.append(float(at["y"]) + float(at["bank"]) * float(d["half_width"]) * side)
			s += 0.5
		for k in range(2, ys.size()):
			worst = maxf(worst, absf(ys[k] - 2.0 * ys[k - 1] + ys[k - 2]) / 0.5)
	return worst
