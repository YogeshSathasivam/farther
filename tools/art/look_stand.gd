extends Node
## Do the wheels stand on the road that is drawn? Measures the gap below every wheel in millimetres, standing and
## at speed, for the player's vehicle, traffic and trailers, and takes pictures from the side at wheel height.
##   tools/godot_run.sh 300 --windowed --resolution 1100x620 res://tools/art/look_stand.tscn -- --quit=290 --out=/path/prefix [--vehicles=coupe,bus|all] [--in=noon,grey,rain,snow,night] [--start=5] [--no-pictures] [--preset=high] [--moving --seconds=60 --near=x,z --pictures=12 --lean]

# hour, weather, wet, snow lying
const KINDS := {
	"noon": [13.0, "fair", 0.0, 0.0], "grey": [13.0, "overcast", 0.0, 0.0], "rain": [13.0, "rain", 1.0, 0.0],
	"snow": [13.0, "snow", 0.0, 1.0], "night": [23.5, "fair", 0.0, 0.0],
}

var _shapes := {} # mesh -> TriangleMesh
var world: World


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	var all := Args.text("vehicles", "coupe")
	var ids: PackedStringArray = PackedStringArray(VehicleSpecs.ORDER) if all == "all" else all.split(",")
	Settings.sandbox = true
	Settings.put("traffic/density", 1.0 if Args.has("moving") else 0.0)
	Settings.put("graphics/preset", Args.text("preset", "high"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": ids[0], "seed": 20261224, "start": int(Args.number("start", 5)), "time": 13.0, "weather": "fair", "season": "summer"})
	session.hud.hidden_for_photo = true
	world = session.world
	var a := world.atmosphere
	a.dynamic_weather = false
	a.time_speed = 0.0
	var until := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < until and not world.is_ready():
		await get_tree().process_frame
	var home := session.vehicle.global_transform
	_traffic(home)
	if Args.has("moving"):
		await _moving()
		get_tree().quit(0)
		return
	var cam := Camera3D.new()
	cam.fov = 38.0
	add_child(cam)
	for id: String in ids:
		if id != session.vehicle.spec_id:
			session.spawn_vehicle(id, home)
		var v: Vehicle = session.vehicle
		session.driver.active = false
		session.driver.set_physics_process(false)
		v.frozen_input = false
		v.in_handbrake = 1.0
		await _ticks(180)
		print("%s stands: %s mm" % [id, _gaps(session)])
		for kind: String in Args.text("in", "noon,grey,rain,snow,night").split(","):
			var k: Array = KINDS[kind]
			a.time_hours = k[0]
			a.weather = k[1]
			a.state = Atmosphere.STATES[k[1]].duplicate()
			a.attributes.auto_exposure_speed = 12.0
			for i in 60:
				world.wetness = k[2]
				world.snow_cover = k[3]
				await get_tree().process_frame
			print("%s %s: %s mm" % [id, kind, _gaps(session)])
			if Args.has("no-pictures"):
				continue
			var b := v.global_transform.basis.orthonormalized()
			var half := float(v.spec["length"]) * 0.5
			var mid := v.global_transform * Vector3(0.0, 0.0, VehicleSpecs.body_middle(v.spec))
			for view: String in Args.text("views", "side,wheel,back").split(","):
				var from := mid + b.x * (half * 1.75 + 1.6) + Vector3.UP * 0.55
				var to := mid + Vector3.UP * 0.5
				if view == "chase": # as the player sees it most of the time
					session.rig.set_mode(0)
					session.rig.snap()
					session.rig.camera.current = true
					for i in 20:
						await get_tree().process_frame
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s_%s_%s_%s.png" % [Args.text("out", "stand"), id, kind, view])
					continue
				if view == "wheel":
					var w := v.global_transform * v.wheel_local_position(0)
					from = w - b.x * 1.9 - b.z * 1.0 + Vector3.UP * 0.02
					to = w - Vector3.UP * 0.1
				elif view == "back":
					from = mid + b.z * (half + 5.5) + b.x * 2.6 + Vector3.UP * 1.7
				from.y = maxf(from.y, world.gen.surface_at(from.x + world.origin_x, from.z + world.origin_z)[6] + 0.12)
				cam.look_at_from_position(from, to)
				cam.current = true
				for i in 8:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%s_%s_%s.png" % [Args.text("out", "stand"), id, kind, view])
		# Rolling, on the same road.
		v.in_handbrake = 0.0
		v.linear_velocity = -v.global_transform.basis.z * 22.0
		var most := -INF
		var least := INF
		var sum := 0.0
		var n := 0
		for i in 150:
			await get_tree().physics_frame
			for g: float in _gaps(session):
				if not is_nan(g):
					most = maxf(most, g)
					least = minf(least, g)
					sum += absf(g)
					n += 1
		print("%s at 80 km/h: gaps from %.0f to %.0f mm, %.0f on average" % [id, least, most, sum / maxf(n, 1.0)])
		if not Args.has("no-pictures") and not Args.has("no-tracks"): # the tracks and the spray, from close behind
			for kind: String in ["snow", "rain"]:
				var k: Array = KINDS[kind]
				a.time_hours = k[0]
				a.weather = k[1]
				a.state = Atmosphere.STATES[k[1]].duplicate()
				v.global_transform = home.translated(Vector3.UP * 0.2)
				v.reset_physics_interpolation()
				v.linear_velocity = -home.basis.z * 16.0
				v.angular_velocity = Vector3.ZERO
				for i in 90:
					world.wetness = k[2]
					world.snow_cover = k[3]
					await get_tree().process_frame
				var car := v.get_global_transform_interpolated()
				var r := car * v.wheel_local_position(v.wheel_count - 1)
				cam.look_at_from_position(r + car.basis.z * 3.4 + car.basis.x * 1.9 + Vector3.UP * 0.7, r + Vector3.DOWN * 0.15)
				cam.current = true
				await get_tree().process_frame
				car = v.get_global_transform_interpolated()
				r = car * v.wheel_local_position(v.wheel_count - 1)
				cam.look_at_from_position(r + car.basis.z * 3.4 + car.basis.x * 1.9 + Vector3.UP * 0.7, r + Vector3.DOWN * 0.15)
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%s_%s_track.png" % [Args.text("out", "stand"), id, kind])
		if Args.has("ride"):
			await _ride(session, id, home, cam)
	get_tree().quit(0)


## Can one see the springs work? At rest, under full brakes, in a bend and with one wheel on a plank: how far the drawn
## body tips over its wheels, and how it looks from the side and from the chase camera at the moment it is most.
func _ride(session: DriveSession, id: String, home: Transform3D, cam: Camera3D) -> void:
	var v: Vehicle = session.vehicle
	var rest: Array[float] = []
	for what: String in ["rest", "brake", "bend", "plank"]:
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
		v.global_transform = home.translated(Vector3.UP * 0.3)
		v.reset_physics_interpolation()
		v.in_steer = 0.0
		v.in_brake = 0.0
		v.in_handbrake = 1.0
		session.rig.set_mode(0)
		session.rig.snap()
		await _ticks(400)
		if what == "rest":
			for i in v.wheel_count:
				rest.append(v.wheel_drawn_position(i).y)
		var plank := StaticBody3D.new()
		if what == "plank":
			var shape := CollisionShape3D.new()
			shape.shape = BoxShape3D.new()
			(shape.shape as BoxShape3D).size = Vector3(0.6, 0.08, 1.2)
			var mi := MeshInstance3D.new()
			mi.mesh = BoxMesh.new()
			(mi.mesh as BoxMesh).size = Vector3(0.6, 0.08, 1.2)
			plank.add_child(shape)
			plank.add_child(mi)
			plank.collision_layer = 1
			world.add_child(plank)
			var hub := v.global_transform * v.wheel_local_position(0)
			v.global_position += Vector3.UP * 0.2
			plank.global_transform = Transform3D(home.basis, hub - home.basis.y * (float(v.spec["wheel_radius"]) - 0.04))
			await _ticks(200)
		elif what != "rest":
			v.in_handbrake = 0.0
			v.linear_velocity = v.global_transform.basis * Vector3(0.0, 0.0, -20.0)
			await _ticks(20)
		var most := -1.0
		var line := ""
		var pictures := {}
		for i in 1 if what in ["rest", "plank"] else 90:
			v.in_brake = 1.0 if what == "brake" else 0.0
			v.in_steer = 0.11 if what == "bend" else 0.0
			await get_tree().physics_frame
			var off := false
			for w in v.wheel_count:
				off = off or v.wheel_surface[w] != 0
			if off and what != "plank":
				break
			var travel: Array[float] = []
			for w in v.wheel_count:
				travel.append(v.wheel_drawn_position(w).y - rest[w])
			var last := v.wheel_count - 1
			var base := v.wheel_local_position(last).z - v.wheel_local_position(0).z
			var pitch := rad_to_deg((travel[last - 1] + travel[last] - travel[0] - travel[1]) * 0.5 / base)
			var roll := rad_to_deg((travel[0] - travel[1]) / float(VehicleSpecs.axles(v.spec)[0]["track"]))
			var tip := absf(pitch) + absf(roll)
			if tip < most + 0.15:
				continue
			most = tip
			line = "nose %+.1f degrees, lean %+.1f degrees, wheels in their arches %s mm" % [pitch, roll, " ".join(travel.map(func(t: float) -> String: return "%+.0f" % (t * 1000.0)))]
			if Args.has("no-pictures"):
				continue
			for view: String in ["side", "chase"]:
				if view == "side":
					var b := v.global_transform.basis
					var mid := v.global_transform * Vector3(0.0, 0.5, VehicleSpecs.body_middle(v.spec))
					var away := minf(float(v.spec["length"]) * 1.15 + 1.8, 6.6) # on the other lane, before the grass
					cam.fov = rad_to_deg(2.0 * atan((float(v.spec["length"]) * 0.5 + 0.7) / away / 1.77))
					cam.look_at_from_position(mid - Vector3(b.x.x, 0.0, b.x.z).normalized() * away + Vector3.UP * 0.5, mid)
					cam.current = true
				else:
					session.rig.camera.current = true
				get_tree().paused = true # one moment, both views
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				pictures[view] = get_viewport().get_texture().get_image()
				get_tree().paused = false
		for view: String in pictures:
			(pictures[view] as Image).save_png("%s_%s_%s_%s.png" % [Args.text("out", "stand"), id, what, view])
		print("%s, %s: %s" % [id, what, line])
		plank.queue_free()


## Real traffic around the player for a while: how its wheels stand on the way and in the turns.
func _moving() -> void:
	var way: Array[float] = []
	var turns: Array[float] = []
	var noses: Array[float] = []
	var sides: Array[float] = []
	var cam := Camera3D.new()
	cam.fov = 38.0
	add_child(cam)
	var near := Args.text("near", "").split_floats(",", false) # a junction to wait at, metres in the world
	var worst := 0.0
	var taken := 0
	for i in int(Args.number("seconds", 60)) * 2:
		await _ticks(maxi(Engine.physics_ticks_per_second / 2, 1))
		for c: TrafficCar in world.traffic.cars:
			if c.state != TrafficCar.State.DRIVING:
				continue
			var turning: bool = c.get("turn") != null or (c.get("conn") is Dictionary and not (c.get("conn") as Dictionary).is_empty()) # older versions keep it in "conn"
			var own: Array[float] = []
			for w: Node3D in c.visual["wheels"]:
				var g := _gap(w.global_position, float(c.spec["wheel_radius"]))
				if not is_nan(g):
					own.append(g)
			(turns if turning else way).append_array(own)
			var lean: Vector2 = c.get("_leant") if c.get("_leant") is Vector2 else Vector2.ZERO
			if absf(lean.x) + absf(lean.y) > 0.0005:
				noses.append(rad_to_deg(lean.x))
				sides.append(rad_to_deg(lean.y))
			if (not turning and not Args.has("lean")) or own.size() < 4 or not Args.has("out"):
				continue
			var at := Vector2(c.global_position.x + world.origin_x, c.global_position.z + world.origin_z)
			var wanted: bool = own.min() < worst - 4.0 if near.is_empty() else at.distance_to(Vector2(near[0], near[1])) < 14.0
			if Args.has("lean"): # the body over its springs instead: nose down, or out of a bend
				wanted = lean.length() > 0.016
			if not wanted or taken >= int(Args.number("pictures", 12)):
				continue
			worst = own.min()
			taken += 1
			print("lean %.1f nose, %.1f side" % [rad_to_deg(lean.x), rad_to_deg(lean.y)])
			print("turn %d: %s at %.1f,%.1f heading %.2f, grade %.3f: %s mm" % [taken, c.spec_id, at.x, at.y, atan2(c.heading.x, c.heading.z), c.heading.y, own])
			# the owner's view: from the side the wheels show, a little above
			var side := Vector3(c.heading.z, 0.0, -c.heading.x).normalized()
			cam.current = true
			cam.look_at_from_position(c.global_position + side * 6.5 + Vector3.UP * 3.2, c.global_position + Vector3.UP * 0.5)
			get_tree().paused = true
			for k in 8:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_turn%02d.png" % [Args.text("out", "stand"), taken])
			get_tree().paused = false
	_spread("traffic on its way", way)
	_spread("traffic in turns", turns)
	_degrees("nose up", noses)
	_degrees("leaning left", sides)


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## For each wheel, how high the lowest point of the drawn tyre is above the drawn road.
func _gaps(session: DriveSession) -> Array:
	var out := []
	var v: Vehicle = session.vehicle
	for i in v.wheel_count:
		var hub: Vector3 = v.global_transform * (v.wheel_local_position(i) if Args.has("solver") else v.wheel_drawn_position(i))
		out.append(_gap(hub, float(v.spec["wheel_radius"])))
	return out


func _gap(hub: Vector3, radius: float) -> float:
	var y := _road(hub)
	return snappedf((hub.y - radius - y) * 1000.0, 1.0)


func _road(p: Vector3) -> float:
	var y := NAN
	for node: Node in world.roads.get_children():
		var m := node as MeshInstance3D
		if m == null or m.mesh == null or not m.visible or not m.get_aabb().grow(4.0).has_point(m.to_local(p)):
			continue
		if not _shapes.has(m.mesh):
			_shapes[m.mesh] = m.mesh.generate_triangle_mesh()
		var hit: Dictionary = (_shapes[m.mesh] as TriangleMesh).intersect_ray(m.to_local(p) + Vector3.UP * 2.0, Vector3.DOWN)
		if not hit.is_empty():
			var there := m.to_global(hit["position"]).y
			if is_nan(y) or there > y:
				y = there
	return y if is_nan(y) else maxf(y, world.ground_at(p)) # beside the road its edge lies under the ground


## Traffic is laid along its lane by reckoning: how do its wheels stand along the roads around?
func _traffic(home: Transform3D) -> void:
	var car := TrafficCar.new()
	car.setup(null, "hatchback", Color.WHITE, false)
	world.add_child(car)
	var all: Array[float] = []
	var along: Array[RoadCursor] = []
	for key: Vector3i in world.roads.roads:
		var n := int(world.roads.roads[key]["n"])
		for i in range(8, n - 8, 6):
			var c := RoadCursor.new()
			c.roads = world.roads
			c.key = key
			c.idx = i + 0.5
			if c.point().distance_to(home.origin) > 500.0 or c.to_junction() < 25.0 or c.length() - c.to_junction() < 25.0 or c.on_bridge():
				continue
			along.append(c)
			car.cursor = c
			car.lane = c.lane_offset()
			car._pose(0.0, 0.01, true)
			for w: Node3D in car.visual["wheels"]:
				var g := _gap(w.global_position, float(car.spec["wheel_radius"]))
				if not is_nan(g):
					all.append(g)
	_spread("traffic", all)
	# Parked beside the road, as those broken down and those at the kerb are.
	all.clear()
	var stand := Traffic.new()
	stand.world = world
	car.traffic = stand
	for c: RoadCursor in along:
		var q := c.lane_point(c.lane_offset())
		car.park(q + Vector3(world.origin_x, 0.0, world.origin_z), Basis.looking_at(c.tangent(), Vector3.UP), Vector3(world.origin_x, 0.0, world.origin_z))
		for w: Node3D in car.visual["wheels"]:
			var g := _gap(w.global_position, float(car.spec["wheel_radius"]))
			if not is_nan(g):
				all.append(g)
	_spread("parked on the road", all)
	all.clear()
	for c: RoadCursor in along:
		var q := c.lane_point(RoadCursor.side * (c.half_width() + 0.7))
		car.park(q + Vector3(world.origin_x, 0.0, world.origin_z), Basis.looking_at(c.tangent(), Vector3.UP), Vector3(world.origin_x, 0.0, world.origin_z), true)
		for w: Node3D in car.visual["wheels"]:
			var g := _gap(w.global_position, float(car.spec["wheel_radius"]))
			if not is_nan(g):
				all.append(g)
	_spread("broken down at the edge", all)
	stand.free()
	car.queue_free()


func _degrees(what: String, all: Array[float]) -> void:
	all.sort()
	if not all.is_empty():
		print("%s, %d times: least %.2f, 5%% below %.2f, middle %.2f, 5%% above %.2f, most %.2f degrees" % [what, all.size(), all[0], all[all.size() / 20], all[all.size() / 2], all[all.size() * 19 / 20], all[-1]])


func _spread(what: String, all: Array[float]) -> void:
	all.sort()
	if not all.is_empty():
		print(what + ", %d wheels: 1%% below %.0f, 10%% below %.0f, middle %.0f, 10%% above %.0f, 1%% above %.0f mm" % [all.size(), all[all.size() / 100], all[all.size() / 10], all[all.size() / 2], all[all.size() * 9 / 10], all[all.size() * 99 / 100]])
