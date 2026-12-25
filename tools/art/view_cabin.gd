extends Node3D
## Studio pictures of the driver at the wheel, joined into sheets: one row for each angle of the wheel.
## Several vehicles, or --vehicle=all, go under each other.
##   tools/godot_run.sh 90 --windowed --resolution 800x500 res://tools/art/view_cabin.tscn -- --vehicle=coupe --out=/path/prefix
##     [--views=eye,right,left,front,out] [--steer=0,45,90,180,360]  degrees at the wheel, reached at --rate=400 a second
##     [--steer=0,m110,m130]  an m stops there without letting the hands settle   [--lever=1]  hand on the gear lever, 0.5 is half way   [--dir=/folder/with/glb] [--night]

## From the driver's eye: offset, what to look at (also from the eye), field of view.
const LOOKS := {
	"eye": [Vector3(0.0, 0.03, 0.04), Vector3(0.0, -0.20, -0.75), 66.0],
	"down": [Vector3(0.0, 0.03, 0.04), Vector3(0.0, -0.42, -0.40), 62.0],
	"right": [Vector3(0.42, 0.02, -0.05), Vector3(0.0, -0.30, -0.42), 50.0],
	"left": [Vector3(-0.30, 0.05, -0.05), Vector3(0.05, -0.30, -0.42), 60.0],
	"front": [Vector3(0.30, -0.08, -0.80), Vector3(0.0, -0.22, -0.10), 62.0],
	"close": [Vector3(-0.02, -0.10, -0.12), Vector3(0.17, -0.27, -0.44), 40.0],
	"lever": [Vector3(0.10, -0.02, 0.02), Vector3(0.36, -0.62, -0.30), 50.0],
	"out": [Vector3(-1.15, 0.10, -0.75), Vector3(0.0, -0.16, -0.06), 42.0],
	"up": [Vector3(0.0, 0.0, 0.0), Vector3(0.18, 0.12, -0.75), 85.0],
	"upleft": [Vector3(0.0, 0.0, 0.0), Vector3(-0.5, 0.10, -0.6), 80.0],
	"pillar": [Vector3(0.0, 0.0, 0.0), Vector3(-0.42, 0.10, -0.55), 34.0],
	"pull": [Vector3(0.0, 0.05, 0.05), Vector3(-0.42, -0.40, -0.42), 34.0],
	"stem": [Vector3(0.0, 0.0, 0.0), Vector3(-0.55, -0.20, -0.62), 34.0],
	"face": [Vector3(0.16, 0.0, -0.62), Vector3(0.0, -0.06, 0.05), 40.0],
	"side": [Vector3(-0.62, 0.0, -0.10), Vector3(0.0, -0.10, 0.03), 50.0],
	"door": [Vector3(0.25, 0.10, 0.0), Vector3(-0.45, -0.28, -0.35), 70.0],
	"across": [Vector3(-0.05, 0.10, 0.05), Vector3(0.75, -0.30, -0.45), 75.0],
	"back": [Vector3(0.36, 0.05, -0.55), Vector3(0.30, -0.10, 0.8), 80.0],
	"ahead": [Vector3(0.9, 0.12, -2.6), Vector3(0.0, -0.14, 0.0), 22.0],
}

var car: VehicleVisual
var angle := 0.0


func _turn_to(goal: float, settle: bool, rate: float) -> void:
	while absf(goal - angle) > 0.0001:
		angle = move_toward(angle, goal, rate / 120.0)
		car.driver.follow(angle, 1.0 / 120.0)
	if settle:
		for i in 240:
			car.driver.follow(angle, 1.0 / 120.0)
	car.steering_wheel.rotation.z = -angle


func _ready() -> void:
	load("res://tools/art/view_car.gd").studio(self)
	if Args.has("dir"):
		VehicleModel.folder = Args.text("dir", "")
	var night := Args.has("night")
	if night:
		for node in get_children():
			if node is WorldEnvironment:
				(node as WorldEnvironment).environment.background_energy_multiplier = 0.02
			elif node is DirectionalLight3D:
				(node as DirectionalLight3D).light_energy = 0.0
	var cam := Camera3D.new()
	add_child(cam)
	cam.near = 0.03
	cam.make_current()
	var ids := Args.text("vehicle", "coupe").split(",")
	if ids[0] == "all":
		ids = PackedStringArray(VehicleSpecs.ORDER)
	var views := Args.text("views", "eye,right,front").split(",")
	var steps := Args.text("steer", "0,45,90,180,360").split(",")
	var sheet: Image
	for n in ids.size():
		var id := ids[n]
		var spec: Dictionary = VehicleSpecs.SPECS[id]
		var eye: Vector3 = spec["seat"]
		car = VehicleVisual.new()
		car.is_player = true
		add_child(car)
		car.dress(id, spec, spec["paint"], VehicleOptions.DEFAULTS.duplicate())
		if car.driver == null:
			print("FAILED: no driver in ", id)
			get_tree().quit(1)
			return
		if night:
			car.glow.visible = true
			car.instruments.night = true
		angle = 0.0
		for k in steps.size():
			var mid := steps[k].begins_with("m")
			_turn_to(deg_to_rad(float(steps[k].trim_prefix("m"))), not mid, deg_to_rad(Args.number("rate", 400.0)))
			if Args.has("lever") and car.driver._lever_arm != null:
				car.driver._lever_arm.gone = Args.number("lever", 1.0)
				car.driver.pose(0.0)
			for col in views.size():
				var look: Array = LOOKS[views[col]]
				cam.fov = look[2]
				cam.position = eye + (look[0] as Vector3)
				cam.look_at(eye + (look[1] as Vector3))
				car.driver.seen = DriverArms.Seen.WHOLE if views[col] in ["out", "front", "ahead", "face", "side", "back"] else DriverArms.Seen.OWN_EYES
				for f in 4:
					await RenderingServer.frame_post_draw
				var img := get_viewport().get_texture().get_image()
				var size := img.get_size()
				if sheet == null:
					sheet = Image.create_empty(size.x * views.size(), size.y * steps.size() * ids.size(), false, img.get_format())
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO, size), Vector2i(col * size.x, (n * steps.size() + k) * size.y))
		car.queue_free()
	sheet.save_png(Args.text("out", "cabin") + ".png")
	get_tree().quit()
