extends Node
## Pictures of one and the same place, standing still and arriving there at speed, with every way of scaling, smoothing
## and blurring, and how sharp each is: the contrast of its edges beside those of the full picture at rest.
##   tools/godot_run.sh 280 --windowed --resolution 1512x950 res://tests/sharp_look.tscn -- --out=/folder [--start=8]
## [--case=a,b] takes only some of them. It says as well what a frame costs, which means something only when alone.

const FAR_BACK := 45.0 # metres of road before the place

## name: scale, upscaler, smoothing, motion blur
const CASES := {
	"full": [1.0, "off", "best", 0],
	"s34": [0.34, "metalfx", "best", 0],
	"s40": [0.40, "metalfx", "best", 0],
	"s51": [0.51, "metalfx", "best", 0],
	"s60": [0.60, "metalfx", "best", 0],
	"s70": [0.70, "metalfx", "best", 0],
	"s80": [0.80, "metalfx", "best", 0],
	"s51_fast": [0.51, "metalfx", "fast", 0],
	"s51_temporal": [0.51, "metalfx_temporal", "best", 0],
	"s60_temporal": [0.60, "metalfx_temporal", "best", 0],
	"s51_fsr2": [0.51, "fsr2", "best", 0],
	"s70_temporal": [0.70, "metalfx_temporal", "best", 0],
	"s70_blur": [0.70, "metalfx", "best", 1],
	"s38_clear": [0.38, "metalfx", "clear", 0],
	"s45_clear": [0.45, "metalfx", "clear", 0],
	"s51_clear": [0.51, "metalfx", "clear", 0],
	"s60_clear": [0.60, "metalfx", "clear", 0],
	"s70_clear": [0.70, "metalfx", "clear", 0],
	"now": [-1.0, "auto", "auto", 0], # what the level does by itself
	"now_least": [-GraphicsControl.FLOOR, "auto", "auto", 0], # and the softest that it may become
	"now_blur": [-1.0, "auto", "auto", 1],
	"s60_fsr2": [0.60, "fsr2", "best", 0],
}

var out := ""
var main: Node
var eye: Camera3D
var base := 0.0


func _ready() -> void:
	_run.call_deferred()


