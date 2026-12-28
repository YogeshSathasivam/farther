extends SceneTree
## Do parked cars stand on the ground? Puts every kind of car on every parking place of several towns, by the
## kerb, on car parks and in drives, and measures the gap under each wheel to what is really drawn there. And do
## the drives of houses lie on the ground and reach the road?
##   godot --headless --path . -s tests/parked_test.gd [-- --seed=7 --list]

const CARS := ["hatchback", "supercar", "coupe", "pickup", "sedan_ev"]
const GAP := 0.02 # a wheel may be this far off the ground, metres

var failures := 0
var ended := false
var country: Array = [] # open roads: triangles, place, room
var lands := {} # square of land or streets -> its triangles


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	var seeds: Array = [int(Args.number("seed", 0.0))] if Args.has("seed") else [20261224, 7]
	for s: int in seeds:
		var gen := WorldGen.new()
		gen.set_seed(s)
		var places := Places.new(gen)
		var cells := {}
		for type: int in [3, 2, 1]:
			for reach: float in [6000.0, 12000.0, 24000.0]:
				var near: Array = places.places_near(0.0, 0.0, reach).filter(func(p: Dictionary) -> bool: return int(p["type"]) == type)
				if not near.is_empty():
					cells.get_or_add(Vector2i(floori(float(near[0]["x"]) / Places.CELL), floori(float(near[0]["z"]) / Places.CELL)), near[0]["name"])
					break
		for cell: Vector2i in cells:
			lands.clear()
			_cell(gen, places, cell, "%d, %s" % [s, cells[cell]])
	ended = true
	print("PARKED TEST PASSED" if failures == 0 else "PARKED TEST FAILED (%d)" % failures)
	quit(0 if failures == 0 else 1)


func _process(_dt: float) -> bool:
	if not ended:
		print("PARKED TEST FAILED: it did not come to its end")
		quit(1)
	return true


