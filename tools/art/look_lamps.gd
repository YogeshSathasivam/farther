extends Node
## Pictures of what the headlamps light: people, a white wall and a sign 3, 10, 25 and 60 m ahead.
##   tools/godot_run.sh 400 --windowed --resolution 800x450 res://tools/art/look_lamps.tscn -- --quit=390 --out=/path/prefix [--start=7] [--vehicles=coupe,bus|all] [--in=noon,rain,dusk,night,wet,fog,snow,full] [--bare] [--signs|--oncoming] [--straight] [--grass=12] [--no-ssil] [--brake] [--list] [--traffic] [--preset=low]

const FAR := [3.0, 10.0, 25.0, 60.0]
# name: hour, weather, wet, snow lying, full beam
const KINDS := {
	"noon": [13.0, "fair", 0.0, 0.0, false], "rain": [13.0, "rain", 1.0, 0.0, false], "dusk": [19.75, "fair", 0.0, 0.0, false],
	"night": [23.5, "fair", 0.0, 0.0, false], "wet": [23.5, "rain", 1.0, 0.0, false], "fog": [23.5, "fog", 0.2, 0.0, false],
	"snow": [23.5, "snow", 0.0, 1.0, false], "full": [23.5, "fair", 0.0, 0.0, true], "dayfog": [13.0, "fog", 0.2, 0.0, false],
}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	var all := Args.text("vehicles", "coupe")
	var ids: Array = VehicleSpecs.ORDER if all == "all" else Array(all.split(","))
	Settings.sandbox = true # nothing chosen here is kept
	if not Args.has("traffic"): # its lamps would shine through the stage from behind
		Settings.put("traffic/density", 0.0)
	if Args.has("preset"):
		Settings.put("graphics/preset", Args.text("preset", "low"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": ids[0], "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 7)), "time": 13.0, "weather": "fair", "season": "summer"})
	session.hud.hidden_for_photo = true
	var world: World = session.world
	var a := world.atmosphere
	a.dynamic_weather = false
	a.time_speed = 0.0
	var until := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < until and not world.is_ready():
		await get_tree().process_frame
	if Args.has("straight"):
		var on := _straight(world)
		if on != Transform3D.IDENTITY:
			session.vehicle.place(on)
			for i in 90:
				await get_tree().process_frame
	if Args.has("grass"): # off the road, that far to the side
		var there := session.vehicle.global_transform
		there.origin += there.basis.x * Args.number("grass", 12.0)
		there.origin.y = world.gen.height(there.origin.x + world.origin_x, there.origin.z + world.origin_z) + 0.7
		session.vehicle.place(there)
		for i in 90:
			await get_tree().process_frame
	if Args.has("no-ssil"):
		a.env.ssil_enabled = false
	var at := session.vehicle.global_transform
	for id: String in ids:
		if id != session.vehicle.spec_id:
			session.spawn_vehicle(id, at)
		for i in 30:
			await get_tree().process_frame
		session.vehicle.freeze = true
		session.vehicle.in_brake = 1.0 if Args.has("brake") else 0.0
		var nose := VehicleSpecs.body_middle(session.vehicle.spec) - float(session.vehicle.spec["length"]) * 0.5
		var props := [] if Args.has("bare") else (_oncoming(world, at, nose) if Args.has("oncoming") else _stage(world, at, nose))
		for kind: String in Args.text("in", "noon,rain,dusk,night,wet,fog,snow,full").split(","):
			var k: Array = KINDS[kind]
			a.time_hours = k[0]
			a.weather = k[1]
			a.state = Atmosphere.STATES[k[1]].duplicate()
			world.wetness = k[2]
			world.snow_cover = k[3]
			a.attributes.auto_exposure_speed = 12.0
			for view: String in ["seat", "behind"]:
				session.rig.set_mode(CameraRig.COCKPIT if view == "seat" else 0)
				for i in 75:
					await get_tree().process_frame
					world.wetness = k[2]
					world.snow_cover = k[3]
				if k[4] != session.visual.full_beam:
					session.visual.set_full_beam(k[4])
					for i in 40:
						await get_tree().process_frame
				session.visual.glow.visible = session.visual.lights_on # off in a vehicle that stands frozen
				if Args.has("oncoming"):
					VehicleModel.glow_material().set_shader_parameter("power", lerpf(0.35, 1.0, Headlamps.strength))
					VehicleModel.glow_material().set_shader_parameter("mist", a.env.fog_density)
				if Args.has("list"):
					_list(session, "%s %s %s" % [id, kind, view])
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%s_%s_%s.png" % [Args.text("out", "lamps"), id, kind, view])
			print("%s %s: lamps %s, strength %.3f, daylight %.2f, a lamp gives %.3f" % [id, kind, "on" if session.visual.lights_on else "off", Headlamps.strength, a.daylight, session.visual.headlights[0].light_energy])
			if k[4]:
				session.visual.set_full_beam(false)
		for n: Variant in props:
			if n is Node:
				(n as Node).queue_free()
	get_tree().quit(0)


