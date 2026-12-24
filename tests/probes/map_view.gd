extends Node
## Pictures of the map painter by itself, to look at.
##   tools/godot_run.sh 60 --windowed --resolution 1600x900 res://tests/probes/map_view.tscn -- --quit=1 --mock --mpp=0.5,2,8,30 --night=0 --tilt --at=1500,1500

func _ready() -> void:
	var store := MapStore.new()
	var gen := WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20261224)))
	store.source = MapMock.new() if Args.has("mock") else MapSource.new()
	store.source.gen = gen
	store.at_once = 6
	store.most_land = 400
	add_child(store)
	var size := Vector2i(get_viewport().get_visible_rect().size)
	if Args.has("size"):
		var parts := Args.text("size").split("x")
		size = Vector2i(int(parts[0]), int(parts[1]))
	var p := MapPainter.new()
	add_child(p)
	p.setup(store, size, Args.has("tilt"))
	p.points = Args.number("points", 1.0)
	p.set_night(Args.number("night", 0.0))
	var at := Args.text("at", "1500,1500").split(",")
	if Args.has("route"):
		var r := PackedFloat64Array()
		for k in 60:
			r.append_array(PackedFloat64Array([float(at[0]) + sin(k * 0.1) * 60.0, float(at[1]) + 200.0 - k * 30.0]))
		p.set_route(r)
		p.set_progress(150.0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/output"))
	var layer := Control.new()
	layer.size = Vector2(size)
	var pic := TextureRect.new()
	pic.texture = p.view.get_texture()
	layer.add_child(pic)
	var words := MapLabels.new()
	words.painter = p
	words.store = store
	words.size = Vector2(size) / p.points
	words.scale = Vector2.ONE * p.points
	layer.add_child(words)
	var shot := SubViewport.new()
	shot.size = size
	shot.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	shot.add_child(layer)
	add_child(shot)
	for part in Args.text("mpp", "2").split(","):
		p.look(float(at[0]), float(at[1]), float(part), deg_to_rad(Args.number("heading", 0.0)))
		var from := Time.get_ticks_msec()
		for k in 60:
			p.step(0.1)
			store.settle()
		print("%s m a point: ready in %d ms, %d squares, %d pieces" % [part, Time.get_ticks_msec() - from, store.land.size(), store.pieces.size()])
		var t := Time.get_ticks_usec()
		words.again()
		for k in 20:
			words.step(0.05)
		print("  names: %d in %.1f ms for 20 frames" % [words.items.size(), (Time.get_ticks_usec() - t) / 1000.0])
		for k in 4:
			p.moved = true
			p.step(0.1)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		shot.get_texture().get_image().save_png("res://tests/output/map_%s_%s.png" % [Args.text("label", "view"), part])
	get_tree().quit()
