extends Node
## Does anything solid stand where people drive? Goes to motorway junctions, services, roundabouts, bridges, tunnels and
## towns of several worlds, lets the whole game build them, and feels over every metre of tarmac: carriageways, slip
## roads, rings and the mouths of junctions. Nothing may be met there that holds a car back (barriers, walls, posts,
## trees, houses, the ground itself), nor a sign or a post that it could knock over.
##   godot --headless --path . res://tests/free_road_test.tscn [-- --seed=7 --list --only=ring --at=677,2072]

const REACH := 330.0 # how far round each place is looked at
const LOW := 0.35 # what stands lower than this over the road can be driven over
const HIGH := 1.7
const KEEP := 0.6 # so near the edge a barrier may lean over
const WANTED := {"motorway ring": 3, "merge": 2, "services": 1, "ring": 2, "bridge": 1, "tunnel": 1, "city": 1, "town": 1, "village": 1}

var failures := 0
var world: World
var points := {} # Vector2i (metres of the world) -> [height, what kind of tarmac, exact place]
var trial: StaticBody3D


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	var seeds: Array = [int(Args.number("seed", 0.0))] if Args.has("seed") else [20261224, 7, 90210]
	var looked := {}
	for s: int in seeds:
		world = World.new()
		world.options = {"seed": s, "start": 7, "own_place": true, "without": ["traffic", "atmosphere"]}
		world.sync_loading = true
		add_child(world)
		world.get_spawn()
		_make_trial()
		var spots := _spots()
		for spot: Array in spots:
			looked[spot[0]] = int(looked.get(spot[0], 0)) + 1
			await _look(s, spot[0], spot[1])
		world.queue_free()
		await get_tree().process_frame
	if not Args.has("only") and not Args.has("at") and not Args.has("seed"):
		var none: Array = WANTED.keys().filter(func(k: String) -> bool: return not looked.has(k))
		check(none.is_empty(), "%d worlds, places looked at: %s%s" % [seeds.size(), looked, "" if none.is_empty() else ", but no " + ", ".join(none)])
	print("FREE ROAD TEST PASSED" if failures == 0 else "FREE ROAD TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The nearest few places of every kind.
func _spots() -> Array:
	if Args.has("at"):
		var at := Args.text("at", "").split_floats(",")
		return [["place", Vector2(at[0], at[1])]]
	var lists := {}
	for cj in range(-4, 5):
		for ci in range(-4, 5):
			var c := world.gen.get_cell(ci, cj)
			for n: Dictionary in c["nodes"]:
				var fast := false
				for arm: Array in n["arms"]:
					fast = fast or int(world.gen.get_road(arm[0].x, arm[0].y, arm[0].z).get("kind", 0)) >= 2
				var kind := ""
				if int(n["control"]) == 3 and float(n["ring"]) > 0.0:
					kind = "motorway ring" if fast else "ring"
				elif int(n["control"]) == 4:
					kind = "merge"
				if kind != "":
					lists.get_or_add(kind, []).append(Vector2(float(n["x"]), float(n["z"])))
			for f: Dictionary in c["facilities"]:
				if int(f["kind"]) == 25:
					lists.get_or_add("services", []).append(Vector2(float(f["x"]), float(f["z"])))
			for k: int in c["roads"]:
				var r := world.gen.get_road(ci, cj, k)
				if not r.get("exists", false):
					continue
				for what: String in ["bridge", "tunnel"]:
					var i := (r[what] as PackedByteArray).find(1)
					if i >= 0:
						lists.get_or_add(what, []).append(Vector2(r["points"][i * 2], r["points"][i * 2 + 1]))
	for p: Dictionary in world.places.places_near(0.0, 0.0, 14000.0):
		var type := int(p["type"])
		if type >= 1 and type <= 3:
			lists.get_or_add(["", "village", "town", "city"][type], []).append(Vector2(float(p["x"]), float(p["z"])))
	var out := []
	for kind: String in WANTED:
		if Args.has("only") and Args.text("only", "") != kind:
			continue
		var list: Array = lists.get(kind, [])
		list.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length())
		var many := 0
		for p: Vector2 in list:
			if many >= int(WANTED[kind]) or out.any(func(o: Array) -> bool: return (o[1] as Vector2).distance_to(p) < REACH * 0.7):
				continue
			many += 1
			out.append([kind, p])
	return out


