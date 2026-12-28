extends SceneTree
## Figures about the railways of a few worlds: how many lines, stations and bridges, how sharp the bends and
## how steep the climbs, and how far the usual starts are from a line. --picture=path also draws a map.
##   godot --headless --path . -s tests/probes/rail_probe.gd [-- --seeds=20261224+7+99 --reach=30000 --picture=/tmp/rail]

const CELL := 3000.0


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var reach := float(args.get("reach", "30000"))
	for text: String in String(args.get("seeds", "20261224+7+99+1234")).split("+"):
		_world(int(text), reach, String(args.get("picture", "")))
	quit()


func _world(world_seed: int, reach: float, picture: String) -> void:
	var gen := WorldGen.new()
	gen.set_seed(world_seed)
	var keys := {}
	var t0 := Time.get_ticks_usec()
	for key: Vector3i in gen.get_rails_near(-reach, -reach, reach, reach):
		keys[key] = true
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var length := 0.0
	var bridge := 0
	var tunnel := 0
	var points := 0
	var stations := {}
	var sharp := PackedFloat32Array()
	var steepest := 0.0
	var kick := 0.0
	var lengths := PackedFloat32Array()
	var ends := 0
	var loops := 0
	var types := [0, 0, 0, 0]
	var rails := []
	for key: Vector3i in keys:
		var r := gen.get_rail(key.x, key.y, key.z)
		rails.append(r)
		var pts: PackedFloat64Array = r["points"]
		var ys: PackedFloat32Array = r["y"]
		var n := ys.size()
		lengths.append(float(r["to"]) - float(r["from"]))
		length += lengths[-1]
		ends += int(r["ends_a"]) + int(r["ends_b"])
		var least := INF
		var worst := 0.0
		for i in n:
			bridge += (r["bridge"] as PackedByteArray)[i]
			tunnel += (r["tunnel"] as PackedByteArray)[i]
			points += 1
			if i > 0:
				worst = maxf(worst, absf(ys[i] - ys[i - 1]) / 6.0)
			if i > 5 and i < n - 5:
				var a := Vector2(pts[i * 2] - pts[i * 2 - 10], pts[i * 2 + 1] - pts[i * 2 - 9])
				var b := Vector2(pts[i * 2 + 10] - pts[i * 2], pts[i * 2 + 11] - pts[i * 2 + 1])
				least = minf(least, 30.0 / maxf(absf(a.angle_to(b)), 1e-6))
				kick = maxf(kick, absf(ys[i + 5] - 2.0 * ys[i] + ys[i - 5]) / 900.0)
		sharp.append(least)
		if _loops(pts):
			loops += 1
			print("        %s crosses itself" % key)
		steepest = maxf(steepest, worst)
		if worst > 0.02:
			var stops := ""
			for c: Dictionary in r["calls"]:
				stops += "%.0f m along at %.0f m%s, " % [c["s"], c["y"], " (station)" if c["station"] else ""]
			print("        %s climbs %.1f %%: stops %s" % [key, worst * 100.0, stops])
		for c: Dictionary in r["calls"]:
			if c["station"]:
				if not stations.has(c["cell"]):
					types[c["type"]] += 1
				stations[c["cell"]] = c
	sharp.sort()
	lengths.sort()
	print("World %d: %d lengths, %.0f km in %.0f x %.0f km, %.0f ms (%.1f each), %d ends" % [world_seed, keys.size(), length / 1000.0, reach / 500.0, reach / 500.0, ms, ms / maxf(keys.size(), 1), ends], ", %d cross themselves" % loops)
	if keys.is_empty():
		return
	print("    lengths %.1f to %.1f km, middle %.1f; sharpest bend of each: least %.0f m, a tenth below %.0f, middle %.0f" % [lengths[0] / 1000.0, lengths[-1] / 1000.0, lengths[lengths.size() / 2] / 1000.0, sharp[0], sharp[sharp.size() / 10], sharp[sharp.size() / 2]])
	print("    steepest %.2f %%, tightest crest or dip %.0f m; on bridges %.1f %%, in tunnels %.1f %%" % [steepest * 100.0, 1.0 / maxf(kick, 1e-9), 100.0 * bridge / points, 100.0 * tunnel / points])
	var places := [0, 0, 0, 0]
	var served := [0, 0, 0, 0]
	var c0 := int(reach / CELL)
	for j in range(-c0, c0):
		for i in range(-c0, c0):
			var p := gen.get_place(i, j)
			if not p.is_empty():
				places[p["type"]] += 1
				served[p["type"]] += int(stations.has(Vector2i(i, j)))
	print("    with a station: %d of %d villages, %d of %d towns, %d of %d cities" % [served[1], places[1], served[2], places[2], served[3], places[3]])
	var far := []
	for start in range(-1, 9):
		var s := gen.find_spawn(0.0, 0.0, start)
		if s.is_empty():
			continue
		var line := gen.road_line(s["ci"], s["cj"], s["dir"])
		var mid := line.size() / 4 * 2
		var at := Vector2(line[mid], line[mid + 1])
		var best := INF
		for key: Vector3i in gen.get_rails_near(at.x - 9000.0, at.y - 9000.0, at.x + 9000.0, at.y + 9000.0):
			var pts: PackedFloat64Array = gen.get_rail(key.x, key.y, key.z)["points"]
			for i in range(0, pts.size(), 10):
				best = minf(best, at.distance_to(Vector2(pts[i], pts[i + 1])))
		far.append("%d: %.1f" % [start, best / 1000.0])
	print("    km from each kind of start to a line: ", ", ".join(PackedStringArray(far)))
	if picture != "":
		_draw(gen, rails, reach, "%s_%d.png" % [picture, world_seed])


