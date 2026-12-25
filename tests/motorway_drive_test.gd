extends Node
## Autodrive on a motorway: joins the traffic lanes' pace, turns off at services, drives through them and back on, and
## leaves by the slip road of the next junction. No wheel off the tarmac, no knocks, no needless braking.
##   tools/godot_run.sh 280 --headless --fixed-fps 30 res://tests/motorway_drive_test.tscn -- [--seed=7 --vehicle=bus --verbose --traffic=realistic]

const CONTROL_MERGE := 4

var failures := 0
var world: World


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _road(k: Vector3i) -> Dictionary:
	return world.gen.get_road(k.x, k.y, k.z)


func _node(k: Vector3i) -> Dictionary:
	return world.gen.get_node(k.x, k.y, k.z)


## Where a road is after some metres: [x, z, way it runs].
func _at(d: Dictionary, metres: float) -> Array:
	var pts: PackedFloat64Array = d["points"]
	var gone := 0.0
	for i in range(1, pts.size() / 2):
		var a := Vector2(pts[i * 2 - 2], pts[i * 2 - 1])
		var b := Vector2(pts[i * 2], pts[i * 2 + 1])
		var l := a.distance_to(b)
		if gone + l >= metres or i == pts.size() / 2 - 1:
			var p := a.lerp(b, clampf((metres - gone) / maxf(l, 0.01), 0.0, 1.0))
			return [p.x, p.y, (b - a).normalized()]
		gone += l
	return []


## The arms at a node that a driver coming from a road may take, of one kind: [[key, starts], ...].
func _on(node: Vector3i, from: Vector3i, way: Vector2, kind: int) -> Array:
	var out: Array = []
	for arm: Array in _node(node).get("arms", []):
		var k: Vector3i = arm[0]
		var d := _road(k)
		if k == from or int(d["kind"]) != kind or not RoadCursor.may_enter(d, arm[1]):
			continue
		var at := _at(d, 8.0 if arm[1] else float(d["length"]) - 8.0)
		if ((at[2] as Vector2) * (1.0 if arm[1] else -1.0)).dot(way) > 0.5:
			out.append(arm)
	return out


