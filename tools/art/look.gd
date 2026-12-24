extends Node
## Takes pictures of the world from fixed places, so changes can be compared, and
## measures what each part of the picture costs by switching it on and off in turn.
##   godot --windowed --resolution 1920x1080 --path . res://tools/art/look.tscn -- --defaults
##     --places=forest@9.5@fair@road+tree,desert@17@clear@chase   kind @ hour @ weather @ views
##     --out=tests/output/look  --set=graphics/preset=high
##     --cost=ssao+shadow+grass+trees+glow+aa+ssr+fog+road+terrain   measure instead, at the first view

const KINDS := {"any": -1, "hills": 0, "forest": 1, "mountains": 2, "desert": 3, "coast": 4, "farm": 5, "town": 6, "city": 7, "village": 8}

var session: DriveSession
var world: World
var cam: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var g := GraphicsControl.new()
	add_child(g)
	Traffic.apply_preset(Args.text("traffic", "realistic"))
	session = DriveSession.new()
	add_child(session)
	var places := Args.text("places", "forest@9.5@fair@chase").split(",", false)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "start": KINDS.get(places[0].get_slice("@", 0), -1)})
	world = session.world
	world.atmosphere.dynamic_weather = false
	world.atmosphere.time_speed = 0.0
	session.hud.visible = false
	cam = Camera3D.new()
	cam.far = 30000.0
	cam.near = 0.1
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	for place in places:
		await _visit(place)
	get_tree().quit()


func _visit(place: String) -> void:
	var parts := place.split("@")
	var kind := parts[0]
	var hour := float(parts[1]) if parts.size() > 1 else 9.5
	var weather := parts[2] if parts.size() > 2 else "fair"
	var views := (parts[3] if parts.size() > 3 else "chase").split("+")
	var v := session.vehicle
	world.options["start"] = KINDS.get(kind, -1)
	var xf: Transform3D
	if kind.contains(";"):
		xf = world.teleport(float(kind.get_slice(";", 0)), float(kind.get_slice(";", 1)))
	else:
		xf = world.get_spawn()
	v.place(xf)
	session.rig.snap()
	var at := world.atmosphere
	at.time_hours = hour
	at.weather = weather
	at.state = Atmosphere.STATES[weather].duplicate()
	world.wetness = 1.0 if float(at.state[4]) > 0.3 else 0.0
	world.snow_cover = 1.0 if float(at.state[5]) > 0.3 else 0.0
	at.attributes.auto_exposure_speed = 20.0
	for i in 4:
		world.settle()
		await _frames(4)
	await _frames(50)
	if Args.has("mirror"):
		_mirror_ball()
	var tag := kind.replace(";", "_")
	for view in views:
		_aim(view, v)
		world.settle()
		await _frames(45)
		world.settle()
		await _frames(int(Args.number("wait", 45)))
		if Args.has("meadow"):
			# Across the grass beside the road, pictured on the move, to see it pressed down.
			var x := v.global_transform
			x.origin += x.basis.x * Args.number("meadow", 9.0) + Vector3.UP * 0.4
			x.basis = x.basis.rotated(Vector3.UP, Args.number("turn", 0.0))
			v.place(x)
			await _frames(30)
			session.rig.snap()
			for i in int(Args.number("ticks", 90)):
				v.linear_velocity = -v.global_transform.basis.z * Args.number("pace", 9.0)
				await get_tree().physics_frame
		if Args.has("cost"):
			await _costs()
			return
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if Args.has("shrink"):
			img.resize(int(img.get_width() * Args.number("shrink")), int(img.get_height() * Args.number("shrink")), Image.INTERPOLATE_LANCZOS)
		var dir := Args.text("out", "tests/output/look")
		var path := dir if dir.begins_with("/") else ProjectSettings.globalize_path("res://" + dir)
		DirAccess.make_dir_recursive_absolute(path)
		img.save_jpg("%s/%s_%s_%s_%s.jpg" % [path, tag, str(hour).replace(".", ""), weather, view.replace(":", "_")], 0.93)


## Fixed views beside and behind the parked car.
func _aim(view: String, v: Vehicle) -> void:
	session.rig.set_process(view == "chase")
	v.visible = view in ["chase", "side", "front", "follow"]
	if view == "chase":
		cam.current = false
		session.rig.snap()
		for c: Camera3D in session.rig.find_children("*", "Camera3D", true, false):
			c.current = true
		return
	cam.current = true
	cam.fov = 60.0
	var b := v.global_transform
	var f := -b.basis.z
	f.y = 0.0
	f = f.normalized()
	var r := Vector3(-f.z, 0.0, f.x)
	var o := b.origin
	var from := o
	var to := o + f * 30.0
	match view:
		"road": # what a driver sees
			from = o + Vector3.UP * 0.9
			to = from + f * 30.0 - Vector3.UP * 1.0
		"edge": # the side of the road, close
			from = o + r * 1.2 + Vector3.UP * 0.9
			to = o + r * 4.0 + f * 5.0 - Vector3.UP * 0.6
		"tree": # up the verge at the plants
			from = o + r * 3.0 + Vector3.UP * 1.2
			to = from + r * 20.0 + f * 16.0 + Vector3.UP * 3.0
		"follow": # behind the car, whatever the game's own camera does
			from = o - f * 6.2 + Vector3.UP * 2.0
			to = o + f * 6.0 + Vector3.UP * 0.6
		"left":
			from = o - r * 5.0 + Vector3.UP * 1.0
			to = from - r * 20.0 + f * 16.0 + Vector3.UP * 2.0
		"high": # the lie of the land
			from = o + Vector3.UP * 45.0 - f * 30.0
			to = o + f * 300.0
		"back":
			from = o + Vector3.UP * 1.6
			to = from - f * 30.0
		"side":
			from = o + r * 4.6 + f * 2.2 + Vector3.UP * 0.7
			to = o + Vector3.UP * 0.2
		"front":
			from = o + f * 5.5 + r * 2.4 + Vector3.UP * 0.7
			to = o + Vector3.UP * 0.2
	var ground := world.gen.height(from.x + world.origin_x, from.z + world.origin_z)
	from.y = maxf(from.y, ground + 0.6)
	if view.begins_with("site"):
		# site:x:y:z:x:y:z, from and to in the nearest landmark's own metres.
		var p := view.split(":")
		for c in world.landmarks.get_children():
			if (c as Node3D).global_position.distance_to(o) < 900.0:
				from = (c as Node3D).global_transform * Vector3(float(p[1]), float(p[2]), float(p[3]))
				to = (c as Node3D).global_transform * Vector3(float(p[4]), float(p[5]), float(p[6]))
	cam.global_position = from
	cam.look_at(to, Vector3.UP)