func _look(number: int, kind: String, at: Vector2) -> void:
	var from := Time.get_ticks_msec()
	world.teleport(at.x, at.y, Vector3.ZERO, 0.0)
	for i in 3: # what stands beside the roads is asked for once they are there
		world.settle()
		await get_tree().process_frame
		await get_tree().physics_frame
	world.jobs.drain()
	await get_tree().physics_frame
	await get_tree().physics_frame
	points.clear()
	_lanes(at)
	_junctions(at)
	var hits := {}
	var kinds := {}
	for id: Vector2i in points:
		var p: Array = points[id]
		kinds[p[1]] = int(kinds.get(p[1], 0)) + 1
		var what := _felt(p)
		if what != "":
			hits.get_or_add("%s on a %s" % [what, p[1]], []).append((p[2] as Vector2).snapped(Vector2(0.1, 0.1)))
			if Args.has("list") and hits["%s on a %s" % [what, p[1]]].size() % 8 == 1:
				print("      %s on a %s at: " % [what, p[1]], _where(p))
	var things := _knocked(hits)
	var name := "%d, %s at %.0f, %.0f" % [number, kind, at.x, at.y]
	var told := PackedStringArray()
	for k: String in kinds:
		told.append("%d %s" % [kinds[k], k])
	check(points.size() > 300, "%s: felt %d places (%s), and %d things that can be knocked over (%.1f s)" % [name, points.size(), ", ".join(told), things, (Time.get_ticks_msec() - from) / 1000.0])
	for k: String in hits:
		check(false, "%s: %s, at %d places, as %s" % [name, k, hits[k].size(), hits[k].slice(0, 40 if Args.has("list") else 3)])
	await _try_out(name)


## Every road near here, a metre at a time, from kerb to kerb but not over what lies in the middle of a motorway.
func _lanes(at: Vector2) -> void:
	var rings: Array = world.roads.nodes.values().filter(func(n: Dictionary) -> bool: return int(n["control"]) == 3 and float(n["ring"]) > 0.0)
	for key: Vector3i in world.roads.roads:
		var d: Dictionary = world.roads.roads[key]["data"]
		var pts: PackedFloat64Array = d["points"]
		var fast := int(d["kind"]) >= 2
		var middle := float(d["median"]) * 0.5 + KEEP if float(d["median"]) > 1.0 else 0.0
		var name: String = ["road", "street", "motorway", "slip road"][int(d["kind"])] if int(d["kind"]) < 4 else "road"
		var hw := float(d["half_width"])
		for i in pts.size() / 2 - 1:
			if Vector2(pts[i * 2], pts[i * 2 + 1]).distance_to(at) > REACH:
				continue
			for k in 6:
				var r := TownBuilder.road_at(d, i + k / 6.0)
				var left := (lerpf(d["left"][i], d["left"][i + 1], k / 6.0) if fast else hw) - KEEP
				var right := (lerpf(d["right"][i], d["right"][i + 1], k / 6.0) if fast else hw) - KEEP
				var lat := -left
				while lat <= right:
					if absf(lat) >= middle:
						var p := Vector2(float(r["x"]) - float(r["tz"]) * lat, float(r["z"]) + float(r["tx"]) * lat)
						# The line of a road runs on to the middle of the ring that it ends at.
						if not rings.any(func(n: Dictionary) -> bool: return p.distance_to(Vector2(float(n["x"]), float(n["z"]))) < float(n["ring"]) + 3.8):
							_put(p, float(r["y"]) + float(r["bank"]) * lat, name, [key, i, lat])
					lat += minf(1.0, maxf(right - lat, 0.05)) if lat < right else 1.0


func _put(p: Vector2, y: float, what: String, where: Array) -> void:
	points.get_or_add(Vector2i(roundi(p.x), roundi(p.y)) if what != "motorway" else Vector2i(roundi(p.x), roundi(p.y)) + Vector2i(1 << 24, 0), [y, what, p, where])


## The tarmac of junctions, from the triangles that are drawn, all but its edge.
func _junctions(at: Vector2) -> void:
	var near: Array = world.roads.nodes.values().filter(func(n: Dictionary) -> bool: return int(n["control"]) != 4 and Vector2(float(n["x"]), float(n["z"])).distance_to(at) < REACH)
	var tar := {}
	for id: Vector4i in world.roads._tiles:
		if Rect2(Vector2(id.z, id.w) * RoadStreamer.TILE, Vector2.ONE * RoadStreamer.TILE).grow(120.0).has_point(at) or Vector2((id.z + 0.5) * RoadStreamer.TILE, (id.w + 0.5) * RoadStreamer.TILE).distance_to(at) < REACH + 200.0:
			var d := world.gen.build_street_tile(id.x, id.y, id.z, id.w, 0, 1.0)
			if d.has("road"):
				_draw_up(d, near, tar)
	for p: Vector2i in tar:
		var inside := true
		for by: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			inside = inside and tar.has(p + by)
		if inside and not points.has(p) and not _on_verge(Vector2(p), near):
			points.get_or_add(p, [tar[p][0], tar[p][1], Vector2(p)])


