extends SceneTree
## The same number has to give the same world on every kind of computer. What is written down here was counted on a Mac
## with Apple silicon. If Windows counts something else, its compiler does something in another order: most likely two
## dice are rolled in one call, and compilers differ in which they roll first. Or it rounds differently, see SConstruct.
##   godot --headless --path . -s tests/one_world_test.gd [-- --write]

const NOTED := "res://tests/one_world.json"


func _init() -> void:
	var now := {}
	for number: int in [20261224, 7, 42]:
		var gen := WorldGen.new()
		gen.set_seed(number)
		for cj in range(-2, 3):
			for ci in range(-2, 3):
				var cell: Dictionary = gen.get_cell(ci, cj)
				var middle := Vector2.ZERO # rounding differs a little between chips, so positions may be off by some centimetres
				for n: Dictionary in cell["nodes"]:
					middle += Vector2(float(n["x"]) - ci * 3000.0, float(n["z"]) - cj * 3000.0) / cell["nodes"].size()
				var length := 0.0
				for k: int in cell["roads"]:
					length += float(gen.get_road(ci, cj, k)["length"])
				var counts := []
				for part: String in cell:
					if cell[part] is Array:
						counts.append([part, cell[part].size()])
				counts.sort()
				now["%d: %d, %d" % [number, ci, cj]] = {"counts": counts, "x": middle.x, "z": middle.y, "roads": cell["roads"].size(), "length": length}
	if "--write" in OS.get_cmdline_user_args():
		var f := FileAccess.open(NOTED, FileAccess.WRITE)
		f.store_string(JSON.stringify(now, "\t") + "\n")
		print("PASSED: written")
		quit()
		return
	var noted: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(NOTED))
	var other := PackedStringArray()
	for key: String in noted:
		var a: Dictionary = noted[key]
		var b: Dictionary = now.get(key, {})
		if b.is_empty() or str(a["counts"]) != str(JSON.parse_string(JSON.stringify(b["counts"]))) or int(a["roads"]) != int(b["roads"]) or absf(a["x"] - b["x"]) > 0.5 or absf(a["z"] - b["z"]) > 0.5 or absf(a["length"] - b["length"]) > 5.0:
			other.append("%s: here %s, not %s" % [key, b, a])
	for one in other:
		print("  FAIL  ", one)
	print("%d of %d pieces of land are as they were written down" % [noted.size() - other.size(), noted.size()])
	print("ONE WORLD TEST %s" % ("PASSED" if other.is_empty() else "FAILED"))
	quit(0 if other.is_empty() else 1)
