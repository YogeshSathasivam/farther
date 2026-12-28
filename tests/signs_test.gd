extends SceneTree
## Does the sign on a hospital, station, depot, café or filling station say what the map calls the place? Builds the
## places round the nearest towns as the game does, reads the number of each sign from the mesh, and compares the names
## of the map with the words that tools/art/build_signs.py draws.
##   godot --headless --path . -s tests/signs_test.gd [-- --seed=7]

var failures := 0
var ended := false


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	var words := _words()
	check(words.size() == 124, "%d signs are drawn" % words.size())
	for first: int in Places.SIGNS:
		var names: Array = Places.SIGNS[first]
		var wrong: Array = []
		for i in names.size():
			if first + i >= words.size() or words[first + i].to_lower() != String(names[i]).to_lower():
				wrong.append(names[i])
		check(wrong.is_empty(), "signs %d to %d read as on the map %s" % [first, first + 3, wrong])
	for name: String in Places.SIGNS[88]:
		check(name in Places.HAULIERS, "%s is one of the hauliers" % name)
	var gen := WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20261224.0)))
	var places := Places.new(gen)
	var seen := {}
	var astray: Array = []
	var kit := BuildingKit.new()
	for p: Dictionary in places.places_near(0.0, 0.0, 12000.0).slice(0, 40):
		var cell := places.cell(Vector2i(floori(float(p["x"]) / Places.CELL), floori(float(p["z"]) / Places.CELL)))
		for f: Dictionary in cell["facilities"]:
			var kind := String(f["kind"])
			var first: int = {"hospital": 68, "station": 72, "depot": 88, "fuel": 92, "services": 96, "bus_depot": 100, "cafe": 0}.get(kind, -1)
			if first < 0 or int(seen.get(kind, 0)) >= 12:
				continue
			seen[kind] = int(seen.get(kind, 0)) + 1
			var lot := {"w": float(f["w"]), "d": float(f["d"]), "use": TownPlan.number_of(TownPlan.NAMES[int(f["use"])]), "seed": absi(int(f["seed"])), "district": int(f["district"])}
			var on_it := _signs(kit.build(lot, 0, 0))
			var wanted := -1
			for group: int in [first, 28] if kind == "cafe" else [first]:
				for i in 4:
					if String(f["name"]).trim_suffix(" Fuel") == Places.SIGNS[group][i]:
						wanted = group + i
			var others: Array = on_it.filter(func(n: int) -> bool: return n != wanted and ((n >= 64 and n < 116) or kind == "cafe") and kind != "services")
			if not wanted in on_it or not others.is_empty():
				astray.append("%s \"%s\" has signs %s" % [kind, f["name"], on_it])
	check(seen.size() >= 6, "places built: %s" % seen)
	check(astray.is_empty(), "each bears the name it has on the map %s" % [astray.slice(0, 4)])
	ended = true
	print("SIGNS TEST PASSED" if failures == 0 else "SIGNS TEST FAILED (%d)" % failures)
	quit(0 if failures == 0 else 1)


## The big letters of every sign, in order.
func _words() -> PackedStringArray:
	var out := PackedStringArray()
	var text := FileAccess.get_file_as_string("res://tools/art/build_signs.py")
	text = text.get_slice("SHOPS = [", 1).get_slice("PRICES = ", 0)
	var find := RegEx.create_from_string("\\(\"([^\"]*)\", \"[^\"]*\", \"#")
	for m in find.search_all(text):
		out.append(m.get_string(1))
	return out


## The numbers of all signs on a building, from what its corners carry: layer, manner, a number and the dice.
func _signs(built: Dictionary) -> Array:
	var out: Array = []
	for part: String in built:
		if not built[part] is ArrayMesh:
			continue
		var mesh: ArrayMesh = built[part]
		for s in mesh.get_surface_count():
			var marks: Variant = mesh.surface_get_arrays(s)[Mesh.ARRAY_CUSTOM0]
			if not marks is PackedByteArray:
				continue
			for i in range(0, (marks as PackedByteArray).size(), 4):
				if marks[i + 1] == 4 and not int(marks[i + 2]) in out:
					out.append(int(marks[i + 2]))
	return out


## Only reached if a script error broke off the test above.
func _process(_dt: float) -> bool:
	if not ended:
		print("SIGNS TEST FAILED: it did not come to its end")
		quit(1)
	return true