## Lanes without pavements are drawn a little wider than they are, with a gravelly edge: that is no road to drive on.
func _on_verge(p: Vector2, near: Array) -> bool:
	var lane := false
	for n: Dictionary in near:
		var far := p.distance_to(Vector2(float(n["x"]), float(n["z"])))
		var round_ := int(n["control"]) == 3 and float(n["ring"]) > 0.0
		if far < (float(n["ring"]) + 3.8 if round_ else float(n["core"])) - KEEP:
			return false
		if far > float(n["radius"]) + 30.0:
			continue
		for arm: Array in n["arms"]:
			var d := world.roads.get_data(arm[0])
			if d.is_empty():
				continue
			var past := INF # metres past its kerb
			var pts: PackedFloat64Array = d["points"]
			for i in range(0, pts.size() - 2, 2):
				var a := Vector2(pts[i], pts[i + 1])
				if a.distance_to(p) < 24.0:
					past = minf(past, Geometry2D.get_closest_point_to_segment(p, a, Vector2(pts[i + 2], pts[i + 3])).distance_to(p) - float(d["half_width"]))
			if past < -KEEP:
				return false
			lane = lane or past < 1.5 and float(d["pave"]) < 0.05
	return lane


func _draw_up(d: Dictionary, near: Array, tar: Dictionary) -> void:
	var v: PackedVector3Array = d["road"]["vertices"]
	var ind: PackedInt32Array = d["road"]["indices"]
	var o := Vector2(float(d["origin_x"]), float(d["origin_z"]))
	for i in range(0, ind.size(), 3):
		var a := v[ind[i]]
		var b := v[ind[i + 1]]
		var c := v[ind[i + 2]]
		var area := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
		if absf(area) < 1e-4:
			continue
		var kind := ""
		for n: Dictionary in near:
			var far := Vector2(a.x, a.z).distance_to(Vector2(float(n["x"]), float(n["z"])) - o)
			if int(n["control"]) == 3 and float(n["ring"]) > 0.0:
				if far < float(n["ring"]) + 6.0:
					kind = "ring"
				elif far < float(n["radius"]) + 6.0:
					kind = "mouth of a ring"
			elif far < float(n["radius"]) + 3.0:
				kind = "junction"
			if kind != "":
				break
		if kind == "":
			continue
		for gz in range(ceili(minf(a.z, minf(b.z, c.z)) + o.y), floori(maxf(a.z, maxf(b.z, c.z)) + o.y) + 1):
			for gx in range(ceili(minf(a.x, minf(b.x, c.x)) + o.x), floori(maxf(a.x, maxf(b.x, c.x)) + o.x) + 1):
				var x := gx - o.x
				var z := gz - o.y
				var u := ((b.x - x) * (c.z - z) - (c.x - x) * (b.z - z)) / area
				var w := ((c.x - x) * (a.z - z) - (a.x - x) * (c.z - z)) / area
				if u >= -0.001 and w >= -0.001 and u + w <= 1.001:
					tar[Vector2i(gx, gz)] = [a.y * u + b.y * w + c.y * (1.0 - u - w), kind]


