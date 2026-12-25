extends Node
## The map over a city, a town, mountains, a coast and a river, by day and at night, and the sat-nav at real
## junctions and roundabouts.
##   tools/godot_run.sh 280 --windowed --resolution 1600x900 res://tests/probes/map_tour.tscn -- --menu=none --quit=270 --start=7 --part=places
## --part=corner shows the display with the sat-nav: with and without a way, by day and night, from inside, and in
## windows of several sizes. --part=turns drives a way from the city instead, stopping short of junctions with advice on lanes and of
## roundabouts. --north keeps north up, --weather=rain has it rain, --label= goes in front of the names.

var main: Node
var s: DriveSession


func _shot(name: String) -> void:
	if DisplayServer.window_can_draw():
		await RenderingServer.frame_post_draw
	else:
		for i in 4: # behind another window there is no next frame to wait for
			RenderingServer.force_draw(false)
	get_viewport().get_texture().get_image().save_png("res://tests/output/tour_%s%s.png" % [Args.text("label", ""), name])


## In seconds: frames are far too short here for the threads that make the map.
func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	while main.menu == null: # it comes when the first pictures are drawn, and would lie over the drive
		await _wait(0.2)
	Settings.put_base("world/start", int(Args.number("start", 7)))
	Settings.put_base("ui/nav_north_up", Args.has("north"))
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	while main.session == null or main.loading != null or main.session.vehicle == null:
		await get_tree().process_frame
	await _wait(2.0)
	s = main.session
	match Args.text("part", "places"):
		"places":
			await _places()
		"corner":
			await _corner()
		_:
			await _turns()
	get_tree().quit()


func _here() -> Vector2:
	return Vector2(s.vehicle.global_position.x + s.world.origin_x, s.vehicle.global_position.z + s.world.origin_z)


## The towns near here, biggest first.
func _towns() -> Array:
	var here := _here()
	var all: Array = s.world.places.places_near(here.x, here.y, 15000.0)
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["population"] > b["population"])
	return all


func _places() -> void:
	var gen: WorldGen = s.world.gen
	var here := _here()
	var towns := _towns()
	var to := {"city": Vector2(towns[0]["x"], towns[0]["z"])}
	for t: Dictionary in towns:
		if int(t["population"]) < 9000 and not to.has("town"):
			to["town"] = Vector2(t["x"], t["z"])
	var high := -INF
	var shore := INF
	for j in range(-40, 41):
		for i in range(-40, 41):
			var p := here + Vector2(i, j) * 700.0
			var h := gen.base_height(p.x, p.y)
			if h > high:
				high = h
				to["mountains"] = p
			if h < -4.0 and p.distance_to(here) < shore and gen.base_height(p.x + 700.0, p.y) + gen.base_height(p.x - 700.0, p.y) + gen.base_height(p.x, p.y + 700.0) + gen.base_height(p.x, p.y - 700.0) > 0.0:
				shore = p.distance_to(here)
				to["coast"] = p
	var rivers: Array = gen.rivers_near(here.x - 12000.0, here.y - 12000.0, here.x + 12000.0, here.y + 12000.0)
	var widest := 0.0
	for r: Dictionary in rivers:
		var pts: PackedFloat64Array = r["points"] # x, level, z, half width
		for i in range(0, pts.size(), 4):
			if pts[i + 3] > widest and pts[i + 1] > 3.0:
				widest = pts[i + 3]
				to["river"] = Vector2(pts[i], pts[i + 2])
	print("found %s, highest %.0f m, river %.0f m wide" % [to, high, widest * 2.0])
	main.open_drive_screen("map")
	var m: MapScreen = main.overlay
	m.panel.visible = false
	for where: String in to:
		for z: float in {"city": [0.6, 2.2, 9.0], "town": [1.2, 4.0], "mountains": [6.0, 20.0], "coast": [4.0, 14.0], "river": [1.5, 6.0]}[where]:
			m._go(to[where], z)
			await _wait(4.0)
			for dark: String in ["day", "night"]:
				Settings.put_base("ui/map_colours", dark)
				await _wait(0.5)
				await _shot("%s_%s_%s" % [where, z, dark])


