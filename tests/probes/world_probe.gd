extends SceneTree
## Times the world generator and draws an overview of the land into tests/output.
##   godot --headless --path . -s tests/probes/world_probe.gd

func _initialize() -> void:
	var gen := WorldGen.new()
	gen.set_seed(20261224)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/output"))
	var t := Time.get_ticks_msec()
	var tile := gen.map_tile(-38400.0, -38400.0, 120.0, 640)
	print("land of 77 km for the map: %d ms, from %.0f to %.0f m" % [Time.get_ticks_msec() - t, tile["low"], tile["high"]])
	Image.create_from_data(643, 643, false, Image.FORMAT_RGBA8, tile["cover"]).save_png("res://tests/output/map_cover.png")
	t = Time.get_ticks_msec()
	var spawn := gen.find_spawn(0.0, 0.0, -1)
	print("find_spawn: %d ms -> %s" % [Time.get_ticks_msec() - t, str(spawn)])
	t = Time.get_ticks_msec()
	for i in 16:
		gen.build_chunk(0, i % 4, i / 4, true)
	print("16 near chunks with collision: %d ms" % (Time.get_ticks_msec() - t))
	t = Time.get_ticks_msec()
	for i in 16:
		gen.build_chunk(3, i % 4, i / 4, false)
	print("16 far chunks: %d ms" % (Time.get_ticks_msec() - t))
	var road := gen.get_road(spawn.get("ci", 0), spawn.get("cj", 0), spawn.get("dir", 0))
	print("road: length %.0f m, class %d, points %d" % [road.get("length", 0.0), road.get("cls", -1), road.get("y", PackedFloat32Array()).size()])
	t = Time.get_ticks_msec()
	var sec := gen.build_road_section(spawn.get("ci", 0), spawn.get("cj", 0), spawn.get("dir", 0), 0, 40, 1)
	print("road section: %d ms, keys %s" % [Time.get_ticks_msec() - t, str(sec.keys())])
	t = Time.get_ticks_msec()
	var sc := gen.build_scatter(0, 0, 0)
	var gr := gen.build_grass(0, 0, 32.0, 0.6)
	print("scatter+grass: %d ms, scatter keys %s, grass blades %d" % [Time.get_ticks_msec() - t, str(sc.keys()), gr.size() / 16])
	quit(0)
