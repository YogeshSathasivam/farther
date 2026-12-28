extends Node
## Checks the maps: squares of land fit together, the painter copes with anything missing from the road
## graph, names never lie over each other, the way is measured rightly, every part of the display keeps to its place at
## every shape of screen, and the sat-nav costs little.
##   godot --headless --fixed-fps 60 --path . res://tests/map_test.tscn

const Pace := preload("res://tests/pace.gd")
const SUM := 0.12 # milliseconds that _sum takes on the Mac this was written on, when nothing else runs

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	_tiles()
	_streams()
	_missing()
	_names()
	_way()
	_motorways()
	_display()
	await _drive()
	print("map test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Motorways on the map: their class, slip roads that end at the ring of a roundabout even when that lies in another
## cell, rings of one colour, nothing drawn on a motorway where a slip road leaves it, and services with their sign.
func _motorways() -> void:
	var source := MapSource.new()
	source.gen = _gen()
	var count := {"motorway": 0, "slip": 0, "rings": 0, "ends": 0, "far": 0, "through": 0, "services": 0, "parks": 0}
	var wrong := {"park": 0, "end": 0, "ring": 0, "dot": 0, "width": 0}
	for j in range(-6, 7):
		for i in range(-6, 7):
			var raw := source.cell(i, j)
			var drawn := MapSource.shape(raw)
			var by_points := {}
			for r: Dictionary in drawn["roads"]:
				by_points[r["points"]] = r
			var dots := {}
			for k in range(0, (drawn["dots"] as PackedFloat64Array).size(), 4):
				dots[Vector2(drawn["dots"][k], drawn["dots"][k + 1])] = true
			for r: Dictionary in raw["roads"]:
				var kind := int(r["kind"])
				if kind == 2:
					count["motorway"] += 1
					wrong["width"] += int(MapSource.road_half(r) < float(r["lanes"]) * float(r["lane_width"]))
				elif kind == 3:
					count["slip"] += 1
				for end: String in ["a", "b"]:
					var id: Vector3i = r[end + "_node"]
					if id.z < MapSource.MOTORWAYS:
						continue
					var node := source.gen.get_node(id.x, id.y, id.z)
					var at := Vector2(node["x"], node["z"])
					if int(node["control"]) == 3 and float(node["ring"]) > 0.0:
						count["ends"] += 1
						count["far"] += int(id.x != i or id.y != j)
						wrong["end"] += int(float((by_points[r["points"]] as Dictionary).get("trim_" + end, 0.0)) < float(node["ring"]) - 1.5)
					elif kind == 2:
						count["through"] += 1
						wrong["dot"] += int(dots.has(at))
			var rings: PackedFloat64Array = drawn["rings"]
			for n: Dictionary in raw["nodes"]:
				if (n["id"] as Vector3i).z < MapSource.MOTORWAYS or int(n["control"]) != 3 or float(n["ring"]) <= 0.0:
					continue
				var here := 0
				for k in range(0, rings.size(), 5):
					here += int(rings[k] == float(n["x"]) and rings[k + 1] == float(n["z"]) and int(rings[k + 4]) == MapSource.SLIP)
				count["rings"] += 1
				wrong["ring"] += int(here != 1)
			for l: Dictionary in drawn["labels"]:
				count["services"] += int(l["what"] == "facility" and l["kind"] == "services")
			for f: Dictionary in Places.with_names(int(source.gen.get_seed()), Vector2i(i, j), source.gen.get_cell(i, j))["facilities"]:
				if (f["id"] as Vector3i).z >= MapSource.MOTORWAYS and String(f["kind"]) in ["parking", "car_park"]:
					count["parks"] += 1
					wrong["park"] += int(not String(f["name"]).ends_with(" Services, car park"))
	print("  motorways: %s, wrong %s" % [count, wrong])
	check(count["parks"] > 0 and wrong["park"] == 0, "a car park at services is called after them (%d)" % count["parks"])
	check(MapSource.line_class({"kind": 0, "cls": 0, "name_id": 200001}) == MapSource.MOTORWAY and MapSource.line_class({"kind": 0, "cls": 0, "name_id": 0}) == MapSource.MAIN, "a bridge that bears a motorway's number is drawn as one")
	check(count["motorway"] > 10 and count["slip"] > 10 and count["rings"] > 2 and count["through"] > 10 and count["services"] > 0, "there are motorways, slip roads, their roundabouts and services on the map")
	check(wrong["width"] == 0, "a motorway is as broad as its lanes on both sides")
	check(wrong["end"] == 0 and count["far"] > 0, "every road ends at the ring of such a roundabout, also from another cell (%d of %d)" % [count["far"], count["ends"]])
	check(wrong["ring"] == 0, "which is drawn once, in the colour of slip roads")
	check(wrong["dot"] == 0, "and nothing marks the places where slip roads leave a motorway")


func _gen() -> WorldGen:
	var gen := WorldGen.new()
	gen.set_seed(20261224)
	return gen


func _tiles() -> void:
	var a := _gen()
	var b := _gen()
	var n := MapStore.STEPS
	var side := MapStore.side_of(3)
	var one := a.map_tile(side * 2.0, -side, MapStore.step_of(3), n)
	b.map_tile(-side * 5.0, side * 3.0, MapStore.step_of(3), n) # visited in another order
	var same := b.map_tile(side * 2.0, -side, MapStore.step_of(3), n)
	check(one["ground"] == same["ground"] and one["cover"] == same["cover"], "a square of land is the same every time")
	var next := a.map_tile(side * 3.0, -side, MapStore.step_of(3), n)
	var wide: int = one["size"]
	var g1 := Image.create_from_data(wide, wide, false, Image.FORMAT_RGBAH, one["ground"])
	var g2 := Image.create_from_data(wide, wide, false, Image.FORMAT_RGBAH, next["ground"])
	var c1: PackedByteArray = one["cover"]
	var c2: PackedByteArray = next["cover"]
	var worst := 0.0
	var cover := 0
	for j in range(1, wide - 1):
		# One point beyond each edge is kept too, so the seam can be compared on three columns.
		for k: int in [0, 1, 2]:
			var p := g1.get_pixel(wide - 3 + k, j)
			var q := g2.get_pixel(k, j)
			worst = maxf(worst, absf(p.r + float(one["base"]) - q.r - float(next["base"])))
			cover = maxi(cover, absi(c1[(j * wide + wide - 3 + k) * 4] - c2[(j * wide + k) * 4]))
	check(worst < 0.6 and cover <= 1, "neighbouring squares meet without a seam (%.2f m apart at most)" % worst)


## Every river is a line on the map where it runs over land, however small, and none is drawn across a lake.
func _streams() -> void:
	var source := MapSource.new()
	source.gen = _gen()
	var drawn := {}
	var lines := 0
	for cj in range(-3, 3):
		for ci in range(-3, 3):
			for r: Dictionary in source._rivers(ci, cj):
				var pts: PackedFloat64Array = r["points"]
				lines += 1
				for i in range(0, pts.size(), 2):
					drawn[Vector2i(roundi(pts[i]), roundi(pts[i + 1]))] = true
	var side := MapSource.CELL * 3.0
	var land := 0
	var missing := 0
	var over := 0
	for r: Dictionary in source.gen.rivers_near(-side, -side, side, side):
		var p: PackedFloat64Array = r["points"] # x, level, z, half width
		for i in range(0, p.size(), 4):
			if absf(p[i]) > side - 400.0 or absf(p[i + 2]) > side - 400.0:
				continue
			var here := drawn.has(Vector2i(roundi(p[i]), roundi(p[i + 2])))
			var level: float = source.gen.water_level_at(p[i] + 60.0, p[i + 2])
			var other: float = source.gen.water_level_at(p[i] - 60.0, p[i + 2])
			if p[i + 3] < 20.0 and is_nan(level) and is_nan(other):
				land += 1
				missing += int(not here)
			elif here and _deep(source.gen, p[i], p[i + 2], p[i + 3] * 3.0 + 40.0):
				over += 1
	check(lines > 0 and land > 50 and missing * 50 < land and over * 50 < land, "rivers are on it over land and not across lakes: %d lines, %d of %d points on land missing, %d in a lake" % [lines, missing, land, over])


## Water of more than a little depth on every side of a place.
func _deep(gen: WorldGen, x: float, z: float, far: float) -> bool:
	for k in 8:
		var q := Vector2(x, z) + Vector2.from_angle(k * TAU / 8.0) * far
		var level: float = gen.water_level_at(q.x, q.y)
		if is_nan(level) or level < gen.base_height(q.x, q.y) + 1.0:
			return false
	return true


## Leaves out every field of every thing in turn.
func _missing() -> void:
	var mock := MapMock.new()
	var whole := mock.cell(0, 0)
	var shape := MapSource.shape(whole)
	var parts := MapMesher.build(shape, 1500.0, 1500.0, 0.25, true)
	check(not (parts["major"] as Array).is_empty() and not (parts["houses"] as Array).is_empty() and not (shape["labels"] as Array).is_empty(), "a city becomes roads, houses and names")
	var tried := 0
	for part: String in whole:
		var without := whole.duplicate()
		without.erase(part)
		MapMesher.build(MapSource.shape(without), 1500.0, 1500.0, 0.25, true)
		tried += 1
		if not whole[part] is Array or (whole[part] as Array).is_empty() or not (whole[part] as Array)[0] is Dictionary:
			continue
		for field: String in ((whole[part] as Array)[0] as Dictionary):
			var list: Array = []
			for thing: Dictionary in (whole[part] as Array).slice(0, 60):
				var t := thing.duplicate()
				t.erase(field)
				list.append(t)
			without = whole.duplicate()
			without[part] = list
			var made := MapMesher.build(MapSource.shape(without), 1500.0, 1500.0, 0.25, true)
			tried += int(made is Dictionary)
	var marks := (shape["labels"] as Array).filter(func(l: Dictionary) -> bool: return l["what"] == "crossing")
	var platforms := 0
	var grounds: PackedFloat64Array = shape["grounds"]
	for i in range(5, grounds.size(), 6):
		platforms += int(int(grounds[i]) == MapSource.G_PLATFORM)
	check(marks.size() == (whole["rail_crossings"] as Array).size() and marks.size() > 0 and platforms == 2, "level crossings and platforms are on it")
	check(tried > 40, "%d ways of leaving something out are drawn all the same" % tried)
	check(MapMesher.build({}, 0.0, 0.0, 0.25, true) is Dictionary and (MapSource.shape({})["labels"] as Array).is_empty(), "an empty cell is empty")


## Work that waits, as whoever gives it out tells of it.
class Work extends Duty:
	var why := ""
	var began := {}

	func cannot(_offer: Dictionary) -> String:
		return why

	func start(offer: Dictionary) -> bool:
		began = offer
		return true


## Two fingers over the map move the map, over the list the list, and what they began on keeps the glide.
func _fingers(m: MapScreen) -> void:
	for i in 60:
		await get_tree().process_frame
	m.panel.choose_kind(0)
	var from := m.centre
	var list_at := m.panel.get_rect().get_center()
	for i in 10:
		_pan(m, m._cross(), Vector2(6.0, 20.0))
		await get_tree().process_frame
	for i in 10:
		_pan(m, list_at, Vector2(6.0, 20.0)) # the pointer has moved on, the glide has not ended
		await get_tree().process_frame
	await get_tree().process_frame
	check(((m.centre - from) / m.mpp).distance_to(Vector2(120.0, 400.0)) < 1.0 and m.panel._scroll == 0.0, "two fingers move the map just as far, and its glide stays with it")
	for i in 30:
		await get_tree().process_frame
	from = m.centre
	for i in 10:
		_pan(m, list_at, Vector2(6.0, 20.0))
		await get_tree().process_frame
	check(m.centre == from and absf(m.panel._scroll - minf(200.0, m.panel._end())) < 0.5, "over the list they move the list and not the map")
	var place := m.to_world(m._cross())
	var was := m.mpp
	var pinch := InputEventMagnifyGesture.new()
	pinch.position = m.get_viewport().get_final_transform() * m._cross()
	pinch.factor = 1.25
	Input.parse_input_event(pinch)
	for i in 40:
		await get_tree().process_frame
	check(absf(was / m.mpp - 1.25) < 0.01 and m.to_screen(place).distance_to(m._cross()) < 0.1, "opening them brings it closer about the pointer")


## A click on country nobody has been to: nothing waits for it, and the way still ends on the road nearest to it.
func _far(m: MapScreen, s: DriveSession, pace: float) -> void:
	var gen: WorldGen = s.world.gen
	var spot := Vector2.INF
	for i in 48:
		var p := m._me() + Vector2.from_angle(i * 0.7) * (26000.0 + 500.0 * i)
		if gen.base_height(p.x, p.y) > 8.0 and not gen.ready_around(p.x, p.y, 300.0):
			spot = p
			break
	if spot == Vector2.INF:
		check(false, "there is a far place to click on that nobody knows yet")
		return
	m._put(spot)
	var from := Time.get_ticks_usec()
	var item := m._at_pointer(m._cross())
	m._select(item)
	m._accept()
	var took := (Time.get_ticks_usec() - from) / 1000.0
	check(not item.is_empty() and took < 16.0 * maxf(pace, Pace.of_machine()), "a click on a far place that nobody knows yet does not hold up the picture (%.1f ms)" % took)
	from = Time.get_ticks_msec()
	while s.nav.planning and Time.get_ticks_msec() - from < 30000.0 * maxf(pace, Pace.of_machine()):
		await get_tree().process_frame
	var known := gen.nearest_road(spot.x, spot.y, 3000.0)
	var end := Vector2(s.nav.dest_x, s.nav.dest_z)
	print("  far place %.0f km off: %s, way of %.1f km after %.1f s, asked for %s, ends %.0f m from it, nearest road %.0f m" % [m._me().distance_to(spot) / 1000.0, item.get("name", ""), s.nav.remaining / 1000.0, (Time.get_ticks_msec() - from) / 1000.0, s.nav.dest_name, end.distance_to(spot), float(known.get("dist", -1.0))])
	if s.nav.has_route:
		for i in 300:
			await get_tree().process_frame
			if m.route != null:
				break
		var last := m.route.at(m.route.length) if m.route != null else Vector2.INF
		check(last.distance_to(spot) < 3000.0 and end.distance_to(spot) < 3000.0, "and the way ends near the far place (%.0f m)" % last.distance_to(spot))
	else:
		check(s.nav.failed != "" and not s.nav.planning, "and if no road leads there it says so: %s" % s.nav.failed)


## Another place while the way to the first is still being worked out, and none at all.
func _second_thoughts(m: MapScreen, s: DriveSession, pace: float) -> void:
	var nav: Navigator = s.nav
	var me := m._me()
	for last: String in ["the second", ""]:
		nav.clear_route()
		while nav._task >= 0:
			await get_tree().process_frame
		nav.go_to_point({"x": me.x + 9000.0, "z": me.y, "name": "the first"})
		var busy := nav._task >= 0
		if last == "":
			nav.clear_route()
		else:
			nav.go_to_point({"x": me.x, "z": me.y + 4000.0, "name": last})
		var from := Time.get_ticks_msec()
		while (nav._task >= 0 or nav.planning) and Time.get_ticks_msec() - from < 30000.0 * maxf(pace, Pace.of_machine()):
			await get_tree().process_frame
		if last == "":
			check(busy and not nav.has_route and not nav.planning, "a route given up while it is worked out does not come back")
		else:
			check(busy and nav.has_route and nav.dest_name == last, "a place chosen while another is worked out is the one that counts: %s" % nav.dest_name)


func _pan(m: MapScreen, at: Vector2, points: Vector2) -> void:
	var to_window := m.get_viewport().get_final_transform()
	var pan := InputEventPanGesture.new()
	pan.position = to_window * at
	pan.delta = points * to_window.get_scale().x
	Input.parse_input_event(pan) # the way a trackpad's come in: Godot hands each on twice


class WorkingActivities extends Activities:
	var work := Work.new()

	func _init() -> void:
		duty = work

	func job_offers() -> Array:
		return [{"title": "Parcels", "line": "To the station", "icon": "box", "pay": 120, "trade": "delivery", "from": {"x": 400.0, "z": 300.0}}, {"title": "Nowhere", "line": "No place is given"}]

	func discovered(_cell: Vector2i) -> bool:
		return true


func _names() -> void:
	var store := MapStore.new()
	store.source = MapMock.new()
	store.source.gen = _gen()
	store.at_once = 6
	store.most_land = 400
	add_child(store)
	for tilt: bool in [false, true]:
		var size := Vector2(390, 300) if tilt else Vector2(1600, 900)
		var p := MapPainter.new()
		add_child(p)
		p.setup(store, Vector2i(size), tilt)
		var words := MapLabels.new()
		words.painter = p
		words.store = store
		words.size = size
		add_child(words)
		words.kept_clear = [Rect2(20, 20, 120, 160)]
		var over := 0
		var most := 0
		var frames := 0
		for way: Array in ([[0.6, 0.0], [1.4, 1.0]] if tilt else [[0.5, 0.0], [1.2, 0.0], [4.0, 0.0], [12.0, 0.0], [40.0, 0.0]]):
			p.look(1500.0, 1500.0, way[0], way[1])
			for k in 30:
				p.step(0.1)
				store.settle()
			# Moving, turning and zooming at once, as it is in use.
			for k in 50:
				p.look(1500.0 + k * 9.0 * float(way[0]), 1500.0 - k * 4.0 * float(way[0]), float(way[0]) * pow(1.012, k), float(way[1]) + (k * 0.02 if tilt else 0.0))
				p.step(0.033)
				words.step(0.033)
				frames += 1
				most = maxi(most, words.items.size())
				over += _overlaps(words)
		var apart := 0.0
		for k in 60:
			var spot := p.to_world(Vector2(size.x * (k % 10) / 9.0, size.y * (0.3 + 0.7 * (k / 10) / 5.0)))
			var q := p.ground() * Vector3(spot.x - p.origin().x, spot.y - p.origin().y, 1.0)
			var seen := p.camera.unproject_position(Vector3(spot.x - p.origin().x, 0.0, spot.y - p.origin().y)) / p.points
			apart = maxf(apart, maxf(seen.distance_to(p.to_screen(spot.x, spot.y)), seen.distance_to(Vector2(q.x, q.y) / q.z)))
		check(apart < 0.6, "%s: names stand where the camera sees their places (%.2f points off at most)" % ["tilted" if tilt else "flat", apart])
		check(over == 0 and most >= (4 if tilt else 40), "%s: up to %d names at once, none over another in %d pictures" % ["tilted" if tilt else "flat", most, frames])
		words.free()
		p.free()
	store.free()


func _overlaps(words: MapLabels) -> int:
	var boxes: Array = [[words.kept_clear[0], "-"]]
	for id: String in words.items:
		var it: MapLabels.Item = words.items[id]
		if it.alpha > 0.0:
			for r in it.boxes:
				boxes.append([r, id])
	var out := 0
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			if boxes[i][1] != boxes[j][1] and (boxes[i][0] as Rect2).grow(-0.01).intersects(boxes[j][0]):
				out += 1
	return out


func _way() -> void:
	# On the right one leaves a roundabout to the right first; on the left, to the left first.
	var arms := PackedFloat32Array([PI * 0.5, -PI * 0.5])
	check(NavRoute.exit_number(arms, 0.0, 1.0) == 2 and NavRoute.exit_number(PackedFloat32Array([0.0, -PI * 0.5]), PI * 0.5, 1.0) == 1 and NavRoute.exit_number(PackedFloat32Array([0.0, -PI * 0.5]), PI * 0.5, -1.0) == 3, "roundabout exits are counted the way round one drives")
	var gen := _gen()
	var spawn := gen.find_spawn(0.0, 0.0, -1)
	var key := Vector3i(spawn["ci"], spawn["cj"], spawn["dir"])
	var road := gen.get_road(key.x, key.y, key.z)
	var pts: PackedFloat64Array = road["points"]
	var end := Vector2(pts[pts.size() - 2], pts[pts.size() - 1])
	var r := NavRoute.make(gen, [{"key": key, "forward": true, "length": 0.0, "to": road["b_node"]}], 500.0, end, 1.0)
	check(absf(r.length - (float(road["length"]) - 500.0)) < 30.0, "the way starts where the car is: %d of %d m" % [int(r.length), int(road["length"])])
	var at := r.at(800.0)
	check(absf(r.progress(at.x, at.y) - 800.0) < 1.0 and int(r.turns[-1]["way"]) == 2 and absf(float(r.turn_after(100.0)["at"]) - r.length) < 1.0, "progress along it and the arrival at its end")
	var wrong := 0
	for i in 40:
		var off := Vector2(at.x + sin(i * 1.7) * 900.0, at.y + cos(i * 2.3) * 900.0)
		r._near = 0
		var quick := r.progress(off.x, off.y)
		wrong += int(absf(quick - r._search(off.x, off.y, 0, r.gone.size() - 1).y) > 0.5)
	check(wrong == 0, "and the nearest part of it is found from far off as well")
	var round_well := true
	for side: float in [1.0, -1.0]:
		var two: Array[PackedFloat64Array] = [PackedFloat64Array([0.0, 100.0, 0.0, 30.0, 0.0, 0.0]), PackedFloat64Array([0.0, 0.0, 0.0, -9.0, 0.0, -100.0])]
		NavRoute._go_round(two, 0, Vector2.ZERO, 16.0, side)
		var all := two[0].duplicate()
		all.append_array(two[1])
		var out_most := 0.0
		for i in all.size() / 2:
			var p := Vector2(all[i * 2], all[i * 2 + 1])
			round_well = round_well and p.length() > 15.9
			out_most = maxf(out_most, p.x * side) # on the right one passes east of it on the way north
		round_well = round_well and absf(out_most - 16.0) < 0.3
	check(round_well, "the way goes round a roundabout, on the side one drives")
	var back := NavRoute.make(gen, [{"key": key, "forward": false, "length": 0.0, "to": road["a_node"]}], 500.0, Vector2(pts[0], pts[1]), 1.0)
	check(absf(back.length - 500.0) < 30.0, "and the other way along the same road")


## Every part of the display in its place, at every shape of screen, size of words and size of sat-nav.
func _display() -> void:
	var bad := ""
	var tried := 0
	for room: Vector2 in [Vector2(1600, 900), Vector2(1600, 1000), Vector2(2100, 900), Vector2(3200, 900), Vector2(1600, 1200)]:
		for text: float in [0.85, 1.0, 1.2, 1.4]:
			for nav: float in [0.0, 0.85, 1.0, 1.25, 1.55]:
				for cards: int in [0, 1, 2]:
					for more: int in 8 if nav > 0.0 else 2: # in the seat or not; with a turn, lanes, and lines beside it or not
						var seat := more % 2 == 1
						var turn: int = [0, 0, 1, 2][more / 2]
						var beside: int = [0, 1, 2, 3][more / 2]
						var unit := 0.3 + 0.7 * text
						var at := Hud.places(room, unit, nav, {"nav": nav > 0.0, "banner": nav == 0.0 and not seat, "cards": cards, "seat": seat, "turn": turn, "beside": beside})
						tried += 1
						var names := at.keys()
						for i in names.size():
							var a: Rect2 = at[names[i]]
							if not Rect2(Vector2.ZERO, room).grow(9.0).encloses(a) and names[i] != "dial":
								bad = "%s leaves the screen at %s, words %.2f, sat-nav %.2f, %d cards, %d" % [names[i], room, text, nav, cards, more]
							for j in range(i + 1, names.size()):
								if "corner" in [names[i], names[j]]:
									continue # figures for checking
								if a.grow(-1.0).intersects(at[names[j]]):
									bad = "%s over %s at %s, words %.2f, sat-nav %.2f, %d cards, %d" % [names[i], names[j], room, text, nav, cards, more]
	check(bad == "", "nothing on the display lies over anything else in %d layouts%s" % [tried, "" if bad == "" else ": " + bad])


## Milliseconds that a fixed sum takes.
func _sum() -> float:
	var from := Time.get_ticks_usec()
	var x := 0.0
	for i in 5000:
		x += sin(float(i))
	return (Time.get_ticks_usec() - from) / 1000.0


## A real drive with the sat-nav on: how long it takes, and that it follows the route.
func _drive() -> void:
	var main: Node = load("res://game/main.tscn").instantiate()
	add_child(main)
	for i in 20:
		await get_tree().process_frame
	Settings.put_base("world/start", 7)
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	for i in 90:
		await get_tree().process_frame
	var s: DriveSession = main.session
	check(s != null and s.hud._map != null and s.hud._map.visible, "the sat-nav is there")
	# In the biggest town near the start, where there is the most to write and to draw.
	var towns: Array = s.world.places.places_near(s.vehicle.global_position.x + s.world.origin_x, s.vehicle.global_position.z + s.world.origin_z, 15000.0)
	towns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["population"] > b["population"])
	print("  in %s, %d people" % [towns[0]["name"], towns[0]["population"]])
	s.vehicle.place(s.world.teleport(towns[0]["x"], towns[0]["z"]))
	s.driver.autodrive_on = true
	for i in 120:
		await get_tree().process_frame
	var here := s.nav.nearest_node(s.vehicle.global_position.x + s.world.origin_x + 6000.0, s.vehicle.global_position.z + s.world.origin_z)
	s.nav.go_to(here["cell"], here["name"], int(here["type"]))
	for i in 400:
		await get_tree().process_frame
		if s.hud._map.route != null:
			break
	var face: NavFace = s.hud._map
	check(face.route != null and face._says.has("turn") and absf(face.route.length - face._metres - s.nav.remaining) < 80.0, "a route is shown, as long as the navigator says")
	var air: Atmosphere = s.world.atmosphere
	var speed := air.time_speed
	var said := []
	for fast: float in [12.0, 0.0, 1.0]:
		air.time_speed = fast
		air.time_hours = 9.5
		face._read()
		said.append(face._says.get("arrive", ""))
	check(said[0] == "" and said[1] == "" and String(said[2]) > "09:30" and String(said[2]) < "10:30" and face._says.has("left"), "the time of arrival is only shown where a day lasts a real day: %s" % [said])
	air.time_speed = speed
	# Beside every picture the same sum is done, to know how fast the machine is just then: other things may be
	# running on it, and a thread that has to wait its turn makes the slowest pictures.
	var spent := PackedFloat32Array()
	var sums := PackedFloat32Array()
	var slow: Array = [] # [milliseconds, what on, the sum beside it]
	var writing := 0.0
	for i in 600:
		await get_tree().process_frame
		spent.append(face.spent)
		sums.append(_sum())
		slow.append([face.spent, face.spent_on.duplicate(), sums[-1]])
		writing += face.drawn() / 600.0
	spent.sort()
	sums.sort()
	var average := 0.0
	var usual := 0.0
	for i in 600:
		average += spent[i] / 600.0
		usual += sums[i] / 600.0
	var pace := maxf(usual / SUM, 1.0)
	var pace_slow := maxf(sums[593] / SUM, 1.0) # in the slowest pictures
	print("  sat-nav: %.2f ms a picture, %.2f in 99 of 100, %.2f at most, and %.2f for writing; the sum %.3f, %.3f and %.3f, pace of the machine %.1f, %.1f in the slowest" % [average, spent[593], spent[-1], writing, usual, sums[593], sums[-1], pace, pace_slow])
	slow.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for one: Array in slow.slice(0, 5):
		print("    slowest: %.2f ms; where on the way until %.2f, what to say %.2f, the map %.2f, the names %.2f; the sum beside it %.2f" % [one[0], one[1][0], one[1][1], one[1][2], one[1][3], one[2]])
	check(average < 0.5 * pace, "the sat-nav takes less than half a millisecond a picture")
	check(spent[593] < 1.5 * pace_slow, "and less than one and a half in 99 pictures of 100")
	main.open_drive_screen("map")
	var from := Time.get_ticks_msec()
	var m: MapScreen = main.overlay
	# How long a player waits for each, in seconds.
	var waits := {"way": INF, "place": INF, "all": INF}
	while Time.get_ticks_msec() - from < 20000.0 * pace and is_inf(waits.values().max()):
		await get_tree().process_frame
		var now := (Time.get_ticks_msec() - from) / 1000.0
		for part: String in waits:
			var there := m.route != null if part == "way" else (not m.panel.items.is_empty() if part == "place" else m._all_places)
			if is_inf(waits[part]) and there:
				waits[part] = now
	print("  after opening the map: the way in %.2f s, the first places in %.2f s, all %d in %.2f s" % [waits["way"], waits["place"], m.panel.items.size(), waits["all"]])
	check(waits["way"] < 0.5 * pace, "the map opens with the way on it")
	check(waits["place"] < 0.5 * pace, "and with places in its list")
	check(waits["all"] < 5.0 * pace, "and the list is complete within a few seconds")
	var was := m.mpp
	UiNav.press("menu_page_right")
	for i in 40:
		await get_tree().process_frame
	check(m.mpp < was * 0.8, "a button zooms in")
	UiNav.press("menu_x")
	for i in 5:
		await get_tree().process_frame
	UiNav.press("ui_down")
	for i in 5:
		await get_tree().process_frame
	check(m.panel.active and m.panel.chosen == 1, "the list is reached without a mouse")
	UiNav.press("ui_accept")
	for i in 60:
		await get_tree().process_frame
	check(not m.selected.is_empty() and m.to_world(m._cross()).distance_to(Vector2(m.selected["x"], m.selected["z"])) < 3.0 * m.mpp + 5.0, "picking from it goes there")
	m.panel.field.text = String(m.selected["name"]).left(4)
	m._fill()
	check(not m.panel.items.is_empty() and String(m.panel.items[0]["name"]).begins_with(String(m.selected["name"]).left(4)), "typing finds a place by its name")
	UiNav.press("ui_accept")
	for i in 200:
		await get_tree().process_frame
		if not s.nav.planning and s.nav.has_route and s.nav.dest_name != here["name"]:
			break
	check(s.nav.has_route and s.nav.dest_name != here["name"], "and the same button sets the route there")
	# With a mouse: one click picks, a second sets the route, and letting go picks nothing.
	s.nav.clear_route()
	await _fingers(m)
	m.motion.stop()
	await _far(m, s, pace)
	await _second_thoughts(m, s, pace)
	s.nav.clear_route()
	for click: Array in [[true, false], [false, false], [true, true], [false, false]]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = m._cross()
		e.pressed = click[0]
		e.double_click = click[1]
		m._gui_input(e)
	check(m.selected.is_empty() and s.nav.planning, "a double click sets a route and leaves nothing picked")
	for i in 200:
		await get_tree().process_frame
		if not s.nav.planning:
			break
	UiNav.press("ui_cancel")
	for i in 40:
		await get_tree().process_frame
	check(main.overlay == null and not get_tree().paused and not get_viewport().disable_3d, "and back to the drive")
	# Work is found in the list and taken from the map, but only starts once the drive goes on.
	main.open_drive_screen("map")
	m = main.overlay
	var acts := WorkingActivities.new()
	m.acts = acts
	m.panel.choose_kind(1)
	check(m.panel.items.size() == 1 and m.panel.items[0]["name"] == "Parcels", "work is in the list where it begins")
	m._select(m.panel.items[0])
	acts.work.why = "Needs a car or van"
	m._accept()
	check(main.overlay == m and acts.work.began.is_empty(), "work that cannot be taken is not")
	m._select(m.panel.items[0])
	acts.work.why = ""
	m._accept()
	var early := get_tree().paused and not acts.work.began.is_empty()
	for i in 60:
		await get_tree().process_frame
	check(not early and main.overlay == null and acts.work.began.get("title", "") == "Parcels", "and work that can be starts when the map has closed")
	acts.work.free()
	acts.free()
	main.queue_free()
	for i in 10:
		await get_tree().process_frame
