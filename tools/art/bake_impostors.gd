extends Node
## Makes the far-away pictures of each tree: renders the real tree mesh from
## the side, once for colour and once for surface direction.
##   tools/godot_run.sh 120 --windowed res://tools/art/bake_impostors.tscn

const CELL := 512


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	var holder := MeshInstance3D.new()
	vp.add_child(holder)
	RenderingServer.global_shader_parameter_set("wind_vector", Vector3.ZERO)
	RenderingServer.global_shader_parameter_set("season_tint", Vector3.ONE)
	RenderingServer.global_shader_parameter_set("snow_cover", 0.0)
	for kind: String in ["fir", "broadleaf", "pine", "acacia"]:
		var size: Vector2 = TreeBuilder.SIZE[kind]
		var w := size.y * 1.12
		var hh := size.x * 1.06
		var vw := CELL if w >= hh else int(round(CELL * w / hh))
		var vh := CELL if hh >= w else int(round(CELL * hh / w))
		vp.size = Vector2i(vw, vh)
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.size = hh
		cam.position = Vector3(0.0, hh * 0.47, 60.0)
		cam.near = 1.0
		cam.far = 200.0
		var sheets: Array[Image] = [Image.create(CELL * TreeBuilder.VARIANTS, CELL, false, Image.FORMAT_RGBA8), Image.create(CELL * TreeBuilder.VARIANTS, CELL, false, Image.FORMAT_RGBA8)]
		for variant in TreeBuilder.VARIANTS:
			for pass_i in 2:
				holder.mesh = Flora.near_mesh(kind, variant, pass_i + 1)
				for i in 4:
					await RenderingServer.frame_post_draw
				var img := vp.get_texture().get_image()
				img.convert(Image.FORMAT_RGBA8)
				img.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
				sheets[pass_i].blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(variant * CELL, 0))
		# The direction picture: undo the screen's colour curve, and point
		# straight out wherever there is no tree.
		var normal := sheets[1]
		var out := Image.create(normal.get_width(), normal.get_height(), false, Image.FORMAT_RGB8)
		for y in normal.get_height():
			for x in normal.get_width():
				var c := normal.get_pixel(x, y)
				if c.a < 0.5:
					out.set_pixel(x, y, Color(0.5, 0.5, 1.0))
				else:
					var l := c.srgb_to_linear()
					out.set_pixel(x, y, Color(l.r, l.g, l.b))
		sheets[0].save_png("res://assets/foliage/impostor_%s_albedo.png" % kind)
		out.save_png("res://assets/foliage/impostor_%s_normal.png" % kind)
		print("baked ", kind)
	get_tree().quit(0)
