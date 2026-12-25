extends Node
## Makes the far-away pictures of the trees: renders the real tree mesh from the
## front and from the side, once for colour and once for surface direction, and
## lays all of them out on one sheet (see Flora.FAR_COLS).
##   tools/godot_run.sh 200 --windowed res://tools/art/bake_impostors.tscn

const CELL := Vector2i(340, 512)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.size = CELL * 2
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
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.near = 1.0
	cam.far = 200.0
	vp.add_child(cam)
	# Trees are not as wide for their height as the cell is: the tree is stretched to fill it.
	var holder := MeshInstance3D.new()
	vp.add_child(holder)
	RenderingServer.global_shader_parameter_set("wind_vector", Vector3.ZERO)
	RenderingServer.global_shader_parameter_set("season_tint", Vector3.ONE)
	RenderingServer.global_shader_parameter_set("snow_cover", 0.0)
	var sheets: Array[Image] = []
	for i in 2:
		sheets.append(Image.create(CELL.x * Flora.FAR_COLS, CELL.y * TreeBuilder.VARIANTS * 2, false, Image.FORMAT_RGBA8))
	for col in Flora.FAR_COLS:
		var bare := col >= TreeBuilder.TREES
		var kind: String = Flora.FAR_BARE[col - TreeBuilder.TREES] if bare else TreeBuilder.KINDS[col]
		var size := TreeBuilder.far_size(kind)
		cam.size = size.y
		cam.position = Vector3(0.0, size.y * 0.47, 60.0)
		var stretch := size.y * float(CELL.x) / float(CELL.y) / size.x
		for variant in TreeBuilder.VARIANTS:
			for side in 2:
				holder.mesh = Flora.near_mesh(kind, variant)
				var turn := Basis(Vector3.UP, -PI * 0.5 * side)
				holder.basis = Basis.from_scale(Vector3(stretch, 1.0, 1.0)) * turn
				for pass_i in 2:
					holder.material_override = Flora.material(kind, pass_i + 1 + (2 if bare else 0))
					for i in 4:
						await RenderingServer.frame_post_draw
					var img := vp.get_texture().get_image()
					img.convert(Image.FORMAT_RGBA8)
					img.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
					sheets[pass_i].blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(col * CELL.x, (variant * 2 + side) * CELL.y))
		print("baked ", kind)
	# The direction picture: undo the screen's colour curve, and point
	# straight out wherever there is no tree.
	var normal := sheets[1]
	var data := normal.get_data()
	var out := PackedByteArray()
	out.resize(data.size() / 4 * 3)
	var curve := PackedByteArray()
	for v in 256:
		curve.append(int(round(Color(v / 255.0, 0.0, 0.0).srgb_to_linear().r * 255.0)))
	for i in data.size() / 4:
		var solid := data[i * 4 + 3] >= 128
		out[i * 3] = curve[data[i * 4]] if solid else 128
		out[i * 3 + 1] = curve[data[i * 4 + 1]] if solid else 128
		out[i * 3 + 2] = curve[data[i * 4 + 2]] if solid else 255
	sheets[0].save_webp(Flora.FAR_ALBEDO, true, 0.92)
	Image.create_from_data(normal.get_width(), normal.get_height(), false, Image.FORMAT_RGB8, out).save_webp(Flora.FAR_NORMAL, true, 0.92)
	get_tree().quit(0)
