extends Node
## Do direction signs stand beside the road and not on it, in the open, one at a time, and do
## they name the right places in the right direction?
##   godot --headless --path . res://tests/direction_signs_test.tscn [-- --verbose --seed=7]

const READ := {"fast": 130.0, "open": 55.0, "town": 24.0} # metres before a sign from which it has to be in sight
const SOLID := 210.0 # how near the middle things are solid

var failures := 0
var world: World
var _boards: Array[Dictionary] = []


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _note(what: String, b: Dictionary) -> void:
	if Args.has("verbose"):
		print("      %s: %s sign at %.0f, %.0f on %s: %s" % [what, b["style"], b["wx"], b["wz"], b["road"], (b["lines"] as Array).map(func(l: Array) -> String: return "%s (%.1f)" % [l[1], l[0]])])


func _focus(x: float, z: float) -> void:
	world.focus_x = x
	world.focus_z = z
	for i in 3:
		world.settle()
		await get_tree().process_frame
		await get_tree().physics_frame


## Every board that stands now and has not been seen yet, with its foot in world coordinates.
func _collect(signs: Node) -> Array[Dictionary]:
	var fresh: Array[Dictionary] = []
	for root in signs.get_children():
		for node: Node3D in root.get_children():
			if not node.has_meta("board"):
				continue
			var one: Dictionary = (node.get_meta("board") as Dictionary).duplicate()
			var at := node.global_position
			one["wx"] = at.x + world.origin_x
			one["wz"] = at.z + world.origin_z
			one["y"] = at.y
			one["shape"] = (node.get_child(0) as MeshInstance3D).mesh.get_aabb()
			one["basis"] = node.global_basis
			var known := false
			for o in _boards:
				known = known or (o["road"] == one["road"] and o["starts"] == one["starts"])
			if not known:
				fresh.append(one)
				_boards.append(one)
	return fresh


## Least room between a board and the paving of any road that is loaded, below 0 when it hangs over one.
func _room(b: Dictionary) -> float:
	var least := INF
	var box: AABB = b["shape"]
	var across: Vector3 = (b["basis"] as Basis).x
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		var pts: PackedFloat64Array = d["points"]
		var ys: PackedFloat32Array = d["y"]
		var half := float(d["half_width"])
		for i in ys.size() - 1:
			var p := Vector2(pts[i * 2] - float(b["wx"]), pts[i * 2 + 1] - float(b["wz"]))
			if p.length_squared() > 900.0 or absf(ys[i] - float(b["y"])) > 5.0:
				continue
			var q := Vector2(pts[i * 2 + 2] - float(b["wx"]), pts[i * 2 + 3] - float(b["wz"]))
			for x: float in [box.position.x, box.get_center().x, box.end.x]:
				var foot := Vector2(across.x, across.z) * x
				least = minf(least, foot.distance_to(Geometry2D.get_closest_point_to_segment(foot, p, q)) - half)
	return least


## What stands between a driver and a board, or "" when it is in sight. A lamp post in front of part of it does no harm:
## it is hidden when two of five points on it are.
func _hidden(b: Dictionary, trees: Array) -> String:
	var why: Array[String] = []
	for at: Vector2 in [Vector2(0.12, 0.75), Vector2(0.31, 0.92), Vector2(0.5, 0.8), Vector2(0.69, 0.92), Vector2(0.88, 0.75)]:
		var one := _between(b, trees, at)
		if one != "":
			why.append(one)
	return why[0] if why.size() > 1 else ""