func _switch(what: String, on: bool) -> void:
	var at := world.atmosphere
	match what:
		"ssao":
			at.env.ssao_enabled = on
		"ssil":
			at.env.ssil_enabled = on
		"ssr":
			at.env.ssr_enabled = on
		"glow":
			at.env.glow_enabled = on
		"fog":
			at.env.volumetric_fog_enabled = on
		"shadow":
			world.set_meta("no_shadow", not on)
			at.light.shadow_opacity = 1.0
			at.light.directional_shadow_max_distance = _shadow_dist if on else 0.1
		"grass":
			for c: Vector2i in world.scatter.grass_cells:
				if world.scatter.grass_cells[c]["node"] != null:
					world.scatter.grass_cells[c]["node"].visible = on
		"trees":
			for n: Node3D in world.terrain.find_children("Plants*", "Node3D", true, false):
				n.visible = on
		"near", "far", "bush":
			for m: Node3D in world.terrain.find_children("*", "MultiMeshInstance3D", true, false):
				var group := "near" if m.is_in_group("tree_near") else ("far" if (m as MultiMeshInstance3D).multimesh.mesh == Flora.impostor("fir") or (m as MultiMeshInstance3D).multimesh.mesh == Flora.impostor("broadleaf") or m.is_in_group("tree_far") else "bush")
				if group == what:
					m.visible = on
		"terrain":
			for k: Vector3i in world.terrain.chunks:
				if world.terrain.chunks[k].has("node"):
					world.terrain.chunks[k]["node"].transparency = 0.0
					world.terrain.chunks[k]["node"].layers = 1 if on else 0
		"road":
			world.roads.visible = on
		"aa":
			get_viewport().use_taa = on
		"water":
			world.water.visible = on
		"probe":
			if world.get("car_probe") != null:
				world.car_probe.enabled = on
		"sky":
			at.env.sky.process_mode = Sky.PROCESS_MODE_REALTIME if on else Sky.PROCESS_MODE_INCREMENTAL


var _shadow_dist := 320.0


## Switches each part off and on again several times and compares the middle values,
## which holds up even when other programs are using the graphics chip.
## A mirror ball above the road, to see what cars mirror.
func _mirror_ball() -> void:
	var ball := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.9
	mesh.height = 1.8
	ball.mesh = mesh
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nglobal uniform samplerCube car_env;\nglobal uniform float car_env_on;\nvoid fragment() { ALBEDO = vec3(0.9); METALLIC = 1.0; ROUGHNESS = 0.02; vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz; RADIANCE = vec4(textureLod(car_env, r, 0.0).rgb, car_env_on); }"
	m.shader = sh
	ball.material_override = m
	ball.layers = 1 << (CarProbe.CAR_LAYER - 1)
	session.vehicle.add_child(ball)
	ball.position = Vector3(0.0, 2.4, 0.0)


func _costs() -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	get_tree().paused = true
	if world.car_probe != null:
		world.car_probe.process_mode = Node.PROCESS_MODE_ALWAYS
	_shadow_dist = world.atmosphere.light.directional_shadow_max_distance
	var parts := Args.text("cost").split("+")
	var base: Array[float] = []
	var out := {}
	var times := {}
	for p in parts:
		out[p] = []
		times[p] = []
	for round_n in int(Args.number("rounds", 6)):
		for p in parts:
			var on := await _gpu(vp)
			var on_time := await _clock()
			_switch(p, false)
			await _frames(4)
			var off := await _gpu(vp)
			var off_time := await _clock()
			(times[p] as Array).append(on_time - off_time)
			_switch(p, true)
			await _frames(4)
			base.append(on)
			(out[p] as Array).append(on - off)
	base.sort()
	print("COST whole picture: best %.1f ms, middle %.1f ms (%s, %s)" % [base[0], base[base.size() / 2], get_viewport().size, Settings.v("graphics/preset")])
	for p in parts:
		var a: Array = out[p]
		a.sort()
		var w: Array = times[p]
		w.sort()
		print("COST   %-8s %.2f ms   (%.2f to %.2f)   by the clock %.2f ms" % [p, a[a.size() / 2], a[0], a[a.size() - 1], w[w.size() / 2]])


## Average time from one frame to the next, which also counts work outside the main picture.
func _clock() -> float:
	var from := Time.get_ticks_usec()
	await _frames(36)
	return (Time.get_ticks_usec() - from) / 36000.0


func _gpu(vp: RID) -> float:
	var a: Array[float] = []
	for i in 9:
		await get_tree().process_frame
		a.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	a.sort()
	return a[2]