func _cell(gen: WorldGen, places: Places, cell: Vector2i, name: String) -> void:
	var d := places.cell(cell)
	var roads := {}
	for n: int in d["roads"]:
		roads[Vector3i(cell.x, cell.y, n)] = gen.get_road(cell.x, cell.y, n)
	country.clear()
	var plan := TownPlan.sort_cell(gen, d, roads, 1.0)
	var all := Rect2(Vector2(plan.keys()[0]) * TownPlan.TILE, Vector2.ONE * TownPlan.TILE)
	for at: Vector2i in plan:
		all = all.merge(Rect2(Vector2(at) * TownPlan.TILE, Vector2.ONE * TownPlan.TILE))
	# Open roads beside which houses stand, those that belong to the cells around as well.
	for k in 72:
		var key := Vector3i(cell.x + k % 3 - 1, cell.y + k / 3 % 3 - 1, k / 9)
		var r := gen.get_road(key.x, key.y, key.z)
		if not r.get("exists", false) or r.get("in_town", false):
			continue
		var n: int = (r["y"] as PackedFloat32Array).size()
		for i in range(0, n - 1, 40):
			var here := TownPlan.road_at(r, mini(i + 20, n - 1))
			if not all.grow(400.0).has_point(Vector2(here["x"], here["z"])):
				continue
			var c := gen.build_road_section(key.x, key.y, key.z, i, mini(i + 40, n - 1), 1)
			if not c.is_empty():
				country.append(_drawn(c))
	var wanted := 0
	var stood := 0
	var bad: Array = []
	var worst := 0.0
	var tilted := 0
	var drives := 0
	var short: Array = []
	var off: Array = []
	var told := 0
	var looked := 0
	var steepest := 1.0
	var steep_at := ""
	var other: Array = []
	var slowest := 0
	for at: Vector2i in plan:
		var ox := (at.x + 0.5) * TownPlan.TILE
		var oz := (at.y + 0.5) * TownPlan.TILE
		var t := Time.get_ticks_usec()
		var made := TownPieces.build([plan[at]], ox, oz, 0, gen)
		slowest = maxi(slowest, Time.get_ticks_usec() - t)
		var far := TownPieces.build([plan[at]], ox, oz, 1, gen)
		if far["stands"].size() != made["stands"].size():
			other.append(at)
		var kit := _mesh((made["solid"] as ArrayMesh).get_faces() if made["solid"] != null else PackedVector3Array())
		wanted += (made["cars"] as PackedFloat32Array).size() / 6
		for s: Array in made["stands"]:
			stood += 1
			var basis: Basis = s[3]
			tilted += 1 if basis.y.y < 0.9998 else 0
			if Args.has("profile") and basis.y.y < steepest:
				steepest = basis.y.y
				steep_at = "%.1f,%.1f on the kit's paving %s" % [s[0], s[2], _top(kit, Vector3(float(s[0]) - ox, s[1], float(s[2]) - oz)) > -1e8]
			var from := Vector3(float(s[0]) - ox, s[1], float(s[2]) - oz)
			for id: String in CARS:
				var spec: Dictionary = VehicleSpecs.SPECS[id]
				for axle: Dictionary in VehicleSpecs.axles(spec):
					for side: float in [-0.5, 0.5]:
						var wheel := from + basis * Vector3(float(axle["track"]) * side, 0.0, axle["z"])
						var under := maxf(_top(kit, wheel), _land(gen, cell, ox + wheel.x, wheel.y, oz + wheel.z))
						var gap := wheel.y - under
						worst = maxf(worst, absf(gap))
						if absf(gap) > GAP and (bad.is_empty() or bad[-1][0] != s):
							if Args.has("profile") and bad.size() < 4:
								var at_wheel := PackedVector3Array([wheel])
								print("CAR %s at %.1f %.1f, wheel %.1f %.1f: gap %.3f, kit %.3f, land %.3f, as worked out %.3f, surface %s" % [id, s[0], s[2], ox + wheel.x, oz + wheel.z, gap, _top(kit, wheel) - wheel.y, _land(gen, cell, ox + wheel.x, wheel.y, oz + wheel.z) - wheel.y, gen.drawn_heights(at_wheel, ox, oz)[0] - wheel.y, gen.surface_at(ox + wheel.x, oz + wheel.z)])
							bad.append([s, id, snappedf(gap, 0.001), "kit %.2f land %.2f" % [_top(kit, wheel) - wheel.y, under - wheel.y], "at %.1f %.1f" % [s[0], s[2]]])
		var way: PackedFloat32Array = made["drives"]
		for i in range(0, way.size(), 6):
			drives += 1
			var before := off.size() + short.size()
			var a := Vector3(way[i], way[i + 1], way[i + 2])
			var b := Vector3(way[i + 3], way[i + 4], way[i + 5])
			var road := gen.surface_at(ox + b.x, oz + b.z)
			if absf(b.y - _land(gen, cell, ox + b.x, b.y, oz + b.z)) > 0.03 or road[1] < 0.0:
				short.append([Vector2(ox + b.x, oz + b.z).snapped(Vector2.ONE * 0.1), snappedf(b.y - _land(gen, cell, ox + b.x, b.y, oz + b.z), 0.01)])
			var out := (b - a) / maxi(1, int(a.distance_to(b)))
			var right := Vector3(-out.z, 0.0, out.x).normalized() * 1.35
			for k in range(3, int(a.distance_to(b))):
				looked += 3
				for e: float in [-1.0, 0.0, 1.0]:
					var p := a + out * k + right * e
					var land := _land(gen, cell, ox + p.x, p.y, oz + p.z)
					var over := _top(kit, Vector3(p.x, land + 0.3, p.z)) - land
					if over < -0.005 or over > 0.68:
						off.append([Vector2(ox + p.x, oz + p.z).snapped(Vector2.ONE * 0.1), snappedf(over, 0.01)])
			if Args.has("profile") and told < 8 and off.size() + short.size() > before:
				told += 1
				var line := ""
				for k in range(maxi(0, int(a.distance_to(b) * 4.0) - 16), int(a.distance_to(b) * 4.0) + 6):
					var p := a + (b - a).normalized() * k * 0.25
					var land := _land(gen, cell, ox + p.x, p.y, oz + p.z)
					line += "%.2f:%.2f/%.2f/%d " % [k * 0.25 - a.distance_to(b), _top(kit, Vector3(p.x, land + 0.3, p.z)) - b.y, land - b.y, gen.surface_at(ox + p.x, oz + p.z)[0]]
				print("PROFILE after %d %d, to %.1f %.1f: kit/land/surface " % [off.size(), short.size(), ox + b.x, oz + b.z], line)
	if Args.has("profile"):
		print("STEEPEST %.1f degrees at %s" % [rad_to_deg(acos(steepest)), steep_at])
	check(bad.is_empty() and stood > wanted / 2, "%s: of %d places %d are flat enough, %d of them on a slope, and the worst wheel is %.1f cm off%s" % [name, wanted, stood, tilted, worst * 100.0, "" if bad.is_empty() else "; %d are wrong, as %s" % [bad.size(), bad.slice(0, 5 if not Args.has("list") else 60).map(func(b: Array) -> Array: return b.slice(1))]])
	check(short.is_empty() and off.size() <= looked / 100, "%s: %d drives, %d end off the road%s and %d of %d places on them are over or under the ground%s" % [name, drives, short.size(), "" if short.is_empty() else " %s" % [short.slice(0, 4)], off.size(), looked, "" if off.is_empty() else " %s" % [off.slice(0, 5)]])
	check(other.is_empty(), "%s: the same cars from far away, slowest square %.0f ms %s" % [name, slowest / 1000.0, other.slice(0, 3)])