## Looks for services with a junction not far behind them: {from, service, exit, metres}.
func _find(x: float, z: float) -> Dictionary:
	var ci := floori(x / 3000.0)
	var cj := floori(z / 3000.0)
	var best := {}
	for a in range(ci - 7, ci + 8):
		for c in range(cj - 7, cj + 8):
			for number: int in world.gen.get_cell(a, c)["roads"]:
				var key := Vector3i(a, c, number)
				var d := _road(key)
				if int(d["kind"]) != 3 or int(_node(d["a_node"]).get("control", 0)) != CONTROL_MERGE or int(_node(d["b_node"]).get("control", 0)) != CONTROL_MERGE:
					continue
				var starts := RoadCursor.side > 0.0
				var at := _at(d, 8.0 if starts else float(d["length"]) - 8.0)
				var node: Vector3i = d["b_node" if starts else "a_node"]
				var from := key
				var way := (at[2] as Vector2) * (1.0 if starts else -1.0)
				var far := 0.0
				for hop in 20:
					var slips := _on(node, from, way, 3) if hop > 0 else []
					if not slips.is_empty():
						if best.is_empty() or far < float(best["metres"]):
							best = {"service": key, "exit": slips[0], "metres": far}
						break
					var next := _on(node, from, way, 2)
					if next.is_empty() or far > 12000.0:
						break
					var n := _road(next[0][0])
					var on: bool = next[0][1]
					far += float(n["length"])
					at = _at(n, float(n["length"]) - 8.0 if on else 8.0)
					way = (at[2] as Vector2) * (1.0 if on else -1.0)
					from = next[0][0]
					node = n["b_node" if on else "a_node"]
	return best


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset(Args.text("traffic", "empty"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": 12, "time": 12.0, "weather": "fair"})
	world = session.world
	world.sync_loading = true
	var v := session.vehicle
	var found := _find(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
	check(not found.is_empty(), "there are services and a junction after them")
	if found.is_empty():
		_end()
		return
	var service := _road(found["service"])
	var slip := _road(found["exit"][0])
	# Begin on the motorway, a good way before the services.
	var starts := RoadCursor.side > 0.0
	var entry: Vector3i = service["a_node" if starts else "b_node"]
	var first := _at(service, 8.0 if starts else float(service["length"]) - 8.0)
	var way := (first[2] as Vector2) * (1.0 if starts else -1.0)
	var back := _on(entry, found["service"], -way, 2)
	var road := _road(back[0][0])
	var length := float(road["length"])
	var off := minf(1500.0, length * 0.8)
	var spot := _at(road, off if back[0][1] else length - off)
	var facing := (spot[2] as Vector2) * (-1.0 if back[0][1] else 1.0)
	v.place(world.teleport(spot[0], spot[1], Vector3(facing.x, 0.0, facing.y)))
	for i in 30:
		await get_tree().physics_frame
	var nav: Navigator = session.nav
	var points: Array = []
	for one: Array in [[found["service"], service, 0.5], [found["exit"][0], slip, 0.8 if found["exit"][1] else 0.2]]:
		var at := _at(one[1], float(one[1]["length"]) * float(one[2]))
		points.append({"x": at[0], "z": at[1], "road": one[0], "along": float(one[1]["length"]) * float(one[2]), "name": "services" if points.is_empty() else "the slip road"})
	var reached := [0]
	nav.stop_reached.connect(func(_i: int, _p: Dictionary) -> void: reached[0] += 1)
	var knocks := [0.0]
	v.impact.connect(func(dv: float) -> void: knocks[0] = maxf(knocks[0], dv))
	nav.go_to_line(points)
	session.driver.autodrive_on = true
	var ruler := TarmacRuler.new(world)
	var past := 0.0
	var where := ""
	var top := 0.0
	var slow := INF
	var slow_at := ""
	var through := false
	var t := 0.0
	var told := 0
	for i in 60 * 120 * 9:
		await get_tree().physics_frame
		t = i / 120.0
		if reached[0] >= 2:
			break
		var c := nav.cursor
		if not c.valid():
			continue
		var kmh := v.speed_kmh()
		if c.kind() == 2:
			top = maxf(top, kmh)
			# Away from where one speeds up and slows down.
			if t > 40.0 and c.to_junction() > 700.0 and c.length() - c.to_junction() > 900.0 and kmh < slow:
				slow = kmh
				slow_at = "%.0f s, %s" % [t, c.key]
		through = through or c.key == found["service"]
		if i % 6 == 0:
			var rays: PackedFloat32Array = v.get("ray_setup")
			for w in rays.size() / 6:
				var q: Vector3 = v.global_transform * Vector3(rays[w * 6], 0.0, rays[w * 6 + 2])
				var out: float = ruler.past(q.x + world.origin_x, q.z + world.origin_z)[0]
				if out > past:
					past = out
					where = "wheel %d at (%.1f, %.1f), %.0f km/h, %.0f s, road %s" % [w, q.x + world.origin_x, q.z + world.origin_z, kmh, t, c.key]
		if Args.has("verbose") and int(t / 5.0) > told:
			told = int(t / 5.0)
			print("    %4.0f s: %3.0f km/h on %s, kind %d, %.0f m to its end, lane %.1f, %s in %.0f m, %.0f m to go" % [t, kmh, c.key, c.kind(), c.to_junction(), session.driver.autodrive.lane_wanted(), nav.turn, nav.turn_dist, nav.remaining])
	check(through, "turned off through the services")
	check(reached[0] == 2, "came back on and left by the next slip road (%d of 2, %.0f s, %s)" % [reached[0], t, nav.failed])
	check(nav.replans == 0, "never missed a turning (%d new ways, %s)" % [nav.replans, nav.replan_reason])
	check(top > (100.0 if Args.text("vehicle", "coupe") == "coupe" else 75.0), "drove at a motorway's pace (up to %.0f km/h)" % top)
	check(is_inf(slow) or slow > 70.0, "no braking for nothing (at least %.0f km/h at %s)" % [slow, slow_at])
	check(past < 0.12, "kept to the tarmac (at most %.2f m past it, %s)" % [past, where])
	check(knocks[0] < 1.0, "touched nothing (%.1f m/s)" % knocks[0])
	_end()


func _end() -> void:
	print("MOTORWAY DRIVE TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
