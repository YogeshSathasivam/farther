extends Node
## In several worlds: the limit that display, traffic and autodrive go by is the one on the signs, and nowhere among
## the houses of a place is it more than 50. Nor does a sign or a post of traffic lights stand in the way into a yard.
##   godot --headless --path . res://tests/limits_test.tscn [-- --reach=3 --verbose]

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _ready() -> void:
	var reach := int(Args.number("reach", 3.0))
	for s: int in [20261224, 1, 2, 7]:
		_world(s, reach)
	print("LIMITS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Metres along a road to the point nearest to a place, and how far off that is.
func _nearest(d: Dictionary, x: float, z: float) -> Vector2:
	var p: PackedFloat64Array = d["points"]
	var best := Vector2(0.0, 1.0e9)
	var gone := 0.0
	for i in range(1, p.size() / 2):
		var a := Vector2(p[i * 2 - 2] - x, p[i * 2 - 1] - z)
		var b := Vector2(p[i * 2] - x, p[i * 2 + 1] - z)
		var q := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, a, b)
		if q.length() < best.y:
			best = Vector2(gone + a.distance_to(q), q.length())
		gone += a.distance_to(b)
	return best


func _limit(d: Dictionary, metres: float) -> float:
	var n := (d["y"] as PackedFloat32Array).size()
	var long := float(d["length"])
	return RoadCursor.limit_at(d, clampf(metres / long, 0.0, 1.0) * (n - 1), metres, long)


func _world(s: int, reach: int) -> void:
	var gen := WorldGen.new()
	gen.set_seed(s)
	var streets := 0
	var fast := 0
	var signs := 0
	var wrong := 0
	var houses := 0
	var outside := 0
	var longest := 0.0
	var posts := 0
	var none := 0
	var gates := 0
	var blocked := 0
	for cj in range(-reach, reach + 1):
		for ci in range(-reach, reach + 1):
			var cell := gen.get_cell(ci, cj)
			for k: int in cell["roads"]:
				var d := gen.get_road(ci, cj, k)
				var long := float(d["length"])
				if d["in_town"]:
					streets += 1
					if _limit(d, 0.0) > 50.0 or _limit(d, long * 0.5) > 50.0 or _limit(d, long) > 50.0:
						fast += 1
					continue
				if int(d["kind"]) != 0:
					continue
				longest = maxf(longest, maxf(float(d["town_a"]), float(d["town_b"])) if float(d["town_a"]) < long else 0.0)
				for left: float in [1.0, -1.0]:
					var tiles := {}
					TownPlan._town_signs(gen, tiles, d, left)
					for t: Dictionary in tiles.values():
						for at: Array in t["signs"]:
							signs += 1
							# Whoever reads it comes from where its face looks, and it holds from there on.
							var spot := _nearest(d, at[0], at[2]).x
							var face: Vector3 = at[3]
							var ahead := _nearest(d, float(at[0]) - face.x * 20.0, float(at[2]) - face.z * 20.0).x
							if absf(_limit(d, ahead) - float(at[4])) > 0.1 or absf(ahead - spot) < 10.0:
								wrong += 1
								if Args.has("verbose"):
									print("      sign %s at %.0f, %.0f, but the limit after it is %.0f" % [at[4], at[0], at[2], _limit(d, ahead)])
			# Signs and posts, against every yard round about.
			var doors: Array = []
			for j in range(cj - 1, cj + 2):
				for i in range(ci - 1, ci + 2):
					doors.append_array(TownPlan.gates_of(gen.get_cell(i, j)))
			gates += TownPlan.gates_of(cell).size()
			for n: Dictionary in cell["nodes"]:
				if int(n["control"]) != 2:
					continue
				for arm: Array in n["arms"]:
					var key: Vector3i = arm[0]
					var post := Traffic.signal_post(gen.get_road(key.x, key.y, key.z), arm[1], float(n["radius"]), doors)
					posts += 1
					if post.is_empty():
						none += 1
						if Args.has("verbose"):
							print("      no room for the lights of road %s at %.0f, %.0f" % [key, float(n["x"]), float(n["z"])])
			var roads := {}
			for k: int in cell["roads"]:
				roads[Vector3i(ci, cj, k)] = gen.get_road(ci, cj, k)
			for t: Dictionary in TownPlan.sort_cell(gen, cell, roads, 1.0).values():
				for at: Array in t["signs"]:
					if TownPlan.in_gate(doors, at[0], at[2]):
						blocked += 1
						if Args.has("verbose"):
							print("      sign %s in a gate at %.0f, %.0f, facing %s: %s" % [at[4], at[0], at[2], at[3], doors.filter(func(g: Array) -> bool: return (g[0] as Vector2).distance_to(Vector2(at[0], at[2])) < 60.0)])
			# Every house, by the nearest road in this cell.
			for l: Dictionary in cell["lots"]:
				houses += 1
				var x := float(l["x"])
				var z := float(l["z"])
				var near := gen.nearest_road(x, z, 60.0)
				if not near.get("found", false):
					continue
				var key: Vector3i = near["key"] if near.has("key") else Vector3i(int(near["ci"]), int(near["cj"]), int(near["dir"]))
				var d := gen.get_road(key.x, key.y, key.z)
				if int(d["kind"]) != 0 and int(d["kind"]) != 1:
					continue
				var on := _nearest(d, x, z)
				if on.y < 25.0 and _limit(d, on.x) > 50.0:
					outside += 1
					if Args.has("verbose"):
						print("      house at %.0f, %.0f, road %s, %.0f of %.0f m, limit %.0f" % [x, z, key, on.x, float(d["length"]), _limit(d, on.x)])
	print("World %d: %d streets, %d signs, %d houses, the limit of a place reaches %.0f m out" % [s, streets, signs, houses, longest])
	check(streets > 50 and fast == 0, "no street allows more than 50 (%d do)" % fast)
	check(signs > 20 and wrong == 0, "after every sign the limit is the one on it (%d are not)" % wrong)
	print("  %d yards, %d posts of lights, %d left out" % [gates, posts, none])
	check(posts > 10 and none * 20 <= posts, "lights find a place beside the way into a yard (%d of %d do not)" % [none, posts])
	check(blocked == 0, "no sign stands in the way into a yard (%d do)" % blocked)
	check(outside == 0, "no house stands where more than 50 is allowed (%d do)" % outside)
