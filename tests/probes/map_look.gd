extends Node
## Pictures of the map screen and the display in use, to look at.
##   tools/godot_run.sh 90 --windowed --resolution 1600x900 res://tests/probes/map_look.tscn -- --menu=none --quit=300 --mock --night --text=1.2

var main: Node


func _shot(name: String) -> void:
	if DisplayServer.window_can_draw():
		await RenderingServer.frame_post_draw
	else:
		for i in 4: # behind another window there is no next frame to wait for
			RenderingServer.force_draw(false)
	get_viewport().get_texture().get_image().save_png("res://tests/output/look_%s%s.png" % [Args.text("label", ""), name])


## In seconds: frames are far too short here for the threads that make the map.
func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _ready() -> void:
	# With it on, a window behind another one gets no frames at all.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _run() -> void:
	if Args.has("night"):
		Settings.put_base("ui/map_colours", "night")
	Settings.put_base("ui/text_scale", Args.number("text", 1.0))
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	while main.menu == null: # it comes when the first pictures are drawn, and would lie over the drive
		await _wait(0.2)
	Settings.put_base("world/start", int(Args.number("start", 7)))
	main.begin_drive({"scene": "world", "vehicle": Args.text("vehicle", "coupe")})
	while main.session == null or main.loading != null or main.session.vehicle == null:
		await get_tree().process_frame
	await _wait(5.0)
	var s: DriveSession = main.session
	if Args.has("mock"):
		var store := MapStore.of(s.world)
		var mock := MapMock.new()
		mock.gen = s.world.gen
		store.source = mock
		store.land.clear()
		store.pieces.clear()
		store.raw.clear()
		store.labels.clear()
	s.hud.say("Somebody has left a rather long message here to see where it goes when there is not much room", 60.0)
	s.hud.show_inputs = true
	if Args.has("route"):
		var n := s.nav.nearest_node(s.vehicle.global_position.x + s.world.origin_x + 9000.0, s.vehicle.global_position.z + s.world.origin_z)
		s.nav.go_to(n["cell"], n["name"], int(n["type"]))
		await _wait(3.0)
	await _shot("drive")
	main.open_drive_screen("map")
	var m: MapScreen = main.overlay
	await _wait(3.0)
	await _shot("open")
	for z: float in [0.45, 1.6, 14.0, 55.0]:
		var at := Vector2(1500, 1500) if Args.has("mock") else m._me()
		m._go(at, z)
		await _wait(3.0)
		await _shot("z%s" % z)
	# A level crossing and the platforms of a station, where there are any on the map.
	var seen := {}
	for cell: Vector2i in m.painter.store.labels.keys():
		for l: Dictionary in m.painter.store.labels[cell]:
			var what := "crossing" if l["what"] == "crossing" else String(l.get("kind", "")) if l["what"] == "facility" else ""
			if what in ["crossing", "station"] and not seen.has(what):
				seen[what] = Vector2(float(l["x"]), float(l["z"]))
	for what: String in seen:
		m._go(seen[what], 0.6)
		await _wait(3.0)
		await _shot(what)
	m._go(Vector2(1500, 1500) if Args.has("mock") else m._me(), 3.0)
	await _wait(3.0)
	m.panel.choose_kind(2 if Args.has("mock") else 6)
	m._enter_list()
	UiNav.press("ui_down")
	m._key = true
	await _wait(2.0)
	await _shot("list")
	m._leave_list()
	if not m.panel.items.is_empty():
		m._from_list(m.panel.items[0])
	m._take_aim()
	await _wait(3.0)
	await _shot("card")
	get_tree().quit()
