extends Node
## Every vehicle as it is met while driving: the copy seen in traffic from the front, the side and the back, the player's
## own from the chase camera with its brakes on, and the copy again at growing distances, where simpler meshes take over.
##   tools/godot_run.sh 400 --windowed --resolution 1000x600 res://tools/art/look_fleet.tscn -- --quit=390 --out=/path/prefix [--vehicles=lorry,coupe|all] [--in=morning,grey,rain,night] [--paints=white,dark,yellow] [--steps] [--start=5]

# hour, weather, wet
const KINDS := {
	"morning": [8.7, "fair", 0.0], "noon": [13.0, "fair", 0.0], "grey": [13.0, "overcast", 0.0], "rain": [13.0, "rain", 1.0], "night": [23.5, "fair", 0.0],
}
const PAINTS := {"white": Color(0.86, 0.86, 0.84), "dark": Color(0.03, 0.035, 0.045), "yellow": Color(0.85, 0.50, 0.04), "silver": Color(0.55, 0.57, 0.60)}
const STEPS := [7.0, 15.0, 30.0, 60.0, 120.0]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	var all := Args.text("vehicles", "lorry")
	var ids: PackedStringArray = PackedStringArray(VehicleSpecs.ORDER) if all == "all" else all.split(",")
	var out := Args.text("out", "fleet")
	Settings.sandbox = true
	Settings.put("traffic/density", 0.0)
	Settings.put("graphics/preset", Args.text("preset", "high"))
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 20261224, "start": int(Args.number("start", 5)), "time": 13.0, "weather": "fair", "season": "summer"})
	session.hud.hidden_for_photo = true
	var world: World = session.world
	var a := world.atmosphere
	a.dynamic_weather = false
	a.time_speed = 0.0
	a.attributes.auto_exposure_speed = 12.0
	var until := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < until and not world.is_ready():
		await get_tree().process_frame
	var home := session.vehicle.global_transform
	var cam := Camera3D.new()
	add_child(cam)
	for id: String in ids:
		if id != session.vehicle.spec_id:
			session.spawn_vehicle(id, home)
		var v: Vehicle = session.vehicle
		session.driver.active = false
		session.driver.set_physics_process(false)
		v.frozen_input = false
		v.in_brake = 1.0
		v.in_handbrake = 1.0
		for i in 150:
			await get_tree().physics_frame
		for paint: String in Args.text("paints", "white").split(","):
			var car := TrafficCar.new()
			car.setup(world.traffic, id, PAINTS[paint], false)
			world.add_child(car)
			var c := RoadCursor.new()
			c.roads = world.roads
			c.seat(home.origin, -home.basis.z, 60.0)
			c.advance(Args.number("ahead", 60.0)) # away from the player's place: reflections are drawn from there, and would show the car its own lamps
			car.cursor = c
			car.lane = c.lane_offset()
			car._pose(0.0, 0.01, true)
			car.set_physics_process(false)
			car.set_process(false)
			if car.trailer != null:
				car.trailer.snap()
			for kind: String in Args.text("in", "morning,grey,rain").split(","):
				var k: Array = KINDS[kind]
				a.time_hours = k[0]
				a.weather = k[1]
				a.state = Atmosphere.STATES[k[1]].duplicate()
				for i in 60:
					world.wetness = k[2]
					await get_tree().process_frame
				var b := car.global_transform.basis.orthonormalized()
				var half := car.length * 0.5
				var tall: float = car.spec["height"]
				var mid := car.global_position + Vector3.UP * tall * 0.42
				v.visible = false
				car.visible = true
				for view: String in ["front", "side", "rear"]:
					var from: Vector3 = mid + (-b.x * minf(half * 1.9 + 1.8, 6.8) + Vector3.UP * tall * 0.1 if view == "side" else (-b.z if view == "front" else b.z) * (half * 1.5 + 2.6) + b.x * (half * 0.6 + 1.6) + Vector3.UP * (tall * 0.45))
					if view == "rear" and car.trailer != null:
						from = mid + b.x * 6.5 + b.z * 9.0 + Vector3.UP * 1.2
					cam.fov = 42.0
					if view == "side": # over the other lane, before the grass, and all of it in the picture
						cam.fov = rad_to_deg(2.0 * atan((half + 0.6) / minf(half * 1.9 + 1.8, 6.8) / 1.667))
					await _take(cam, from, mid, "%s_%s_%s_%s_%s.png" % [out, id, paint, kind, view])
				if Args.has("steps"): # the middle of the picture, enlarged: what is drawn there is what one sees at that distance
					cam.fov = 60.0
					for d: float in STEPS:
						var from := mid - b.x * minf(d * 0.6, 4.0) - b.z * (d + half * 0.7) + Vector3.UP * 0.7 # over the other lane: beside the road the grass hides it
						await _take(cam, from, mid, "%s_%s_%s_%s_step%d.png" % [out, id, paint, kind, int(d)], (d + half * 0.7) / (half * 1.45))
				car.visible = false
				v.visible = true
				if paint == Args.text("paints", "white").get_slice(",", 0):
					session.rig.set_mode(0)
					session.rig.snap()
					session.rig.camera.current = true
					for i in 20:
						await get_tree().process_frame
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s_%s_%s_%s_chase.png" % [out, id, paint, kind])
			if car.trailer != null:
				car.trailer.queue_free()
			car.queue_free()
	get_tree().quit(0)


func _take(cam: Camera3D, from: Vector3, to: Vector3, path: String, enlarge: float = 1.0) -> void:
	cam.look_at_from_position(from, to)
	cam.current = true
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	if enlarge > 1.0:
		var size := Vector2i(Vector2(im.get_size()) / enlarge)
		im = im.get_region(Rect2i((im.get_size() - size) / 2, size))
		im.resize(500, 300, Image.INTERPOLATE_NEAREST)
	im.save_png(path)
