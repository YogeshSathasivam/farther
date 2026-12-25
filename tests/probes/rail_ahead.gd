extends SceneTree
## How long cells of the world take as the game asks for them on a drive: the railways round about are worked out
## ahead of them (AHEAD in game/world/rail/rails.gd), which is counted apart.
##   tools/godot_run.sh 100 --headless -s tests/probes/rail_ahead.gd


func _init() -> void:
	var cells := PackedFloat32Array()
	var ahead := PackedFloat32Array()
	for world_seed in range(1, 13):
		var gen := WorldGen.new()
		gen.set_seed(world_seed)
		var done := {}
		for step in 9:
			for dj in range(-2, 3):
				for di in range(-2, 3):
					var c := Vector2i(step + di, dj)
					if done.has(c):
						continue
					done[c] = true
					var t := Time.get_ticks_usec()
					gen.get_cell(c.x, c.y)
					if step > 0:
						cells.append((Time.get_ticks_usec() - t) / 1000.0)
			var x := step * 3000.0 + 1500.0
			var t := Time.get_ticks_usec()
			gen.get_rails_near(x - 13000.0, 1500.0 - 13000.0, x + 13000.0, 1500.0 + 13000.0)
			if step > 0:
				ahead.append((Time.get_ticks_usec() - t) / 1000.0)
	for list: PackedFloat32Array in [cells, ahead]:
		list.sort()
		var sum := 0.0
		for v in list:
			sum += v
		print("%s: mean %.1f ms, middle %.0f, a tenth above %.0f, most %.0f" % ["CELLS" if list == cells else "LINES AHEAD", sum / list.size(), list[list.size() / 2], list[list.size() * 9 / 10], list[-1]])
	quit()
