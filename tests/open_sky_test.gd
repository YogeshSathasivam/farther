extends SceneTree
## Is a place under the open sky never taken for a tunnel? That takes the light of the sky away, silences the rain and
## turns the map to its night colours. Asks at every street, junction and lot of some settlements, and along the open
## roads between them, where only what lies between two portals may count.
##   godot --headless --path . -s tests/open_sky_test.gd [-- --seed=7]

var failures := 0
var ended := false


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	var seeds: Array = [int(Args.number("seed", 0.0))] if Args.has("seed") else [20261224, 7, 90210]
	var under := 0
	var last := Vector2.ZERO
	for s: int in seeds:
		var gen := WorldGen.new()
		gen.set_seed(s)
		var places := Places.new(gen)
		var asked := 0
		var bad: Array = []
		var done := {}
		for p: Dictionary in places.places_near(0.0, 0.0, 12000.0):
			var cell := Vector2i(floori(float(p["x"]) / Places.CELL), floori(float(p["z"]) / Places.CELL))
			if done.has(cell) or done.size() >= 8:
				continue
			done[cell] = true
			var d := places.cell(cell)
			var spots := PackedVector2Array()
			for n: Dictionary in d["nodes"]:
				spots.append(Vector2(float(n["x"]), float(n["z"])))
			for lot: Dictionary in (d["lots"] as Array) + (d["facilities"] as Array):
				spots.append(Vector2(float(lot["x"]), float(lot["z"])))
			for number: int in d["roads"]:
				var r := gen.get_road(cell.x, cell.y, number)
				if not r.get("exists", false):
					continue
				var pts: PackedFloat64Array = r["points"]
				var bored: PackedByteArray = r["tunnel"]
				for i in range(0, bored.size(), 3):
					var at := Vector2(pts[i * 2], pts[i * 2 + 1])
					if bored[i] == 0:
						spots.append(at)
					elif gen.surface_at(at.x, at.y)[10] >= 0.0:
						under += 1
						last = at
			for at in spots:
				asked += 1
				if gen.surface_at(at.x, at.y)[10] >= 0.0:
					bad.append(at.round())
		check(asked > 1000, "seed %d: %d places asked in %d cells" % [s, asked, done.size()])
		check(bad.is_empty(), "seed %d: none of them is in a tunnel%s" % [s, "" if bad.is_empty() else ", but %d are, as at %s" % [bad.size(), bad.slice(0, 4)]])
	print("    and %d places in real tunnels were known as such, the last at %.0f, %.0f" % [under, last.x, last.y])
	ended = true
	print("OPEN SKY TEST PASSED" if failures == 0 else "OPEN SKY TEST FAILED (%d)" % failures)
	quit(0 if failures == 0 else 1)


## Only reached if a script error broke off the test above.
func _process(_dt: float) -> bool:
	if not ended:
		print("OPEN SKY TEST FAILED: it did not come to its end")
		quit(1)
	return true