## Triangles, place and room of a piece of the world.
func _drawn(c: Dictionary) -> Array:
	var v: PackedVector3Array = c["vertices"]
	var faces := PackedVector3Array()
	var room := Rect2(v[0].x, v[0].z, 0.0, 0.0)
	for i: int in c["indices"]:
		faces.append(v[i])
		room = room.expand(Vector2(v[i].x, v[i].z))
	return [_mesh(faces), c["origin_x"], c["origin_z"], room]


func _mesh(faces: PackedVector3Array) -> TriangleMesh:
	var m := TriangleMesh.new()
	return m if not faces.is_empty() and m.create_from_faces(faces) else null


## The first thing under a point just over it.
func _top(m: TriangleMesh, p: Vector3) -> float:
	if m == null:
		return -1e9
	var hit := m.intersect_ray(p + Vector3(0.0, 0.4, 0.0), Vector3.DOWN)
	return -1e9 if hit.is_empty() else float((hit["position"] as Vector3).y)


## The land and the streets as they are drawn.
func _land(gen: WorldGen, cell: Vector2i, x: float, y: float, z: float) -> float:
	var best := -1e9
	var id := Vector2i(floori(x / 128.0), floori(z / 128.0))
	if not lands.has(id):
		lands[id] = _drawn(gen.build_chunk(0, id.x, id.y, false))
	var near: Array = [lands[id]]
	for dz in range(-1, 2): # a street belongs to the tile its middle lies in, and reaches into the next
		for dx in range(-1, 2):
			var tile := Vector3i(floori(x / 256.0) + dx, floori(z / 256.0) + dz, 1)
			if not lands.has(tile):
				var c := gen.build_street_tile(cell.x, cell.y, tile.x, tile.y, 0, 1.0)
				var faces: PackedVector3Array = c.get("faces", PackedVector3Array())
				var room := Rect2(faces[0].x, faces[0].z, 0.0, 0.0) if not faces.is_empty() else Rect2()
				for v in faces:
					room = room.expand(Vector2(v.x, v.z))
				lands[tile] = [_mesh(faces), c.get("origin_x", 0.0), c.get("origin_z", 0.0), room]
			near.append(lands[tile])
	for part: Array in near + country:
		if part.size() > 3 and not (part[3] as Rect2).has_point(Vector2(x - float(part[1]), z - float(part[2]))):
			continue
		best = maxf(best, _top(part[0], Vector3(x - float(part[1]), y, z - float(part[2]))))
	return best
