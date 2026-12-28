extends SceneTree
## How long the first cell of a world takes, and the cells after it, over many seeds.
##   tools/godot_run.sh 100 --headless -s tests/probes/rail_ticks.gd


func _init() -> void:
	var first := PackedFloat32Array()
	var later := PackedFloat32Array()
	for world_seed in range(1, 41):
		var gen := WorldGen.new()
		gen.set_seed(world_seed)
		for i in 9:
			var t := Time.get_ticks_usec()
			gen.get_cell(i % 3 * 4, floori(i / 3.0) * 4)
			(first if i == 0 else later).append((Time.get_ticks_usec() - t) / 1000.0)
	for list: PackedFloat32Array in [first, later]:
		list.sort()
		print("CELL middle %.0f ms, a tenth above %.0f, most %.0f" % [list[list.size() / 2], list[list.size() * 9 / 10], list[-1]])
	quit()