## For --list: the road, the point of it and how far from its middle, and how high over the tarmac it is touched.
func _where(p: Array) -> String:
	var info := world.get_world_3d().direct_space_state.get_rest_info(_query)
	var out := "%v" % (p[2] as Vector2).snapped(Vector2(0.1, 0.1))
	if not info.is_empty():
		out += ", touched %.2f m over it, side %v" % [float(info["point"].y) - float(p[0]), (info["normal"] as Vector3).snapped(Vector3.ONE * 0.01)]
	for hit: Dictionary in world.get_world_3d().direct_space_state.intersect_shape(_query, 4):
		var body := hit["collider"] as CollisionObject3D
		var one := body.shape_find_owner(hit["shape"])
		for k in body.shape_owner_get_shape_count(one):
			var box := body.shape_owner_get_shape(one, k) as BoxShape3D
			if body.shape_owner_get_shape_index(one, k) == hit["shape"] and box != null:
				var at := body.global_transform * body.shape_owner_get_transform(one)
				var mid := at.origin + Vector3(world.origin_x, 0.0, world.origin_z)
				out += ", a box of %v at %v turned %.0f" % [box.size.snapped(Vector3.ONE * 0.01), mid.snapped(Vector3.ONE * 0.1), rad_to_deg(at.basis.get_euler().y)]
	if p.size() > 3:
		var d: Dictionary = world.roads.roads[p[3][0]]["data"]
		var i: int = p[3][1]
		out += ", road %s of kind %d, point %d of %d, %.1f m aside, bridge %d" % [p[3][0], d["kind"], i, (d["y"] as PackedFloat32Array).size(), p[3][2], d["bridge"][i]]
		if int(d["kind"]) >= 2:
			out += ", left %.1f right %.1f beside %d" % [d["left"][i], d["right"][i], d["beside"][i]]
	return out


var _query: PhysicsShapeQueryParameters3D


## The name of what is met at a place, "" if a car can pass. The box is a metre long both ways, so nothing slips between two.
func _felt(p: Array) -> String:
	if _query == null:
		_query = PhysicsShapeQueryParameters3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.8, HIGH - LOW, 0.8)
		_query.shape = box
		_query.collision_mask = 1 | 4
	var at: Vector2 = p[2]
	_query.transform.origin = Vector3(at.x - world.origin_x, float(p[0]) + (LOW + HIGH) * 0.5, at.y - world.origin_z)
	var hit := world.get_world_3d().direct_space_state.intersect_shape(_query, 1)
	return "" if hit.is_empty() else _name_of(hit[0]["collider"])


func _name_of(node: Node) -> String:
	if node == trial:
		return "trial"
	while node.get_parent() != null and node.get_parent() != world:
		node = node.get_parent()
	return "something solid of " + str(node.name)


## Signs, posts, cones and fences that stand on the tarmac. Gives back how many were near.
func _knocked(hits: Dictionary) -> int:
	var many := 0
	for it: Dictionary in world.knock.items:
		var raw: Variant = it["node"] if it.has("node") else it["mmi"]
		if not is_instance_valid(raw) or not (raw as Node).is_inside_tree() or it.has("bush"):
			continue
		var at: Vector3 = (raw as Node3D).global_position if it.has("node") else (raw as Node3D).global_transform * (it["local"] as Vector3)
		var half: Vector3 = it.get("half", Vector3.ZERO)
		many += 1
		for t: float in [-1.0, 0.0, 1.0]:
			var p := Vector2(at.x + half.x * t + world.origin_x, at.z + half.z * t + world.origin_z)
			var id := Vector2i(roundi(p.x), roundi(p.y))
			var on: Array = points.get(id, points.get(id + Vector2i(1 << 24, 0), []))
			if not on.is_empty() and at.y > float(on[0]) - 1.5 and at.y < float(on[0]) + HIGH and p.distance_to(on[2]) < 0.5:
				hits.get_or_add("something loose of %s on a %s" % [_name_of(raw), on[1]], []).append(p.snapped(Vector2(0.1, 0.1)))
				break
	return many


func _make_trial() -> void:
	trial = StaticBody3D.new()
	trial.collision_layer = 4
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.1, 1.0, 0.1)
	col.shape = box
	trial.add_child(col)
	world.add_child(trial)


## A test that finds nothing proves little unless it finds what is there: a thin post, put on tarmac of every kind.
func _try_out(name: String) -> void:
	var one_of := {}
	for id: Vector2i in points:
		one_of.get_or_add(points[id][1], []).append(points[id])
	var missed := PackedStringArray()
	for kind: String in one_of:
		var list: Array = one_of[kind]
		var p: Array = list[list.size() / 2]
		trial.position = Vector3(p[2].x - world.origin_x + 0.3, float(p[0]) + 0.5, p[2].y - world.origin_z + 0.3)
		await get_tree().physics_frame
		await get_tree().physics_frame
		if _felt(p) == "":
			missed.append(kind)
	trial.position = Vector3(0.0, -500.0, 0.0)
	check(missed.is_empty(), "%s: a post put on each of %d kinds of tarmac is noticed%s" % [name, one_of.size(), "" if missed.is_empty() else ", but not on a " + ", ".join(missed)])
