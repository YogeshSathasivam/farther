extends Node
## A drive that is asked for in the hills begins in the hills, in the forest under trees, and so on, in many worlds.
##   godot --headless --path . res://tests/starts_test.tscn


func _ready() -> void:
	var failures := 0
	for want in 6:
		var before := 0
		var right := 0
		var others := ""
		var worst := 0.0
		var seeds := [20261224, 7, 99, 12345, 555, 31337, 4242, 808]
		for s: int in seeds:
			var g := WorldGen.new()
			g.set_seed(s)
			var spot := g.find_spawn(0.0, 0.0, want)
			var pts: PackedFloat64Array = g.get_road(int(spot["ci"]), int(spot["cj"]), int(spot["dir"]))["points"]
			var i := int(pts.size() / 2 * 0.45)
			before += int(World.country(g, pts[i * 2], pts[i * 2 + 1]) == World.BIOME_NAMES[want])
			var t := Time.get_ticks_usec()
			var k := World.stretch_of(g, pts, i, want)
			worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
			var name := World.country(g, pts[k * 2], pts[k * 2 + 1])
			if name == World.BIOME_NAMES[want]:
				right += 1
			else:
				others += "  %d: %s" % [s, name]
		var ok := right >= seeds.size() - 1
		failures += int(not ok)
		print("  %s  %-10s %d of %d worlds (%d in the middle of the road), %.1f ms%s" % ["ok  " if ok else "FAIL", World.BIOME_NAMES[want], right, seeds.size(), before, worst, others])
	var by_sea := 0
	var slowest := 0.0
	var away := ""
	for s: int in [20261224, 7, 99, 12345, 555, 31337, 4242, 808]:
		var g := WorldGen.new()
		g.set_seed(s)
		var t := Time.get_ticks_msec()
		var shore := World.shore_of(g, 0.0, 0.0)
		slowest = maxf(slowest, Time.get_ticks_msec() - t)
		away += " %d" % int(shore.get("away", 0))
		by_sea += int(not shore.is_empty())
	failures += int(by_sea < 7)
	print("  %s  a start at the coast is by the sea in %d of 8 worlds, metres:%s, at most %.0f ms" % ["ok  " if by_sea >= 7 else "FAIL", by_sea, away, slowest])
	print("STARTS TEST %s" % ("PASSED" if failures == 0 else "FAILED"))
	get_tree().quit(mini(failures, 1))
