extends Node
## The spot for the album's picture: over many places in several worlds, how much of each can be seen from it,
## against the fixed spot beside the gate.
##   godot --headless res://tests/album_view_test.tscn

func _ready() -> void:
	var count := 0
	var before := 0.0
	var after := 0.0
	var poor := 0
	var worse := 0
	var slowest := 0
	var kinds := {}
	for sd: int in [7, 11, 20261224]:
		var g := WorldGen.new()
		g.seed = sd
		for cj in range(-5, 6):
			for ci in range(-5, 6):
				for dir in 4:
					if not g.has_road(ci, cj, dir):
						continue
					for one: Dictionary in g.get_spots(ci, cj, dir):
						var kind := int(one["kind"])
						if int(kinds.get(kind, 0)) >= 12:
							continue
						kinds[kind] = int(kinds.get(kind, 0)) + 1
						var s := one.duplicate()
						s["gate_x"] = float(s["x"]) + float(s["vx"]) * float(s["road_v"])
						s["gate_z"] = float(s["z"]) + float(s["vz"]) * float(s["road_v"])
						var hubs: Array = []
						if kind == Sights.WIND: # about where they stand
							for k in 6:
								var p := Vector2(float(s["x"]), float(s["z"])) + Vector2(float(s["ux"]), float(s["uz"])) * (k - 2.5) * 270.0 + Vector2(float(s["vx"]), float(s["vz"])) * (95.0 if k == 2 else 200.0)
								hubs.append(Vector3(p.x, g.height(p.x, p.y) + 79.0, p.y))
						var wood := AlbumView.trees(g, Vector2(float(s["x"]), float(s["z"])), 190.0)
						var old := AlbumView.by_gate(g, s, hubs)
						var was := AlbumView.seen(g, wood, old[0], AlbumView.points(s, hubs, old[0], old[1]))
						var t := Time.get_ticks_msec()
						var best := AlbumView.find(g, s, hubs)
						slowest = maxi(slowest, Time.get_ticks_msec() - t)
						var now := 0.0 if best.is_empty() else AlbumView.seen(g, wood, best[0][0], AlbumView.points(s, hubs, best[0][0], best[0][1]))
						count += 1
						before += was
						after += now
						if now < 0.75:
							poor += 1
							print("  poor: world %d %s at (%.0f, %.0f): %.2f, was %.2f" % [sd, Sights.KINDS[kind], s["x"], s["z"], now, was])
						if now < was - 0.13:
							worse += 1
	print("%d places of %d kinds: %.0f %% of the place in sight, from beside the gate it was %.0f %%; poor %d, worse %d; slowest search %d ms" % [count, kinds.size(), 100.0 * after / maxi(count, 1), 100.0 * before / maxi(count, 1), poor, worse, slowest])
	var ok := count > 40 and after / maxi(count, 1) > 0.9 and poor <= count / 12 and worse == 0
	print("ALBUM VIEW TEST PASSED" if ok else "ALBUM VIEW TEST FAILED")
	get_tree().quit(0 if ok else 1)
