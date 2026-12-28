extends SceneTree
## Writes down where every lot, street and road of a few worlds lies, one line for each, so that two builds or two
## settings can be held against each other line by line.
##   godot --headless --path . -s tests/probes/rail_same.gd -- --out=/some/where.txt [--reach=5]


func _init() -> void:
	var reach := int(Args.number("reach", 5))
	var file := FileAccess.open(Args.text("out", "user://same.txt"), FileAccess.WRITE)
	for world_seed: int in [20261224, 7, 99, 1234]:
		var gen := WorldGen.new()
		gen.set_seed(world_seed)
		for cj in range(-reach, reach + 1):
			for ci in range(-reach, reach + 1):
				var c := gen.get_cell(ci, cj)
				var at := "%d %d,%d" % [world_seed, ci, cj]
				for group: String in ["lots", "facilities"]:
					for l: Dictionary in c.get(group, []):
						file.store_line("%s lot use %d at %.2f %.2f yaw %.3f size %.2f x %.2f|%.2f" % [at, l["use"], l["x"], l["z"], l["yaw"], l["w"], l["d"], l["y"]])
				for dir: int in c.get("roads", []):
					var r := gen.get_road(ci, cj, dir)
					var pts: PackedFloat64Array = r["points"]
					var flat := PackedFloat64Array()
					for p in pts:
						flat.append(snappedf(p, 0.01))
					var high := PackedFloat64Array()
					for y: float in r["y"]:
						high.append(snappedf(y, 0.01))
					file.store_line("%s road %d class %d points %d line %d|%d rails %d" % [at, dir, r["cls"], high.size(), hash(flat), hash(high), (r.get("rail_crosses", []) as Array).size()])
	file.close()
	quit()
