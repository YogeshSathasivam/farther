extends Node
## Does the building kit make every kind of building, in every style and at every distance, inside its
## own lot, quickly, and the same each time?
##   godot --headless --path . res://tests/kit_test.tscn

const SIZES := { # use: smallest lot, usual lot
	"house": [Vector2(9, 16), Vector2(16, 26)], "semi": [Vector2(7, 16), Vector2(10, 24)], "terrace": [Vector2(5, 12), Vector2(6.5, 20)],
	"farmhouse": [Vector2(18, 16), Vector2(26, 24)], "flats": [Vector2(16, 15), Vector2(26, 24)], "shop": [Vector2(5.5, 11), Vector2(9, 16)],
	"office": [Vector2(14, 14), Vector2(26, 24)], "tower": [Vector2(24, 24), Vector2(36, 36)], "school": [Vector2(42, 36), Vector2(90, 70)],
	"church": [Vector2(20, 32), Vector2(34, 48)], "hospital": [Vector2(50, 40), Vector2(90, 66)], "station": [Vector2(40, 26), Vector2(70, 34)],
	"hotel": [Vector2(18, 16), Vector2(28, 24)], "hall": [Vector2(26, 24), Vector2(40, 32)], "stadium": [Vector2(100, 80), Vector2(170, 140)],
	"factory": [Vector2(40, 34), Vector2(80, 56)], "warehouse": [Vector2(28, 26), Vector2(50, 40)], "barn": [Vector2(14, 12), Vector2(24, 18)],
	"park": [Vector2(30, 24), Vector2(80, 60)], "square": [Vector2(24, 20), Vector2(50, 40)], "car_park": [Vector2(40, 30), Vector2(110, 60)],
	"fuel": [Vector2(32, 25), Vector2(40, 30)], "bus_stop": [Vector2(14, 2.5), Vector2(16, 3)], "bus_depot": [Vector2(60, 50), Vector2(90, 74)],
	"taxi_rank": [Vector2(14, 2.5), Vector2(18, 3)], "depot": [Vector2(74, 70), Vector2(100, 86)], "parking": [Vector2(20, 18), Vector2(40, 30)],
	"cafe": [Vector2(10, 12), Vector2(16, 18)], "services": [Vector2(50, 40), Vector2(70, 50)],
	"lodge": [Vector2(9, 7), Vector2(12, 8)], "pits": [Vector2(30, 9), Vector2(66, 10)], "shed": [Vector2(8, 7), Vector2(9, 8)],
	"platforms": [Vector2(252, 108), Vector2(252, 108)],
}
const MOST := [24000, 4500, 900] # triangles one building may have at each distance
const OVER := [2.0, 2.0, 2.0] # how far eaves, balconies and awnings may stand out over the lot's edge, metres

var failures := 0
var finished := false


func _ready() -> void:
	_run.call_deferred()
	_end.call_deferred() # comes even if a script error breaks off the test


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	var kit := BuildingKit.new()
	var names := kit.use_names()
	var missing: Array = []
	for name in names:
		if not SIZES.has(name):
			missing.append(name)
	check(missing.is_empty(), "every use has a size to be tried at %s" % [missing])
	var changing := {}
	for name in names:
		if not SIZES.has(name):
			continue
		var use := names.find(name)
		var worst := [0, 0, 0]
		var out := 0.0
		var empty: Array = []
		var broken: Array = []
		var slowest := 0
		for size: Vector2 in SIZES[name]:
			for style in 6:
				for seed_value: int in [3, 40, 77]:
					var lot := {"w": size.x, "d": size.y, "use": use, "seed": seed_value + style, "left": seed_value == 40, "right": seed_value == 77, "district": [3, 4, 2, 5, 7, 3][(style + seed_value) % 6]}
					var dice := []
					for lod in 3:
						var t := Time.get_ticks_usec()
						var r := kit.build(lot, style, lod)
						var took := Time.get_ticks_usec() - t
						for again in 3: # the same work every time: if once is much slower, another program was in the way
							if took < 40000:
								break
							t = Time.get_ticks_usec()
							kit.build(lot, style, lod)
							took = mini(took, Time.get_ticks_usec() - t)
						slowest = maxi(slowest, took)
						worst[lod] = maxi(worst[lod], int(r["tris"]))
						dice.append(r["dice"])
						if r["solid"] == null and not (lod == 2 and name in ["bus_stop", "taxi_rank"]):
							empty.append([style, lod])
						for part: String in ["solid", "loose", "cut", "glass"]:
							if r[part] == null:
								continue
							var box := (r[part] as ArrayMesh).get_aabb()
							if not box.is_finite():
								broken.append([part, style, lod])
								continue
							out = maxf(out, maxf(-box.position.x, box.end.x) - size.x * 0.5)
							out = maxf(out, maxf(-box.position.z, box.end.z) - size.y * 0.5)
						if lod == 0:
							var again := kit.build(lot, style, lod)
							if not _same(r, again):
								broken.append(["differs", style])
							var b: PackedFloat32Array = r["boxes"]
							for i in range(0, b.size(), 7):
								if b[i + 4] <= 0.0 or b[i + 5] <= 0.0 or b[i + 6] <= 0.0:
									broken.append(["box", style, i / 7])
									break
					for lod in 2:
						if dice[lod] != dice[lod + 1] and not String(changing.get(name, "")).contains("%d%s" % [style, "a" if lod == 0 else "b"]):
							changing[name] = str(changing.get(name, "")) + "%d%s " % [style, "a" if lod == 0 else "b"]
		var good: bool = empty.is_empty() and broken.is_empty() and out < float(OVER[0]) and worst[0] < int(MOST[0]) and worst[1] < int(MOST[1]) and worst[2] < int(MOST[2]) and slowest < 40000
		check(good, "%-10s at most %d, %d and %d triangles, %.1f ms, %.2f m over the edge %s %s" % [name, worst[0], worst[1], worst[2], slowest / 1000.0, out, "empty: %s" % [empty.slice(0, 4)] if not empty.is_empty() else "", "wrong: %s" % [broken.slice(0, 4)] if not broken.is_empty() else ""])
	check(changing.is_empty(), "buildings are the same ones at every distance %s" % [changing])
	finished = true


func _end() -> void:
	check(finished, "the test ran to its end")
	print("%s" % ["PASSED" if failures == 0 else "FAILED (%d)" % failures])
	get_tree().quit(0 if failures == 0 else 1)


func _same(a: Dictionary, b: Dictionary) -> bool:
	if a["boxes"] != b["boxes"] or a["props"] != b["props"] or a["doors"] != b["doors"] or a["benches"] != b["benches"] or a["trees"] != b["trees"]:
		return false
	var ma: ArrayMesh = a["solid"]
	var mb: ArrayMesh = b["solid"]
	if (ma == null) != (mb == null):
		return false
	return ma == null or ma.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == mb.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