## The strength of the edges in the middle of the picture: the mean of the steepest twentieth.
static func edges(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var part := img.get_region(Rect2i(int(w * 0.14), int(h * 0.36), int(w * 0.72), int(h * 0.30)))
	part.convert(Image.FORMAT_L8)
	var d := part.get_data()
	var pw := part.get_width()
	var ph := part.get_height()
	var count := PackedInt32Array()
	count.resize(511)
	for y in range(0, ph - 1, 2):
		for x in range(0, pw - 1, 2):
			var i := y * pw + x
			count[absi(d[i] - d[i + 1]) + absi(d[i] - d[i + pw])] += 1
	var most := int((ph / 2) * (pw / 2) * 0.05)
	var n := 0
	var sum := 0.0
	for v in range(510, -1, -1):
		var take := mini(count[v], most - n)
		sum += take * v
		n += take
		if n >= most:
			break
	return sum / maxf(n, 1.0)


## The mean difference of two pictures in the middle, in steps of 255.
static func glitter(a: Image, b: Image) -> float:
	var data: Array[PackedByteArray] = []
	for img: Image in [a, b]:
		var w := img.get_width()
		var h := img.get_height()
		var part := img.get_region(Rect2i(int(w * 0.14), int(h * 0.36), int(w * 0.72), int(h * 0.30)))
		part.convert(Image.FORMAT_L8)
		data.append(part.get_data())
	var sum := 0
	for i in range(0, data[0].size(), 5):
		sum += absi(data[0][i] - data[1][i])
	return sum * 5.0 / data[0].size()


## One frame of a slow roll towards this spot.
func _still_at(at: Transform3D) -> Image:
	for i in range(8, -1, -1):
		eye.global_transform = Transform3D(at.basis, at.origin + at.basis.z * 0.02 * i)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _setup(c: Array) -> void:
	Settings.put_base("graphics/auto_scale", false)
	Settings.put_base("graphics/auto_adapt", false)
	var scale: float = c[0]
	if scale < 0.0:
		var own: float = GraphicsControl.AUTO_HEIGHT[GraphicsControl.LEVELS.find(Args.text("level", "high"))]
		scale = -scale * minf(own / get_window().size.y, 1.0)
	Settings.put_base("graphics/render_scale", scale)
	Settings.put_base("graphics/upscaler", c[1])
	Settings.put_base("graphics/smoothing", c[2])
	main.graphics.apply()


## Comes along the road to the place at this speed and takes the picture in the frame in which it is there.
func _arrive(place: Transform3D, kmh: float, blur: SpeedBlur, blurred: bool) -> Image:
	var back := place.basis.z * Vector3(1.0, 0.0, 1.0)
	back = back.normalized()
	var left := FAR_BACK if kmh > 0.0 else 0.0
	blur.strength = clampf((kmh - 90.0) / 220.0, 0.0, 1.0) * 0.045 if blurred else 0.0
	if kmh <= 0.0:
		eye.global_transform = place
		await get_tree().create_timer(1.2).timeout
	while left > 0.0:
		eye.global_transform = Transform3D(place.basis, place.origin + back * left)
		await get_tree().process_frame
		left -= get_process_delta_time() * kmh / 3.6
	eye.global_transform = place
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _run() -> void:
	out = Args.text("out", "user://")
	Traffic.apply_preset("empty")
	Settings.put_base("world/weather", "clear")
	main = load("res://game/main.tscn").instantiate()
	main.heedless = true
	add_child(main)
	while main.menu == null:
		await get_tree().process_frame
	Settings.put_base("graphics/preset", Args.text("level", "high"))
	main.begin_drive({"scene": "world", "vehicle": "coupe", "start": int(Args.number("start", 8)), "seed": 20261224, "time": 8.8, "weather": "clear"})
	while main.loading != null or main._moving:
		await get_tree().process_frame
	var s: DriveSession = main.session
	s.hud.visible = false
	s.vehicle.freeze = true
	await get_tree().create_timer(3.0).timeout
	eye = Camera3D.new()
	s.add_child(eye)
	eye.fov = 62.0
	eye.far = 12000.0
	eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var car := s.vehicle.global_transform
	var place := Transform3D(Basis(Vector3.UP, car.basis.get_euler().y), car.origin + Vector3.UP * 1.9 - car.basis.z * 4.0)
	eye.global_transform = place
	eye.make_current()
	var blur := SpeedBlur.shared()
	var comp := Compositor.new()
	comp.compositor_effects = [blur]
	eye.compositor = comp
	await get_tree().create_timer(2.0).timeout
	var only := Args.text("case").split(",", false)
	for name: String in CASES:
		if not only.is_empty() and not name in only and name != "full":
			continue
		_setup(CASES[name])
		await get_tree().create_timer(1.0).timeout
		var words := "%-13s" % name
		for kmh: float in [0.0, 40.0, 100.0]:
			var img := await _arrive(place, kmh, blur, CASES[name][3] == 1)
			var e := edges(img)
			if name == "full" and kmh == 0.0:
				base = e
				print("window %s" % img.get_size())
			words += "  %3.0f km/h %5.1f = %3.0f%%" % [kmh, e, 100.0 * e / base]
			img.save_png(out.path_join("%s_%d.png" % [name, int(kmh)]))
		# How much it glitters: two pictures on the way, two centimetres apart, hardly differ if it does not.
		var a := await _still_at(Transform3D(place.basis, place.origin + place.basis.z * 0.02))
		var b := await _still_at(place)
		words += "  glitter %.2f" % glitter(a, b)
		var cost := 0.0
		var ms := 0.0
		for i in 60:
			await get_tree().process_frame
			cost += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()) / 60.0
			ms += get_process_delta_time() * 1000.0 / 60.0
		print("%s   graphics chip %.1f ms, a frame %.1f ms" % [words, cost, ms])
	get_tree().quit()
