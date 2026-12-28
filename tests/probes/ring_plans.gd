extends Node
## Plans every way through the roundabouts near the middle of the world and tells which have none, or none that goes round.
##   tools/godot_run.sh 170 --headless res://tests/probes/ring_plans.tscn -- [--all] [--quit=900]


func _ready() -> void:
	var gen := WorldGen.new()
	gen.seed = 20261224
	RoadCursor.side = 1.0
	var body := TurnWay.body_of(VehicleSpecs.get_spec(Args.text("vehicle", "coupe")))
	var bad := 0
	var good := 0
	for ci in range(-3, 4):
		for cj in range(-3, 4):
			for node: Dictionary in gen.get_cell(ci, cj)["nodes"]:
				if int(node["control"]) != 3:
					continue
				var id: Vector3i = node["id"]
				var middle := Vector2(float(node["x"]), float(node["z"]))
				for a: Array in node["arms"]:
					for b: Array in node["arms"]:
						var from := gen.get_road(a[0].x, a[0].y, a[0].z)
						var to := gen.get_road(b[0].x, b[0].y, b[0].z)
						if a[0] == b[0] or not RoadCursor.may_enter(from, not bool(a[1])) or not RoadCursor.may_enter(to, bool(b[1])):
							continue
						var d := gen.plan_turn(a[0], not bool(a[1]), b[0], bool(b[1]), RoadCursor.lane_of(from), RoadCursor.lane_of(to), body, 1.0)
						var said := "no way at all"
						if not d.is_empty():
							var pts: PackedFloat64Array = d["points"]
							var least := INF
							var first := Vector2(pts[0], pts[1])
							var last := Vector2(pts[pts.size() - 2], pts[pts.size() - 1])
							for i in pts.size() / 2:
								least = minf(least, middle.distance_to(Vector2(pts[i * 2], pts[i * 2 + 1])))
							said = "%.0f m in, %.0f m out, mouths %.1f %.1f, room %.2f, least %.1f m from the middle, begins %.0f m and ends %.0f m from it, round %s" % [d["lead"], d["trail"], d["mouth_in"], d["mouth_out"], d["clear"], least, first.distance_to(middle), last.distance_to(middle), d["round"]]
							if least > float(node["ring"]) - 3.6 and float(d["clear"]) > -0.05:
								good += 1
								if not Args.has("all"):
									continue
							else:
								bad += 1
						else:
							bad += 1
						print("  (%.0f, %.0f) ring %.1f, node %s in cell %d %d, kinds %d>%d, %s > %s, lengths %.0f %.0f: %s" % [middle.x, middle.y, node["ring"], id, ci, cj, from["kind"], to["kind"], a[0], b[0], from["length"], to["length"], said])
	print("ways: %d good, %d bad" % [good, bad])
	get_tree().quit()
