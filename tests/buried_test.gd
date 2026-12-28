extends SceneTree
## No road may lie under the ground. The land is measured the way it is drawn, as flat pieces two
## metres wide, against the middle and both sides of every road. Only tunnels are left out.
##   godot --headless --path . --script res://tests/buried_test.gd

const WORLDS := [42, 7, 20261224, 1]
const CORNERS := [Vector2i(3, -9), Vector2i(-9, -9), Vector2i(-2, -2), Vector2i(-7, 4)]


func _init() -> void:
	var failed := false
	for sd: int in Array(Args.text("seeds").split(",")).map(func(t: String) -> int: return int(t)) if Args.has("seeds") else WORLDS:
		var g := WorldGen.new()
		g.seed = sd
		var spots := 0
		var bad := 0
		var worst := 0.0
		var where := ""
		for c: Vector2i in CORNERS:
			for cj in range(c.y, c.y + 4):
				for ci in range(c.x, c.x + 5):
					for dir: int in g.get_cell(ci, cj)["roads"]:
						var r := g.get_road(ci, cj, dir)
						var p: PackedFloat64Array = r["points"]
						var y: PackedFloat32Array = r["y"]
						var tunnel: PackedByteArray = r["tunnel"]
						for i in range(1, y.size() - 1):
							if tunnel[i] + tunnel[i - 1] + tunnel[i + 1] > 0:
								continue
							var along := Vector2(p[i * 2 + 2] - p[i * 2 - 2], p[i * 2 + 3] - p[i * 2 - 1]).normalized()
							for side: float in [-0.8, 0.0, 0.8]:
								var off := side * float(r["half_width"])
								var x := p[i * 2] - along.y * off
								var z := p[i * 2 + 1] + along.x * off
								var over := _drawn(g, x, z) - (y[i] + float(r["bank"][i]) * off)
								spots += 1
								if over > 0.05:
									bad += 1
									if over > worst:
										worst = over
										where = "%.0f, %.0f (road %d,%d,%d point %d)" % [x, z, ci, cj, dir, i]
		print("%s  world %d: %d spots on roads, %d under the ground%s" % ["ok  " if bad == 0 else "FAIL", sd, spots, bad, "" if bad == 0 else ", by up to %.2f m at %s" % [worst, where]])
		failed = failed or bad > 0
	print("BURIED ROADS TEST ", "FAILED" if failed else "PASSED")
	quit(1 if failed else 0)


static func _drawn(g: WorldGen, x: float, z: float) -> float:
	var gx := floorf(x / 2.0) * 2.0
	var gz := floorf(z / 2.0) * 2.0
	var a := lerpf(g.height(gx, gz), g.height(gx + 2.0, gz), (x - gx) / 2.0)
	return lerpf(a, lerpf(g.height(gx, gz + 2.0), g.height(gx + 2.0, gz + 2.0), (x - gx) / 2.0), (z - gz) / 2.0)