func _between(b: Dictionary, trees: Array, at: Vector2) -> String:
	var d := world.gen.get_road(b["road"].x, b["road"].y, b["road"].z)
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	var n := ys.size()
	var here := Vector2(float(b["wx"]), float(b["wz"]))
	var i := 0
	for k in n:
		if Vector2(pts[k * 2], pts[k * 2 + 1]).distance_squared_to(here) < Vector2(pts[i * 2], pts[i * 2 + 1]).distance_squared_to(here):
			i = k
	var on := 1 if b["starts"] else -1
	var gone := 0.0
	while gone < float(READ[b["style"]]) and i + on >= 0 and i + on < n:
		gone += Vector2(pts[(i + on) * 2] - pts[i * 2], pts[(i + on) * 2 + 1] - pts[i * 2 + 1]).length()
		i += on
	var j := clampi(i - on, 0, n - 1)
	var way := Vector2(pts[j * 2] - pts[i * 2], pts[j * 2 + 1] - pts[i * 2 + 1]).normalized()
	var lane := (float(d["median"]) * 0.5 + float(d["lane_width"]) * (float(d["lanes"]) - 0.5)) * RoadCursor.side if not d["one_way"] else 0.0
	var eye := Vector3(pts[i * 2] - way.y * lane - world.origin_x, ys[i] + 1.25, pts[i * 2 + 1] + way.x * lane - world.origin_z)
	var to := Vector3(here.x - world.origin_x, 0.0, here.y - world.origin_z) + (b["basis"] as Basis) * Vector3(lerpf((b["shape"] as AABB).position.x, (b["shape"] as AABB).end.x, at.x), 0.0, 0.0)
	to.y = float(b["y"]) + lerpf((b["shape"] as AABB).position.y, (b["shape"] as AABB).end.y, at.y) # the board, not its posts
	var leg := to - eye
	for k in range(1, 40):
		var p := eye + leg * (k / 40.0)
		if world.gen.height(p.x + world.origin_x, p.z + world.origin_z) > p.y:
			return "ground"
	var q := PhysicsRayQueryParameters3D.create(eye, eye + leg * 0.97)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var body: Node = hit["collider"]
		return "%s %s %.0f m on, eye %v, at %v" % [body.get_parent().get_parent().name, body.get_groups(), eye.distance_to(hit["position"]), eye + Vector3(world.origin_x, 0.0, world.origin_z), (hit["position"] as Vector3) + Vector3(world.origin_x, 0.0, world.origin_z)]
	for t: Vector4 in trees:
		var c := Vector3(t.x - world.origin_x, t.y, t.z - world.origin_z)
		var s := clampf(Vector2(c.x - eye.x, c.z - eye.z).dot(Vector2(leg.x, leg.z)) / Vector2(leg.x, leg.z).length_squared(), 0.0, 1.0)
		var near := eye + leg * s
		if Vector2(near.x - c.x, near.z - c.z).length() < t.w * 2.0 and near.y > c.y + t.w * 1.2 and near.y < c.y + t.w * 9.0:
			return "tree"
	return ""


func _trees(x: float, z: float) -> Array:
	var out: Array = []
	const SIZE := 128.0
	var ix := floori(x / SIZE)
	var iz := floori(z / SIZE)
	for a in range(ix - 2, ix + 3):
		for c in range(iz - 2, iz + 3):
			var row: PackedFloat32Array = world.gen.build_plants(0, a, c).get("solid", PackedFloat32Array())
			for k in row.size() / 5:
				if row[k * 5] >= 0.0:
					out.append(Vector4(row[k * 5 + 1] + a * SIZE, row[k * 5 + 2], row[k * 5 + 3] + c * SIZE, row[k * 5 + 4]))
	return out


## Seconds by road from a place on one to the middle of a settlement, or INF.
func _time(key: Vector3i, at: float, forward: bool, to: Vector3i) -> float:
	var way := world.gen.plan_route(key, at, forward, Vector3i.ZERO, 0.0, 0, to, 0, 1.0e6, RoadCursor.side)
	return INF if way.has("error") else float(way["time"])


## Spots on motorways a little before their exits, nearest first.
func _exits(x: float, z: float) -> Array:
	var out: Array = []
	var ci := floori(x / 3000.0)
	var cj := floori(z / 3000.0)
	for a in range(ci - 5, ci + 6):
		for c in range(cj - 5, cj + 6):
			for n: Dictionary in world.gen.get_cell(a, c)["nodes"]:
				if int(n["control"]) == RoadStreamer.MERGE:
					for arm: Array in n["arms"]:
						var d := world.gen.get_road(arm[0].x, arm[0].y, arm[0].z)
						if int(d["kind"]) == 3 and arm[1] == (RoadCursor.side > 0.0):
							out.append(Vector2(float(n["x"]), float(n["z"])))
	var here := Vector2(x, z)
	out.sort_custom(func(m: Vector2, o: Vector2) -> bool: return m.distance_squared_to(here) < o.distance_squared_to(here))
	return out


