extends Node
## Takes pictures of every page of the update window over the title, in several shapes of window.
##   tools/godot_run.sh 90 --windowed res://tests/probes/update_look.tscn -- --quit=80
## They go to tests/output/update-*.png.

const NEWS := ["A garage with paint, wheels, tints and number plates for every vehicle.", "New sky, clouds, light, shadows, foliage, roads and car paint.", "Much less stutter as the world loads.", "The game no longer hangs when it is closed while a drive is still loading. This mostly affected computers with few…", "Retuned physics and cameras for each vehicle."]
const SHAPES := [["16x9", Vector2i(1600, 900), 1.0], ["16x10", Vector2i(1440, 900), 1.0], ["small", Vector2i(960, 600), 1.0], ["large-text", Vector2i(1280, 720), 1.4]]


func _ready() -> void:
	# With it on, a window behind another one gets no frames at all.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute("res://tests/output")
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(UiNav.new())
	for shape: Array in SHAPES:
		Settings.put_base("ui/text_scale", shape[2])
		get_window().size = shape[1]
		await get_tree().create_timer(0.5).timeout
		var back := TextureRect.new()
		back.texture = UiPictures.place(2)
		back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		layer.add_child(UiKit.fill(back))
		var menu := MainMenu.new()
		menu.at_title = shape[0] != "16x10"
		layer.add_child(menu)
		for page: String in ["offer", "fetching", "installing", "problem", "hand", "offer-hand"]:
			var up := Updater.new()
			add_child(up)
			up.version = "2.0.0"
			up.place = {"app": "", "how": "hand" if page.contains("hand") else "swap", "why": "disk", "kind": "dmg"}
			up.release = {"version": "2.0.1", "file": "x", "size": 294530111, "digest": "", "news": PackedStringArray(NEWS)}
			up.state = Updater.Is.FOUND
			match page:
				"fetching":
					up._now = true
					up._fetch = UpdateFetch.new()
					up._fetch.got = 121_000_000
					up.state = Updater.Is.FETCHING
				"installing": up.state = Updater.Is.PREPARING
				"problem": up.problem = "The download was damaged, so it has been thrown away. You still have 2.0.0."
				"hand":
					up._now = true
					up.state = Updater.Is.FETCHED
			var w := UpdateWindow.new()
			w.updater = up
			layer.add_child(w)
			await get_tree().create_timer(0.7).timeout
			if DisplayServer.window_can_draw():
				await RenderingServer.frame_post_draw
			else:
				for i in 4: # behind another window there is no next frame to wait for
					RenderingServer.force_draw(false)
			get_viewport().get_texture().get_image().save_png("res://tests/output/update-%s-%s.png" % [shape[0], page])
			w.queue_free()
			up.queue_free()
		menu.queue_free()
		back.queue_free()
		await get_tree().process_frame
	get_tree().quit()