## Every light that burns close by, to find out what lights a thing that ought to be dark.
func _list(session: DriveSession, title: String) -> void:
	print("-- " + title)
	for l: Light3D in get_tree().root.find_children("*", "Light3D", true, false):
		var far := l.global_position.distance_to(session.vehicle.global_position)
		if l.is_visible_in_tree() and l.light_energy > 0.0 and (l is DirectionalLight3D or far < 80.0):
			var reach := (l as SpotLight3D).spot_range if l is SpotLight3D else ((l as OmniLight3D).omni_range if l is OmniLight3D else 0.0)
			print("   strength %.3f, reach %.1f, %.1f m away at %s, layers %x, up by %.1f degrees, %s" % [l.light_energy, reach, far, session.vehicle.to_local(l.global_position).snappedf(0.1), l.light_cull_mask, rad_to_deg(asin(clampf(-l.global_basis.z.normalized().y, -1.0, 1.0))), l.get_parent().get("spec_id") if l.get_parent() is Node3D and l.get_parent().get("spec_id") != null else l.get_parent().name])


## The straightest and clearest 500 m of road around, where one looks along it: no bend and no hump between.
func _straight(world: World) -> Transform3D:
	var best := INF
	var found := Transform3D.IDENTITY
	for key: Vector3i in world.roads.roads:
		var n := int(world.roads.roads[key]["n"])
		for i in range(6, n - 6, 12):
			var c := RoadCursor.new()
			c.roads = world.roads
			c.key = key
			c.idx = float(i)
			var points: Array[Vector3] = [c.point()]
			for k in 10:
				if not c.advance(52.0):
					break
				points.append(c.point())
			if points.size() < 11:
				continue
			var worst := 0.0
			for k in range(1, 10):
				var on := points[0].lerp(points[10], k * 0.1)
				worst = maxf(worst, maxf(Vector2(points[k].x - on.x, points[k].z - on.z).length(), (points[k].y - on.y) * 2.5))
			if worst < best:
				best = worst
				var way := points[10] - points[0]
				way.y = 0.0
				var b := Basis.looking_at(way.normalized(), Vector3.UP)
				found = Transform3D(b, points[0] + b.x * 1.8 + Vector3.UP * 0.6)
	print("the straightest road strays %.1f m over 500 m" % best)
	return found


## A row of cars that come the other way, with their lamps on.
func _oncoming(world: World, at: Transform3D, nose: float) -> Array:
	var made := []
	var b := at.basis.orthonormalized()
	VehicleModel.light_material("headlight").emission_energy_multiplier = 5.0
	var ids := ["sedan_ev", "suv", "lorry", "hatchback"]
	for i in 4:
		var d: float = [15.0, 60.0, 200.0, 500.0][i]
		var copy := VehicleModel.light(ids[i], Color(0.5, 0.05, 0.04))
		var car: Node3D = copy["root"]
		var glow := VehicleModel.glow(copy)
		glow.visible = true
		car.add_child(glow)
		var p: Vector3 = at.origin + b.z * (nose - d) + b.x * (-3.6)
		p.y = float(world.gen.surface_at(p.x + world.origin_x, p.z + world.origin_z)[6])
		world.add_child(car)
		car.global_transform = Transform3D(b * Basis(Vector3.UP, PI), p)
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(0.0, 0.7, -float(VehicleSpecs.SPECS[ids[i]]["length"]) * 0.5 + 0.1)
		car.add_child(lamp)
		Headlamps.dip(lamp, 0.8, false)
		lamp.spot_range = 60.0
		lamp.light_cull_mask = 0xFFFFFFFF & ~(1 << (CarProbe.CAR_LAYER - 1))
		made.append(car)
	return made


## Puts a person, a white wall and a round white sign at each distance from the vehicle's nose.
func _stage(world: World, at: Transform3D, nose: float) -> Array:
	var made := []
	var b := at.basis.orthonormalized()
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.82, 0.82, 0.80)
	white.roughness = 0.9
	for i in FAR.size():
		var d: float = FAR[i]
		var on := func(x: float) -> Vector3:
			var p: Vector3 = at.origin + b.z * (nose - d) + b.x * x
			p.y = float(world.gen.surface_at(p.x + world.origin_x, p.z + world.origin_z)[6])
			return p
		if not Args.has("signs"):
			(world.people as People).spawn_waiting(on.call(-1.0 - 0.5 * i), b.x * 0.5 + b.z, 40 + i)
		var wall := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0 + 0.5 * i, 2.2, 0.15)
		wall.mesh = box
		wall.material_override = white
		world.add_child(wall)
		wall.visible = not Args.has("signs") # nothing that shades them
		wall.global_transform = Transform3D(b, on.call(1.2 + 0.9 * i) + Vector3.UP * 1.1)
		var plate := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = 0.375
		disc.bottom_radius = 0.375
		disc.height = 0.03
		plate.mesh = disc
		plate.material_override = Headlamps.sheeting(Color(0.93, 0.93, 0.92))
		world.add_child(plate)
		plate.global_transform = Transform3D(b * Basis(Vector3.RIGHT, PI * 0.5), on.call(2.4 + 1.5 * i) + Vector3.UP * 2.5)
		made += [wall, plate]
	return made