func _turns() -> void:
	var towns := _towns()
	var got := {}
	for t: Dictionary in towns.slice(0, 8):
		for way: Vector2 in [Vector2(9000, 0), Vector2(-3000, 7000), Vector2(0, -9000)]:
			s.vehicle.place(s.world.teleport(t["x"], t["z"]))
			await _wait(1.0)
			var n := s.nav.nearest_node(float(t["x"]) + way.x, float(t["z"]) + way.y)
			if n.is_empty():
				continue
			s.nav.go_to(n["cell"], n["name"], int(n["type"]))
			await _wait(1.5)
			var face: NavFace = s.hud._map
			for i in 40:
				if face.route != null and not s.nav.planning:
					break
				await _wait(0.25)
			if face.route == null:
				continue
			await _wait(0.5)
			var route := face.route
			var from := face._metres
			var steps: Array = s.nav.steps.duplicate(true)
			print("from %s: %d steps, %d with a roundabout, %d with advice on lanes" % [t["name"], steps.size(), steps.filter(func(d: Dictionary) -> bool: return int(d["exit"]) > 0).size(), steps.filter(func(d: Dictionary) -> bool: return not (d.get("lanes", []) as Array).is_empty()).size()])
			for step: Dictionary in steps:
				var hint: Array = step.get("lanes", [])
				var kind := "lanes" if not hint.is_empty() else "ring"
				if int(step["way"]) == 2 or float(step.get("dist", 0.0)) < 90.0 or (kind == "ring" and int(step["exit"]) == 0) or int(got.get(kind, 0)) >= int(Args.number("each", 3)):
					continue
				var metre := from + float(step["dist"])
				var before := 70.0 if kind == "lanes" else 110.0
				var at := route.at(metre - before)
				var on := route.at(metre - before + 10.0) - at
				s.vehicle.place(s.world.teleport(at.x, at.y, Vector3(on.x, 0.0, on.y), 40.0))
				await _wait(2.5)
				got[kind] = int(got.get(kind, 0)) + 1
				print("%s %d in %s: %s, navigator says '%s' exit %d in %.0f m, advice for %d lanes; the line says '%s' %s in %.0f m" % [kind, got[kind], t["name"], step["text"], s.nav.turn, s.nav.exit_number, s.nav.turn_dist, s.nav.lanes_hint.size(), face._says.get("turn"), face._says.get("sign"), float(face._says.get("far", 0.0))])
				await _shot("%s%d" % [kind, got[kind]])
			if int(got.get("ring", 0)) >= 3 and int(got.get("lanes", 0)) >= 3:
				return


## The sat-nav in the corner as the player sees it, with the job line it has in a career.
func _corner() -> void:
	var t: Dictionary = _towns()[0]
	s.vehicle.place(s.world.teleport(t["x"], t["z"]))
	await _wait(6.0)
	await _shot("corner_free")
	var n := s.nav.nearest_node(float(t["x"]) + 9000.0, float(t["z"]))
	s.nav.go_to(n["cell"], n["name"], int(n["type"]))
	var face: NavFace = s.hud._map
	for i in 60:
		await _wait(0.25)
		if face.route != null and not s.nav.planning:
			break
	await _wait(2.0)
	await _shot("corner_way")
	var route := face.route
	var turn := route.turn_after(face._metres + 250.0)
	var at := route.at(float(turn["at"]) - 140.0)
	var on := route.at(float(turn["at"]) - 130.0) - at
	s.vehicle.place(s.world.teleport(at.x, at.y, Vector3(on.x, 0.0, on.y), 30.0))
	s.driver.autodrive_on = true
	await _wait(1.5)
	await _shot("corner_turn")
	s.rig.set_mode(CameraRig.COCKPIT)
	await _wait(1.5)
	await _shot("corner_inside")
	Settings.put_base("ui/nav_inside", true)
	await _wait(0.5)
	print("the car's own screen in sight: %s" % s.hud.nav_in_car)
	await _shot("corner_inside_too")
	s.rig.set_mode(0)
	s.driver.autodrive_on = false
	s.world.atmosphere.time_hours = 22.5
	s.vehicle.place(s.world.teleport(at.x, at.y, Vector3(on.x, 0.0, on.y), 0.0))
	await _wait(5.0)
	await _shot("corner_night")
	for box: Vector2i in [Vector2i(1024, 576), Vector2i(1280, 800), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		get_window().size = box
		await _wait(1.5)
		print("window %s, drawn %s, picture of the map %s" % [box, get_viewport().get_texture().get_size(), face.painter.view.size])
		await _shot("corner_%d" % box.y)
	for size: float in [0.85, 1.55]:
		get_window().size = Vector2i(1600, 900)
		Settings.put_base("ui/nav_size", size)
		await _wait(1.5)
		await _shot("corner_size_%.2f" % size)
	Settings.put_base("ui/nav_size", 1.0)
