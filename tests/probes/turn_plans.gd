extends Node
## Plans the way through every junction of some places, for four sizes of vehicle, and says how much room is left.
## Draws the tightest ones into a folder.
##   tools/godot_run.sh 100 --headless res://tests/probes/turn_plans.tscn -- --quit=9 [--out=/tmp/turns] [--places=6] [--at=-970_4951 only the junction there]

var bodies := {} # sizes of a coupe, the truck, the bus, and the lorry with a box trailer
var gen: WorldGen
var worst: Array = []


func _ready() -> void:
	for k: String in {"car": "coupe", "van": "truck", "bus": "bus"}:
		bodies[k] = TurnWay.body_of(VehicleSpecs.SPECS[{"car": "coupe", "van": "truck", "bus": "bus"}[k]])
	var plan := TrailerSpecs.get_spec("box")
	var bogie := float(TrailerSpecs.sim_config(plan, 0.0)["bogie"])
	bodies["rig"] = TurnWay.body_of(VehicleSpecs.SPECS["lorry"], bogie - (plan["pin"] as Vector3).z, maxf(float(plan["length"]) * 0.5 - bogie, 0.3), float(plan["width"]))
	print(bodies)
	gen = WorldGen.new()
	gen.set_seed(20261224)
	var most := int(Args.number("places", 9.0))
	var left := {1: most / 3, 2: most / 3, 3: most / 3}
	var all := {}
	for ring in 6:
		for ci in range(-ring, ring + 1):
			for cj in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring:
					continue
				var type := int(gen.get_place(ci, cj).get("type", 0))
				if left.get(type, 0) > 0:
					left[type] -= 1
					_place(ci, cj, type, all)
	for k: String in all:
		var rows: Array = all[k]
		rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var tight := rows.map(func(r: Array) -> float: return r[1])
		tight.sort()
		var ms := 0.0
		for r: Array in rows:
			ms += r[2]
		print("%-18s %4d ways: least room 1%%: %.2f, 5%%: %.2f, 25%%: %.2f, half: %.2f m; under 0 m: %d; least radius 5%%: %.1f, half: %.1f m; %.1f ms each" % [k, rows.size(), rows[rows.size() / 100][0], rows[rows.size() / 20][0], rows[rows.size() / 4][0], rows[rows.size() / 2][0], rows.filter(func(r: Array) -> bool: return r[0] < 0.0).size(), 1.0 / tight[int(tight.size() * 0.95)], 1.0 / tight[tight.size() / 2], ms / rows.size()])
	worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var said := {}
	for w: Array in worst:
		said[w[1]] = int(said.get(w[1], 0)) + 1
		if said[w[1]] <= int(Args.number("draw", 4.0)):
			print("  %s %.2f m" % [w[1], w[0]], " ", w[2])
			if Args.has("out"):
				_draw(w, "%s/%s_%d.png" % [Args.text("out"), w[1].replace(" ", "_"), said[w[1]]])
	get_tree().quit()


static func lane(d: Dictionary, i: int) -> float:
	if int(d["cls"]) == 2:
		return float(d["half_width"]) * 0.46
	var n := int(d["lanes"])
	i = n - 1 if i < 0 else mini(i, n - 1)
	if d["one_way"]:
		return float(d["lane_width"]) * (i + 0.5 - n * 0.5)
	return float(d["median"]) * 0.5 + float(d["lane_width"]) * (i + 0.5)


