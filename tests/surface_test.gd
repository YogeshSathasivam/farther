extends Node
## Is the road smooth to drive on? Follows roads in several kinds of country, feeling
## the solid surface under a wheel every quarter metre, and looks for steps, kinks,
## too much cross-slope, and ledges between road, shoulder and land.
##   godot --headless --path . res://tests/surface_test.tscn [-- --seed=7]

const REACH := 420.0 # metres felt either side of the start, all of it close enough to be solid
const STEP := 0.25

var failures := 0
var world: World
var _felt := "" # what the last touch landed on


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## The ground under a tyre. A thin ray can slip through the hairline between two pieces of
## road, which no wheel does, so where it lands on the land below, or on nothing, one a little
## aside decides.
func _feel(x: float, z: float, from_y: float) -> float:
	var y := _ray(x, z, from_y)
	if is_nan(y):
		# Exactly along the seam of two pieces a ray may slip through. So close beside it even a steep
		# road is as high as here. (On a bridge or in a tunnel there is no land below.)
		return _ray(x + 0.003, z + 0.003, from_y)
	if _felt.contains("/Terrain/"):
		var first := _felt
		var beside := _ray(x + 0.02, z + 0.02, from_y)
		if not is_nan(beside) and beside > y + 0.05 and beside < y + 0.4 and not _felt.contains("/Terrain/"):
			# On a steep road two centimetres aside is higher or lower: the middle of both sides is not.
			var road := _felt
			var across := _ray(x - 0.02, z - 0.02, from_y)
			if not is_nan(across) and absf(across - beside) < 0.02 and not _felt.contains("/Terrain/"):
				beside = (beside + across) * 0.5
			_felt = road
			return beside
		_felt = first
	return y


func _ray(x: float, z: float, from_y: float) -> float:
	var space := world.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y + 1.5, z), Vector3(x, from_y - 4.0, z), 1)
	var hit := space.intersect_ray(q)
	_felt = str((hit["collider"] as Node).get_path()) if not hit.is_empty() else ""
	return (hit["position"] as Vector3).y if not hit.is_empty() else NAN


## Is there one of these within a few samples along the road?
func _near(c: RoadCursor, what: String, reach: int) -> bool:
	var list: PackedByteArray = c.data()[what]
	for i in range(maxi(int(c.idx) - reach, 0), mini(int(c.idx) + reach + 2, list.size())):
		if list[i] == 1:
			return true
	return false


func _place(p: Vector3) -> String:
	return "%.1f, %.1f" % [p.x + world.origin_x, p.z + world.origin_z]


func _run() -> void:
	world = World.new()
	world.options = {"start": 0, "seed": int(Args.number("seed", 20261224.0))}
	world.sync_loading = true
	get_tree().root.add_child(world)
	for start: int in [0, 1, 2, 4, 5, 7]:
		world.options["start"] = start
		var xf := world.get_spawn()
		var wx := xf.origin.x + world.origin_x
		var wz := xf.origin.z + world.origin_z
		var hit := world.gen.nearest_road(wx, wz, 50.0)
		world.focus_x = wx
		world.focus_z = wz
		for i in 3:
			world.settle()
			await get_tree().physics_frame
			await get_tree().physics_frame
		_follow(start, hit)
	print("SURFACE TEST PASSED" if failures == 0 else "SURFACE TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _follow(start: int, hit: Dictionary) -> void:
	var c := RoadCursor.new()
	c.roads = world.roads
	c.key = hit["key"]
	c.idx = float(hit["index"])
	var middle := c.along()
	var hw := c.half_width()
	var worst_kick := 0.0 # change of slope over a quarter metre, as a share
	var kick_sum := 0.0
	var worst_cross := 0.0
	var worst_step := 0.0
	var kick_at := ""
	var step_at := ""
	var missing := 0
	var n := 0
	var longest: float = c.lengths()[c.count() - 1]
	for side: float in [0.5, -0.5]:
		var ys: Array[float] = []
		var met: Array[String] = []
		var s := maxf(middle - REACH, 30.0)
		c.set_along(s)
		while s < minf(middle + REACH, longest - 30.0):
			c.set_along(s)
			var p := c.point()
			var t := c.tangent()
			var right := Vector3(-t.z, 0.0, t.x)
			var at := p + right * (hw * side)
			var y := _feel(at.x, at.z, p.y)
			if is_nan(y):
				missing += 1
			else:
				ys.append(y)
				met.append(_felt)
				var k := ys.size()
				if k >= 3:
					var kick := absf(ys[k - 1] - 2.0 * ys[k - 2] + ys[k - 3]) / STEP
					if kick > worst_kick:
						worst_kick = kick
						kick_at = "%s, on %s after %s" % [_place(p), met[k - 2].get_slice("/", 4), met[k - 3].get_slice("/", 4)]
					kick_sum += kick * kick
					n += 1
			# Every ten metres, look across: slope of the lane, and ledges out to the grass.
			if fposmod(s, 10.0) < STEP and side > 0.0:
				var a := _feel(p.x + right.x * hw * 0.2, p.z + right.z * hw * 0.2, p.y)
				var b := _feel(p.x + right.x * hw * 0.8, p.z + right.z * hw * 0.8, p.y)
				if not is_nan(a) and not is_nan(b):
					worst_cross = maxf(worst_cross, absf(b - a) / (hw * 0.6))
				# As far as a car can get: up to the parapet of a bridge, or the kerb in a tunnel.
				var room := hw + 4.0
				if _near(c, "bridge", 3):
					room = hw + 1.2
				elif _near(c, "tunnel", 2):
					room = hw + 0.2
				for way: float in [1.0, -1.0]:
					var last := NAN
					var before := NAN
					var under := ""
					var d := hw - 0.5
					while d < room:
						var y2 := _feel(p.x + right.x * d * way, p.z + right.z * d * way, p.y)
						# A steady bank is not a ledge: look for a sudden change of height.
						if not is_nan(before) and not is_nan(last) and not is_nan(y2):
							var ledge := absf(y2 - 2.0 * last + before)
							if ledge > worst_step:
								worst_step = ledge
								step_at = "%s, %.1f m from the middle, %.0f mm, bridge %s, on %s after %s" % [_place(p), d * way, ledge * 1000.0, c.on_bridge(), _felt.get_slice("/", 3), under]
						under = _felt.get_slice("/", 3)
						before = last
						last = y2
						d += 0.1
			s += STEP
	print("start %d, class %d road: worst change of slope %.2f %% in a quarter metre, typical %.3f %%, cross-slope up to %.1f %%, biggest ledge %.0f mm per 10 cm" % [start, c.road_class(), worst_kick * 100.0, sqrt(kick_sum / maxf(n, 1)) * 100.0, worst_cross * 100.0, worst_step * 1000.0])
	check(missing == 0, "solid all the way (%d gaps)" % missing)
	# Nobody does 200 km/h on a gravel track with bends: a millimetre more is allowed there.
	var allowed := 0.01 if c.road_class() == 2 else 0.006
	check(worst_kick < allowed, "no kinks a wheel would feel (the worst at %s)" % kick_at)
	check(worst_cross <= 0.081, "cross-slope: at most 2 % crown and 6 % banking")
	check(worst_step < 0.06, "no ledge at the road's edge (the foot of a cutting is the sharpest allowed; the worst at %s)" % step_at)