func _loops(pts: PackedFloat64Array) -> bool:
	var p := PackedVector2Array()
	for i in range(0, pts.size(), 20):
		p.append(Vector2(pts[i], pts[i + 1]))
	for i in p.size():
		for k in range(i + 14, p.size()):
			if p[i].distance_to(p[k]) < 60.0:
				return true
	return false


func _draw(gen: WorldGen, rails: Array, reach: float, path: String) -> void:
	var n := 1500
	var scale := n / (reach * 2.0)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var wx := x / scale - reach
			var wz := y / scale - reach
			if x % 5 == 0 and y % 5 == 0:
				var b := gen.biome_at(wx, wz)
				var h := gen.base_height(wx, wz)
				var c := Color(0.25, 0.4, 0.75) if h < 0.0 or not is_nan(gen.water_level_at(wx, wz)) else Color(0.85, 0.88, 0.8).lerp(Color(0.6, 0.5, 0.4), clampf(b[2], 0.0, 1.0)).lerp(Color.WHITE, clampf(h / 900.0, 0.0, 0.8))
				img.fill_rect(Rect2i(x, y, 5, 5), c)
	var plot := func(wx: float, wz: float, size: int, c: Color) -> void:
		img.fill_rect(Rect2i(int((wx + reach) * scale) - size / 2, int((wz + reach) * scale) - size / 2, size, size), c)
	var c0 := int(reach / CELL)
	for j in range(-c0, c0):
		for i in range(-c0, c0):
			for dir in 4:
				var line := gen.road_line(i, j, dir)
				for k in range(0, line.size(), 4):
					plot.call(line[k], line[k + 1], 1, Color(0.55, 0.45, 0.35))
			var p := gen.get_place(i, j)
			if not p.is_empty():
				plot.call(float(p["x"]), float(p["z"]), [0, 5, 10, 18][p["type"]], Color(0.5, 0.5, 0.55))
	for r: Dictionary in rails:
		var pts: PackedFloat64Array = r["points"]
		for i in pts.size() / 2:
			plot.call(pts[i * 2], pts[i * 2 + 1], 3, Color.RED if r["tunnel"][i] else (Color.PURPLE if r["bridge"][i] else Color.BLACK))
		for c: Dictionary in r["calls"]:
			plot.call(float(c["x"]), float(c["z"]), 7, Color.GREEN if c["station"] else Color.ORANGE)
	img.save_png(path)