func _place(ci: int, cj: int, type: int, all: Dictionary) -> void:
	var cell := gen.get_cell(ci, cj)
	for node: Dictionary in cell["nodes"]:
		if Args.has("at") and absf(float(node["x"]) - float(Args.text("at").get_slice("_", 0))) + absf(float(node["z"]) - float(Args.text("at").get_slice("_", 1))) > 4.0:
			continue
		var arms: Array = node["arms"]
		for a: Array in arms:
			for b: Array in arms:
				var ka: Vector3i = a[0]
				var kb: Vector3i = b[0]
				var da := gen.get_road(ka.x, ka.y, ka.z)
				var db := gen.get_road(kb.x, kb.y, kb.z)
				if da.is_empty() or db.is_empty() or not da.get("exists", false) or not db.get("exists", false):
					continue
				if (a == b) != bool(node["dead_end"]):
					if not (a == b and int(node["control"]) == 3):
						continue
				if (da["one_way"] and a[1]) or (db["one_way"] and not b[1]):
					continue
				# Which way it turns, seen from above: left gets the inner lane.
				var ta := _away(da, a[1])
				var tb := _away(db, b[1])
				var turn := (-ta).angle_to(tb)
				var kind := "round" if int(node["control"]) == 3 else ("end" if a == b else ("on" if absf(turn) < 0.4 else ("right" if turn > 0.0 else "left")))
				var inner := kind == "left"
				for body: String in bodies:
					if body in ["bus", "rig"] and (kind == "end" or da["cls"] == 2 or db["cls"] == 2 or float(da["half_width"]) < 2.9 or float(db["half_width"]) < 2.9):
						continue
					var t0 := Time.get_ticks_usec()
					var p := gen.plan_turn(ka, not a[1], kb, b[1], lane(da, 0 if inner else -1), lane(db, 0 if inner else -1), bodies[body], 1.0)
					var ms := (Time.get_ticks_usec() - t0) / 1000.0
					if p.is_empty():
						print("no plan ", ka, kb)
						continue
					var key := "%s %s" % [body, kind]
					if not all.has(key):
						all[key] = []
					all[key].append([p["clear"], p["tight"], ms])
					worst.append([p["clear"], key, "node %s control %d radius %.1f at (%.0f, %.0f) from %s to %s, half widths %.1f %.1f, turn %.0f, type %d" % [node["id"], node["control"], node["radius"], node["x"], node["z"], ka, kb, da["half_width"], db["half_width"], rad_to_deg(turn), type], node, p, bodies[body]])
	print("place %d %d type %d: %d junctions" % [ci, cj, type, (cell["nodes"] as Array).size()])


func _away(d: Dictionary, starts: bool) -> Vector2:
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	var k := mini(3, n - 1)
	var a := 0 if starts else n - 1
	var b := k if starts else n - 1 - k
	return Vector2(pts[b * 2] - pts[a * 2], pts[b * 2 + 1] - pts[a * 2 + 1]).normalized()


## The tarmac from the drawn mesh, the path in red, and the swept corners.
func _draw(w: Array, path: String) -> void:
	const PX := 8.0
	var node: Dictionary = w[3]
	var size := int((float(node["radius"]) + 24.0) * 2.0 * PX)
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	img.fill(Color(0.3, 0.45, 0.25))
	var o := Vector2(node["x"], node["z"]) - Vector2.ONE * size / PX * 0.5
	var ruler := TarmacRuler.new(null)
	ruler.gen = gen
	var id: Vector3i = node["id"]
	for y in range(0, size, 4):
		for x in range(0, size, 4):
			if ruler.drawn(id.x, id.y, o.x + x / PX, o.y + y / PX):
				img.fill_rect(Rect2i(x, y, 4, 4), Color(0.35, 0.35, 0.37))
	var pts: PackedFloat64Array = w[4]["points"]
	var b: Dictionary = w[5]
	var tail := Vector2.INF
	for i in range(0, pts.size() / 2):
		var p := Vector2(pts[i * 2], pts[i * 2 + 1])
		var j := mini(i + 1, pts.size() / 2 - 1)
		var h := maxi(i - 1, 0)
		var t := Vector2(pts[j * 2] - pts[h * 2], pts[j * 2 + 1] - pts[h * 2 + 1]).normalized()
		var r := Vector2(-t.y, t.x) * float(b["width"]) * 0.5
		for q: Array in [[p, Color.RED], [p + t * b["front"] + r, Color.YELLOW], [p + t * b["front"] - r, Color.YELLOW], [p - t * b["back"] + r, Color.ORANGE], [p - t * b["back"] - r, Color.ORANGE]]:
			_dot(img, (q[0] - o) * PX, q[1])
		if b.has("reach"):
			var hitch: Vector2 = p + t * b["hitch"]
			if tail == Vector2.INF:
				tail = hitch - t * b["reach"]
			var u: Vector2 = (hitch - tail).normalized()
			tail = hitch - u * b["reach"]
			var s := Vector2(-u.y, u.x) * float(b["width"]) * 0.5
			for q: Vector2 in [tail + s, tail - s, tail - u * b["tail"] + s, tail - u * b["tail"] - s]:
				_dot(img, (q - o) * PX, Color.CYAN)
	img.save_png(path)


func _dot(img: Image, at: Vector2, c: Color) -> void:
	img.fill_rect(Rect2i(int(at.x) - 1, int(at.y) - 1, 3, 3), c)
