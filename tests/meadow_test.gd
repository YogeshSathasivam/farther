extends Node
## Drives vehicles through standing maize and tall grass and looks out of the driver's seat: no plant may show
## inside the car. It needs a window.
##   tools/godot_run.sh 280 --windowed --resolution 960x540 res://tests/meadow_test.tscn -- --quit=270 [--all] [--vehicle=coupe] [--pictures]
## The grass is painted in a glaring colour. Then a green box just outside the car shows where the view goes out through
## a window or a mirror. Glare anywhere else is grass inside the car. At first the protection is switched off, to see that
## the test would notice.

const SMALL := Vector2i(240, 135)
## Points on the edge of a window frame may be taken for grass. Unprotected cars show from 170 to 16000.
const FEW := 6

var failures := 0
var session: DriveSession
var world: World


func _ready() -> void:
	process_priority = 100 # after the world has had its say
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var list: Array = ["hatchback", "supercar", "lorry", "bus"]
	if Args.has("all"):
		list = VehicleSpecs.ORDER.duplicate()
	if Args.has("vehicle"):
		list = [Args.text("vehicle")]
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": list[0], "seed": 42})
	world = session.world
	world.sync_loading = true
	session.hud.hidden_for_photo = true
	for what: String in ["maize", "pasture"]:
		var spot := _field(what)
		check(not spot.is_empty(), "there is a level field: %s" % what)
		if spot.is_empty():
			continue
		for id: String in list:
			await _look(id, what, spot)
	print("MEADOW TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## A stretch of 90 m without a road or a slope: [x, z, direction].
func _field(what: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 60000:
		var at := Vector2(-9670.0 + rng.randf_range(-2500.0, 2500.0), 39376.0 + rng.randf_range(-2500.0, 2500.0))
		var dir := Vector2.from_angle(rng.randf() * TAU)
		var good := true
		var low := INF
		var high := -INF
		for k in 7:
			var p := at + dir * (k * 15.0 - 10.0)
			if world.gen.crop_at(p.x, p.y) != what:
				good = false
				break
			var h: float = world.gen.surface_at(p.x, p.y)[6]
			low = minf(low, h)
			high = maxf(high, h)
		if good and high - low < 3.0 and not world.gen.nearest_road(at.x, at.y, 60.0).get("found", false):
			return [at.x, at.y, dir]
	return []


func _look(id: String, what: String, spot: Array) -> void:
	var dir: Vector2 = spot[2]
	var facing := Vector3(dir.x, 0.0, dir.y)
	session.spawn_vehicle(id, world.teleport(spot[0], spot[1], facing, 0.0))
	world.settle()
	var v := session.vehicle
	for i in 90:
		await get_tree().process_frame
	if Args.has("pictures"):
		for mode: int in [3, 2, 0]:
			session.rig.preview(mode, 0.0)
			await _shot(12, "%s_%s_%d" % [what, id, mode])
	var box := _box(v)
	var plain: Shader = world.scatter.grass_material.shader
	var glare := Shader.new()
	glare.code = plain.code.replace("\tALBEDO = col;", "\tALBEDO = vec3(0.0);\n\tEMISSION = vec3(3.0, 0.0, 3.0);")
	assert(glare.code != plain.code)
	world.scatter.grass_material.shader = glare
	# First where it stands in the middle of the field.
	if what == "maize" and id != "lorry": # its floor is higher than any plant
		_open = true
		var got := await _leak(-1.2, box, "open_%s" % id)
		_open = false
		check(got.x > FEW * 10, "%s: with the protection off it is noticed (%d points)" % [id, got.x])
	var worst := 0
	var seen := 0
	for fast: bool in [false, true]:
		for turn: float in [0.0, 1.2, -1.2]:
			if fast:
				_pushed = v
				await get_tree().create_timer(0.8).timeout
			var got := await _leak(turn, box, "%s_%s_%s_%.1f" % [what, id, "40" if fast else "0", turn])
			worst = maxi(worst, got.x)
			seen = maxi(seen, got.y)
		_pushed = null
	check(seen > 200, "%s, %s: grass shows through the windows (%d of %d points)" % [id, what, seen, SMALL.x * SMALL.y])
	check(worst <= FEW, "%s, %s: none inside, standing and at 40 km/h (at most %d points)" % [id, what, worst])
	world.scatter.grass_material.shader = plain


var _pushed: Vehicle
var _open := false # the plants grow as if there were no floor over them


func _physics_process(_dt: float) -> void:
	if _pushed != null:
		var flat := -_pushed.global_basis.z * 11.1
		_pushed.linear_velocity = Vector3(flat.x, _pushed.linear_velocity.y, flat.z)


func _process(_dt: float) -> void:
	var air := get_viewport().find_world_3d().environment
	if air != null and session != null:
		air.glow_enabled = false # or the glare would spill over the window frames
	if _open:
		RenderingServer.global_shader_parameter_set("car_half", Vector4(50.0, 1000.0, 50.0, 1001.0)) # a floor no plant reaches


func _box(v: Vehicle) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(float(v.spec["width"]) + 1.6, float(v.spec["height"]) + 1.0, float(v.spec["length"]) + 1.6)
	mesh.flip_faces = true
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.0, 1.0, 0.0)
	mesh.material = m
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = Vector3(0.0, mesh.size.y * 0.5 + float(v.spec["clearance"]) * 0.7, VehicleSpecs.body_middle(v.spec))
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	box.visible = false
	v.add_child(box)
	return box


func _shot(frames: int, name := "") -> Image:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if name != "" and Args.has("pictures"):
		image.save_jpg("res://tests/output/meadow_%s.jpg" % name, 0.9)
	image.convert(Image.FORMAT_RGB8)
	image.resize(SMALL.x, SMALL.y, Image.INTERPOLATE_BILINEAR)
	return image


func _grass(on: bool) -> void:
	for cell: Dictionary in world.scatter.grass_cells.values():
		if cell.get("node") != null:
			(cell["node"] as Node3D).visible = on


## [points with grass inside the car, points with grass seen through the windows]
func _leak(turn: float, box: MeshInstance3D, name: String) -> Vector2i:
	session.rig.preview(3, turn)
	if turn != 0.0: # down at the floor and the doors
		session.rig.set("_look_pitch", 0.5)
		session.rig.set("_peek_pitch", 0.5)
	var with := await _shot(8, name)
	_grass(false)
	var without := await _shot(2)
	box.visible = true
	var out := await _shot(2)
	box.visible = false
	_grass(true)
	var window := PackedByteArray()
	window.resize(SMALL.x * SMALL.y)
	for y in SMALL.y:
		for x in SMALL.x:
			var c := out.get_pixel(x, y)
			if c.g - maxf(c.r, c.b) > 0.12:
				# With a rim, because the car moves a little between two pictures.
				for q in range(maxi(y - 3, 0), mini(y + 4, SMALL.y)):
					for p in range(maxi(x - 3, 0), mini(x + 4, SMALL.x)):
						window[q * SMALL.x + p] = 1
	var got := Vector2i.ZERO
	for y in SMALL.y:
		for x in SMALL.x:
			var a := with.get_pixel(x, y)
			var b := without.get_pixel(x, y)
			if minf(a.r, a.b) - a.g > 0.2 and minf(a.r, a.b) - a.g - (minf(b.r, b.b) - b.g) > 0.15:
				if window[y * SMALL.x + x] == 0:
					got.x += 1
					with.set_pixel(x, y, Color.YELLOW)
				else:
					got.y += 1
	if got.x > 0 and Args.has("pictures"):
		with.save_png("res://tests/output/meadow_%s_leak.png" % name)
	return got
