extends Node
## Drives through a tunnel unattended and checks the way is open, the floor is
## whole, and the world knows the car is inside. And in a few worlds, that no
## ground hangs in the mouth of any tunnel, neither drawn nor solid, that no plant grows
## in it, and that the hill over it is whole: the ground is open at the mouths and nowhere else.
##   godot --headless --fixed-fps 30 --path . res://tests/tunnel_test.tscn [-- --seeds=1,2]

const SEEDS := "1,2,3,7,11,42"
const DEEP := 7 # samples of the road, 6 m each, looked at from the mouth inwards

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## The nearest tunnel to the middle of the world with open road before and after it, and not too long
## to drive through: [road data, first sample, last sample].
func _find(gen: WorldGen) -> Array:
	var best: Array = []
	var near := INF
	for cj in range(-8, 9):
		for ci in range(-8, 9):
			for dir in 4:
				if not gen.has_road(ci, cj, dir):
					continue
				var d := gen.get_road(ci, cj, dir)
				for run: Array in Tunnels.runs(d):
					var far := Vector2(ci, cj).length()
					if far < near and run[0] > 20 and run[1] < (d["tunnel"] as PackedByteArray).size() - 20 and run[1] - run[0] < 160:
						near = far
						best = [d, run[0], run[1]]
	return best


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": 0})
	var world: World = session.world
	world.sync_loading = true
	var v: Vehicle = session.vehicle
	var found := _find(world.gen)
	check(not found.is_empty(), "there is a tunnel in the world")
	if not found.is_empty():
		for way in 2:
			await _through(session, world, v, found, way)
	for s in Args.text("seeds", SEEDS).split(","):
		_mouths(int(s))
	print("TUNNEL TEST PASSED" if failures == 0 else "TUNNEL TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _through(session: DriveSession, world: World, v: Vehicle, found: Array, way: int) -> void:
	var d: Dictionary = found[0]
	var pts: PackedFloat64Array = d["points"]
	var first: int = int(found[1]) - 14 if way == 0 else int(found[2]) + 14
	var last: int = int(found[2]) + 10 if way == 0 else int(found[1]) - 10
	var step := 1 if way == 0 else -1
	var facing := Vector3(pts[(first + step) * 2] - pts[first * 2], 0.0, pts[(first + step) * 2 + 1] - pts[first * 2 + 1])
	v.place(world.teleport(pts[first * 2], pts[first * 2 + 1], facing))
	world.settle()
	session.driver.active = false
	v.in_handbrake = 0.0
	var falls := world.falls
	var most := 0.0
	var bump := 0.0
	var off := 0.0
	var out := false
	var slowest := 1e9
	var slow_at := Vector3.ZERO
	check(world.space_at(v.global_position) < 0.05, "in the open before the mouth")
	for i in (int(found[2]) - int(found[1]) + 60) * 6 / 15 * Engine.physics_ticks_per_second:
		# Held to the right-hand lane at 72 km/h, so that only the floor and walls are under test.
		var wx := v.global_position.x + world.origin_x
		var wz := v.global_position.z + world.origin_z
		var hit := world.gen.nearest_road(wx, wz, 60.0)
		if not hit["found"]:
			check(false, "stayed near the road (lost it at %.0f, %.0f, %.0f after %d m)" % [wx, v.global_position.y, wz, i * 20 / Engine.physics_ticks_per_second])
			break
		var t := Vector3(float(hit["tx"]), 0.0, float(hit["tz"]))
		if t.dot(-v.global_basis.z) < 0.0:
			t = -t
		var right := Vector3(-t.z, 0.0, t.x)
		var lane := Vector3(float(hit["x"]) - wx, 0.0, float(hit["z"]) - wz) + right * float(d["half_width"]) * 0.5
		v.linear_velocity = Vector3(0.0, v.linear_velocity.y, 0.0) + t * 20.0 + right * lane.dot(right) * 2.0
		v.angular_velocity.y = v.global_basis.z.cross(-t).y * -4.0 * -1.0
		await get_tree().physics_frame
		if v.linear_velocity.length() < slowest:
			slowest = v.linear_velocity.length()
			slow_at = Vector3(v.global_position.x + world.origin_x, v.global_position.y, v.global_position.z + world.origin_z)
		var inside := world.space_at(v.global_position)
		most = maxf(most, inside)
		if inside > 0.2:
			bump = maxf(bump, absf(v.linear_velocity.y - t.y))
			off = maxf(off, absf(v.global_position.y - world.gen.height(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)))
		if Vector2(pts[last * 2] - wx, pts[last * 2 + 1] - wz).length() < 14.0:
			out = true
			break
	check(out, "came out at the other end (way %d, %d m)" % [way + 1, (int(found[2]) - int(found[1])) * 6])
	check(most > 0.98, "the world knew the car was inside (%.2f)" % most)
	check(world.space_at(v.global_position) < 0.05, "and in the open again after")
	check(world.falls == falls, "never fell through the floor")
	check(off < 1.6, "stayed on the floor (at most %.2f m above it)" % off)
	check(slowest > 12.0, "nothing stood in the way (slowest %.0f km/h, at %.1f, %.1f, %.1f)" % [slowest * 3.6, slow_at.x, slow_at.y, slow_at.z])


## Looks at the ground round every mouth near the middle of a world, of country roads and of motorways.
func _mouths(s: int) -> void:
	var gen := WorldGen.new()
	gen.seed = s
	var mouths := 0
	var wide := 0
	var bad := {"drawn": 0, "drawn from afar": 0, "solid": 0, "planted": 0}
	var torn := 0
	for cj in range(-4, 5):
		for ci in range(-4, 5):
			for dir: int in gen.get_cell(ci, cj)["roads"]:
				var d := gen.get_road(ci, cj, dir)
				var last := (d["tunnel"] as PackedByteArray).size() - 1
				for run: Array in Tunnels.runs(d):
					var hole := _torn(gen, d, run)
					if hole != Vector3.INF:
						torn += 1
						if torn <= 3:
							print("    seed %d road %d,%d,%d: a hole in the hill over it at %s" % [s, ci, cj, dir, hole])
					for way: int in [1, -1]:
						var at: int = run[0] if way == 1 else run[1]
						if int(d["kind"]) == 2 and (at == 0 or at == last):
							continue # it goes on in the next length of motorway
						mouths += 1
						wide += int(int(d["kind"]) == 2)
						var in_it := _in_mouth(gen, d, at, way, int(run[1]) - int(run[0]))
						for kind: String in in_it:
							bad[kind] += 1
							if int(bad[kind]) <= 3:
								print("    seed %d road %d,%d,%d sample %d: ground %s in the opening at %s" % [s, ci, cj, dir, at, kind, in_it[kind]])
	check(mouths > 0, "seed %d has tunnels to look at (%d mouths, %d of them of motorways)" % [s, mouths, wide])
	for kind: String in bad:
		check(bad[kind] == 0, "seed %d: no ground %s in the opening of a tunnel (%d mouths)" % [s, kind, bad[kind]])
	check(torn == 0, "seed %d: the ground over every tunnel is whole (%d are not)" % [s, torn])


## A place over a tunnel, away from its mouths, where the ground is left open; or INF. Drawn and solid alike.
func _torn(gen: WorldGen, d: Dictionary, run: Array) -> Vector3:
	var pts: PackedFloat64Array = d["points"]
	var room := float(d["half_width"]) + 12.0
	for lod in 2:
		var size := 128.0 * (1 << lod)
		var chunks: Dictionary = {}
		for i in range(int(run[0]), int(run[1]) + 1, 2):
			for c in 4:
				chunks[Vector2i(floori((pts[i * 2] + (c % 2 - 0.5) * room * 2.0) / size), floori((pts[i * 2 + 1] + (c / 2 - 0.5) * room * 2.0) / size))] = true
		for c: Vector2i in chunks:
			var got := gen.build_chunk(lod, c.x, c.y, lod == 0)
			var verts: PackedVector3Array = got["vertices"]
			var faces: PackedInt32Array = got["indices"]
			var side := 65
			while side > 2 and (verts[side - 1].x < size - 0.01 or verts[side - 1].z > 0.01):
				side -= 1
			var step := size / (side - 1)
			var holes := PackedInt32Array()
			for f in range(0, mini(faces.size(), (side - 1) * (side - 1) * 6), 6):
				if faces[f] == faces[f + 1]:
					holes.append(faces[f])
			if lod == 0:
				var heights: PackedFloat32Array = got["heights"]
				for i in heights.size():
					if is_nan(heights[i]):
						holes.append(i)
			for h in holes:
				var p := Vector2(c.x * size + verts[h].x, c.y * size + verts[h].z)
				var best := INF
				var at := 0
				for i in range(int(run[0]), int(run[1]) + 1):
					var far := p.distance_squared_to(Vector2(pts[i * 2], pts[i * 2 + 1]))
					if far < best:
						best = far
						at = i
				if best < room * room and mini(at - int(run[0]), int(run[1]) - at) * 6.0 > step * 1.5 + 3.0:
					return Vector3(p.x, verts[h].y, p.y)
	return Vector3.INF


## The kinds of ground found inside the tubes behind one mouth, each with a place where it is.
func _in_mouth(gen: WorldGen, d: Dictionary, mouth: int, way: int, length: int) -> Dictionary:
	var out: Dictionary = {}
	for pipe: Array in Tunnels.tubes(d):
		out.merge(_in_tube(gen, d, mouth, way, length, pipe))
	return out


func _in_tube(gen: WorldGen, d: Dictionary, mouth: int, way: int, length: int, pipe: Array) -> Dictionary:
	var out: Dictionary = {}
	var pts: PackedFloat64Array = d["points"]
	var tube: Array[Vector3] = []
	var from := Vector2(pts[mouth * 2], pts[mouth * 2 + 1])
	for k in mini(DEEP, length) + 1:
		var n := mouth + k * way
		var at := TownBuilder.road_at(d, float(n))
		var aside := float(pipe[0])
		tube.append(Vector3(pts[n * 2] - pts[mouth * 2] - float(at["tz"]) * aside, float(at["y"]) + float(at["bank"]) * aside, pts[n * 2 + 1] - pts[mouth * 2 + 1] + float(at["tx"]) * aside))
	var wide := float(pipe[1]) + 1.9
	var grown := _grown(gen, from, tube, wide)
	if grown != Vector3.INF:
		out["planted"] = grown
	for lod in 2:
		var size := 128.0 * (1 << lod)
		var chunks: Dictionary = {}
		for t in tube:
			for c in 4:
				chunks[Vector2i(floori((pts[mouth * 2] + t.x + (c % 2 - 0.5) * 16.0) / size), floori((pts[mouth * 2 + 1] + t.z + (c / 2 - 0.5) * 16.0) / size))] = true
		for c: Vector2i in chunks:
			var got := gen.build_chunk(lod, c.x, c.y, lod == 0)
			var away := Vector3(c.x * size - pts[mouth * 2], 0.0, c.y * size - pts[mouth * 2 + 1])
			for part: String in ["indices", "indices_far"]:
				var hit := _hangs(got["vertices"], got[part], away, tube, wide)
				if hit != Vector3.INF:
					out["drawn" if part == "indices" else "drawn from afar"] = Vector3(hit.x + from.x, hit.y, hit.z + from.y)
			if lod == 0:
				var heights: PackedFloat32Array = got["heights"]
				var side := roundi(sqrt(heights.size()))
				var step := size / (side - 1)
				var solid := PackedVector3Array()
				var faces := PackedInt32Array()
				for i in side * side:
					solid.append(Vector3(i % side * step, heights[i], i / side * step))
					if i % side < side - 1 and i / side < side - 1 and not is_nan(heights[i] + heights[i + 1] + heights[i + side] + heights[i + side + 1]):
						faces.append_array([i, i + 1, i + side, i + 1, i + side + 1, i + side])
				var hit := _hangs(solid, faces, away, tube, wide)
				if hit != Vector3.INF:
					out["solid"] = Vector3(hit.x + from.x, hit.y, hit.z + from.y)
	return out


## Where grass or a plant has its root inside the tube, or INF.
func _grown(gen: WorldGen, from: Vector2, tube: Array[Vector3], wide: float) -> Vector3:
	var box := Rect2(tube[0].x, tube[0].z, 0.0, 0.0)
	for t in tube:
		box = box.expand(Vector2(t.x, t.z))
	box = box.grow(wide)
	box.position += from
	for gz in range(floori(box.position.y / 16.0), floori(box.end.y / 16.0) + 1):
		for gx in range(floori(box.position.x / 16.0), floori(box.end.x / 16.0) + 1):
			var rows := gen.build_grass(gx, gz, 16.0, 0.5)
			for i in range(0, rows.size(), 16):
				var p := Vector3(gx * 16.0 + rows[i + 3] - from.x, rows[i + 7], gz * 16.0 + rows[i + 11] - from.y)
				if _inside(p + Vector3.UP * 0.6, tube, wide): # it is as bad on the road as in the air
					return Vector3(p.x + from.x, p.y, p.z + from.y)
	for iz in range(floori(box.position.y / 128.0), floori(box.end.y / 128.0) + 1):
		for ix in range(floori(box.position.x / 128.0), floori(box.end.x / 128.0) + 1):
			for one: Array in gen.build_plants(0, ix, iz)["near"]:
				var rows: PackedFloat32Array = one[4]
				var middle := Vector2(ix * 128.0 + (int(one[2]) + 0.5) * 64.0, iz * 128.0 + (int(one[3]) + 0.5) * 64.0) - from
				for i in range(0, rows.size(), 16):
					var p := Vector3(middle.x + rows[i + 3], rows[i + 7], middle.y + rows[i + 11])
					if _inside(p + Vector3.UP * 0.6, tube, wide):
						return Vector3(p.x + from.x, p.y, p.z + from.y)
	return Vector3.INF


## The first point of these triangles that lies inside the tube, or INF.
func _hangs(points: PackedVector3Array, faces: PackedInt32Array, away: Vector3, tube: Array[Vector3], wide: float) -> Vector3:
	var box := AABB(tube[0], Vector3.ZERO)
	for t in tube:
		box = box.expand(t)
	box = box.grow(wide + 6.0)
	for f in range(0, faces.size(), 3):
		if faces[f] == faces[f + 1]:
			continue
		var a := points[faces[f]] + away
		if a.x < box.position.x or a.x > box.end.x or a.z < box.position.z or a.z > box.end.z:
			continue
		var b := points[faces[f + 1]] + away
		var c := points[faces[f + 2]] + away
		if maxf(a.y, maxf(b.y, c.y)) < box.position.y or minf(a.y, minf(b.y, c.y)) > box.end.y:
			continue
		var fine := clampi(ceili(maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) / 0.6), 1, 24)
		for i in fine + 1:
			for j in fine + 1 - i:
				var p := a + (b - a) * (float(i) / fine) + (c - a) * (float(j) / fine)
				if _inside(p, tube, wide):
					return p
	return Vector3.INF


## Whether a point is in the air of the tube: over its floor and walkways, under its arch, between its walls.
func _inside(p: Vector3, tube: Array[Vector3], wide: float) -> bool:
	for k in tube.size() - 1:
		var on := Vector2(tube[k + 1].x - tube[k].x, tube[k + 1].z - tube[k].z)
		var to := Vector2(p.x - tube[k].x, p.z - tube[k].z)
		var t := to.dot(on) / on.length_squared()
		if t < 0.0 or t > 1.0:
			continue
		var side := absf(to.cross(on)) / on.length()
		var up := p.y - lerpf(tube[k].y, tube[k + 1].y, t)
		if side > wide - 0.3 or up < 0.6:
			continue
		if up < Tunnels.WALL or pow(side / (wide - 0.3), 2.0) + pow((up - Tunnels.WALL) / (Tunnels.CROWN - Tunnels.WALL - 0.3), 2.0) < 1.0:
			return true
	return false