## The way a sign points must lead to the place it names, without a long way round.
func _leads(b: Dictionary) -> Array:
	var d: Dictionary = world.gen.get_road(b["road"].x, b["road"].y, b["road"].z)
	var node: Vector3i = d["a_node" if b["starts"] else "b_node"]
	var length := float(d["length"])
	var bad: Array = []
	for w: Dictionary in world.places.signs(node):
		if w["road"] == b["road"] and w["starts"] == b["starts"]:
			continue
		var r: Dictionary = world.gen.get_road(w["road"].x, w["road"].y, w["road"].z)
		for to: Dictionary in (w["to"] as Array).slice(0, 1):
			var middle := Vector3i(to["cell"].x, to["cell"].y, int(to["slot"]) * 8192)
			var best := _time(b["road"], length * 0.5, not b["starts"], middle)
			var far := float(r["length"])
			var there := _time(w["road"], minf(5.0, far * 0.1) if w["starts"] else far - minf(5.0, far * 0.1), w["starts"], middle)
			# A motorway names towns that its next exit serves, though small roads may be a little quicker.
			if is_inf(there) or there > best * 1.25 + (90.0 if w["motorway"] else 30.0):
				bad.append("%s by %s: %.0f s, best %.0f s" % [to["name"], w["road"], there, best])
	return bad


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	world = World.new()
	world.options = {"start": 12, "seed": int(Args.number("seed", 20261224.0))}
	world.sync_loading = true
	get_tree().root.add_child(world)
	await get_tree().process_frame
	var signs := world.find_child("Signs", true, false)
	check(signs != null, "there are signs")
	var over := 0
	var hidden := 0
	var seen := 0
	var wrong := 0
	var styles := {}
	for start: int in [12, 7, 6, 8, 5]:
		world.options["start"] = start
		var xf := world.get_spawn()
		var x := xf.origin.x + world.origin_x
		var z := xf.origin.z + world.origin_z
		var exits := _exits(x, z) if start == 12 else []
		for hop in 4 if start != 12 else 6:
			await _focus(x, z)
			for b in _collect(signs):
				styles[b["style"]] = int(styles.get(b["style"], 0)) + 1
				var room := _room(b)
				if room < 0.15:
					over += 1
					_note("over the road by %.1f m" % -room, b)
				var bad := _leads(b)
				if not bad.is_empty():
					wrong += 1
					_note("leads astray (%s)" % ", ".join(bad), b)
			# Look at those near the middle, and go on to the nearest that has not been looked at.
			var trees := _trees(world.focus_x, world.focus_z)
			var next := {}
			for b in _boards:
				var far := Vector2(float(b["wx"]) - world.focus_x, float(b["wz"]) - world.focus_z).length()
				if b.has("looked"):
					continue
				if far < SOLID - float(READ[b["style"]]) * 0.5:
					b["looked"] = true
					seen += 1
					var why := _hidden(b, trees)
					if why != "":
						hidden += 1
						_note("hidden by " + why, b)
				elif far < 900.0 and b["style"] != "fast" and (next.is_empty() or far < float(next["far"])):
					next = {"far": far, "x": b["wx"], "z": b["wz"]}
			if start == 12 and hop < exits.size():
				next = {"x": exits[hop].x, "z": exits[hop].y}
			if next.is_empty():
				break
			x = next["x"]
			z = next["z"]
	for b in _boards:
		if b["style"] == "fast" and not b.has("looked"):
			await _focus(float(b["wx"]), float(b["wz"]))
			b["y"] = world.gen.surface_at(float(b["wx"]), float(b["wz"]))[6] # the scene may have moved, the ground has not
			seen += 1
			var why := _hidden(b, _trees(float(b["wx"]), float(b["wz"])))
			if why != "":
				hidden += 1
				_note("hidden by " + why, b)
	var close := 0
	var twice := 0
	for i in _boards.size():
		var b := _boards[i]
		var said := {}
		for l: Array in b["lines"]:
			if said.has(l[1]):
				twice += 1
				_note("says a thing twice", b)
			said[l[1]] = true
		for j in i:
			var o := _boards[j]
			var gap := Vector2(float(b["wx"]) - float(o["wx"]), float(b["wz"]) - float(o["wz"])).length()
			var alike := (b["face"] as Vector3).dot(o["face"]) > 0.8
			if gap < (25.0 if alike else 4.0) and absf(float(b["y"]) - float(o["y"])) < 5.0:
				close += 1
				_note("%.0f m from another" % gap, b)
	print("  %d signs %s, %d looked at from the driver's seat, %.0f s" % [_boards.size(), styles, seen, (Time.get_ticks_msec() - t0) / 1000.0])
	check(_boards.size() > 20 and styles.has("fast") and seen >= 8, "enough of them to judge by")
	check(over == 0, "none hangs over a road (%d do)" % over)
	# Wire fences count as solid here, though a driver sees through them: one in forty may stand behind one.
	check(hidden * 40 <= seen, "nothing hides them from a driver (%d hidden)" % hidden)
	check(wrong == 0, "each points the right way to the places it names (%d do not)" % wrong)
	check(close == 0 and twice == 0, "one at a time, and nothing said twice (%d too close, %d repeats)" % [close, twice])
	print("DIRECTION SIGNS TEST PASSED" if failures == 0 else "DIRECTION SIGNS TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
