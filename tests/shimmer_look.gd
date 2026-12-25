extends Node
## How much the picture shimmers on the road: one and the same way, picture after picture, with each kind of smoothing,
## and once drawn at twice the size as the truth. tools/art/shimmer.py takes them apart: what changes from one picture
## to the next in the error alone is shimmer; what moves because we drive is not.
##   tools/godot_run.sh 280 --windowed --resolution 3024x1900 res://tests/shimmer_look.tscn -- --windowed --out=/folder
##     [--start=8] [--time=22] [--weather=rain] [--level=medium] [--case=clear,msaa] [--kmh=30,60,100]

const FRAMES := 16

## name: share of the level's own sharpness, smoothing, MSAA
const CASES := {
	"truth": [0.0, "none", 0],
	"clear": [1.0, "clear", 0],
	"time": [1.0, "best", 0],
	"msaa": [1.0, "clear", 1],
	"fast": [1.0, "fast", 0],
}

var out := ""
var main: Node
var eye: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _run() -> void:
	out = Args.text("out", "user://")
	Traffic.apply_preset("empty")
	main = load("res://game/main.tscn").instantiate()
	main.heedless = true
	add_child(main)
	while main.menu == null:
		await get_tree().process_frame
	var level := Args.text("level", "high")
	Settings.put_base("graphics/preset", level)
	Settings.put_base("graphics/auto_adapt", false)
	main.begin_drive({"scene": "world", "vehicle": "coupe", "start": int(Args.number("start", 8)), "seed": 20261224, "time": Args.number("time", 8.8), "weather": Args.text("weather", "clear")})
	while main.loading != null or main._moving:
		await get_tree().process_frame
	var s: DriveSession = main.session
	s.hud.visible = false
	s.vehicle.freeze = true
	eye = Camera3D.new()
	s.add_child(eye)
	eye.fov = 62.0
	eye.far = 12000.0
	eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var car := s.vehicle.global_transform
	var place := Transform3D(Basis(Vector3.UP, car.basis.get_euler().y), car.origin + Vector3.UP * 1.9 - car.basis.z * 4.0)
	eye.global_transform = place
	var lens := CameraAttributesPractical.new() # a fixed one: with time standing still no eye gets used to the light
	eye.attributes = lens
	eye.make_current()
	s.vehicle.visible = false
	await _wait(5.0)
	var want := Args.number("bright", 0.42 if Args.number("time", 8.8) < 19.0 else 0.09)
	for i in 8:
		await RenderingServer.frame_post_draw
		var small := get_viewport().get_texture().get_image()
		small.resize(64, 40, Image.INTERPOLATE_BILINEAR)
		small.convert(Image.FORMAT_L8)
		var sum := 0.0
		for v: int in small.get_data():
			sum += v / 255.0
		lens.exposure_multiplier *= clampf(want / maxf(sum / 2560.0, 0.01), 0.3, 3.0)
	Engine.time_scale = 0.0 # wind, clouds and rain stand still: only we move
	var own: float = GraphicsControl.AUTO_HEIGHT[GraphicsControl.LEVELS.find(level)]
	var only := Args.text("case").split(",", false)
	for name: String in CASES:
		if not only.is_empty() and name != "truth" and not name in only:
			continue
		var c: Array = CASES[name]
		Settings.put_base("graphics/auto_scale", false)
		Settings.put_base("graphics/upscaler", "auto" if c[0] > 0.0 else "off")
		Settings.put_base("graphics/smoothing", c[1])
		Settings.put_base("graphics/render_scale", c[0] * minf(own / get_window().size.y, 1.0) if c[0] > 0.0 else 1.0)
		main.graphics.apply()
		var vp := get_viewport()
		vp.msaa_3d = c[2] as Viewport.MSAA
		if name == "truth":
			vp.scaling_3d_scale = 2.0
			vp.msaa_3d = Viewport.MSAA_2X
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
		eye.global_transform = place
		await _wait(1.0)
		var cost := 0.0
		for i in 60:
			await get_tree().process_frame
			cost += RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()) / 60.0
		print("case %-6s drawn at %.2f of %s, graphics chip %.2f ms" % [name, vp.scaling_3d_scale, get_window().size, cost])
		for kmh: float in Array(Args.text("kmh", "30,60,100").split(",")).map(func(t: String) -> float: return float(t)):
			var step := kmh / 3.6 / 60.0
			for i in FRAMES + 12: # the first dozen fill the memory of what looks back
				eye.global_transform = Transform3D(place.basis, place.origin - place.basis.z * step * (i - 12))
				await RenderingServer.frame_post_draw
				if i >= 12:
					var img := vp.get_texture().get_image()
					var w := img.get_width()
					var h := img.get_height()
					img = img.get_region(Rect2i(int(w * 0.2), int(h * 0.25), int(w * 0.6), int(h * 0.6)))
					img.convert(Image.FORMAT_RGB8)
					var f := FileAccess.open(out.path_join("%s_%d_%02d.rgb" % [name, int(kmh), i - 12]), FileAccess.WRITE)
					f.store_32(img.get_width())
					f.store_32(img.get_height())
					f.store_buffer(img.get_data())
	Engine.time_scale = 1.0
	print("all taken")
	get_tree().quit()
