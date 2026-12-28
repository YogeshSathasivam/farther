extends Node3D
## Studio pictures of the driver's hand on a rim, joined into one sheet.
##   tools/godot_run.sh 60 --windowed --resolution 640x560 res://tools/art/view_arms.tscn -- --out=/path/prefix [--open=0..1] [--far]

const LOOKS: Array[Array] = [
	[Vector3(-0.17, 0.22, 0.42), Vector3(0.0, 0.015, 0.0)], [Vector3(0.05, 0.10, 0.46), Vector3(0.0, 0.015, 0.0)],
	[Vector3(0.45, 0.10, 0.05), Vector3(0.0, 0.015, 0.0)], [Vector3(-0.38, 0.12, -0.18), Vector3(0.0, 0.015, 0.0)],
	[Vector3(0.12, 0.12, -0.42), Vector3(0.0, 0.015, 0.0)], [Vector3(0.5, 0.2, 0.75), Vector3(0.0, -0.05, 0.2)],
]


func _ready() -> void:
	load("res://tools/art/view_car.gd").studio(self)
	for node in get_children():
		if node is MeshInstance3D:
			node.queue_free() # the studio floor
	var arms: Node3D = load("res://assets/vehicles/driver_arms.glb").instantiate()
	add_child(arms)
	for mi: MeshInstance3D in arms.find_children("*", "MeshInstance3D", true, false):
		VehicleModel._dress(mi, {})
		mi.visible = String(mi.name) == ("arm_r_far" if Args.has("far") else "arm_r")
	var bones: Skeleton3D = arms.find_children("*", "Skeleton3D", true, false)[0]
	for i in bones.get_bone_count():
		var bent := DriverArms.open_angle(bones.get_bone_name(i)) * Args.number("open", 0.0)
		bones.set_bone_pose_rotation(i, bones.get_bone_rest(i).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, bent))
	var rim := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.185 - 0.0168
	ring.outer_radius = 0.185 + 0.0168
	ring.rings = 128
	ring.ring_segments = 32
	rim.mesh = ring
	rim.rotation.x = PI / 2.0
	rim.position.x = -0.185
	rim.material_override = VehicleMaterials.make("wheel_leather")
	add_child(rim)
	var cam := Camera3D.new()
	add_child(cam)
	cam.near = 0.01
	cam.fov = 34.0
	cam.make_current()
	var sheet: Image
	for i in LOOKS.size():
		cam.position = LOOKS[i][0]
		cam.look_at(LOOKS[i][1])
		for k in 5:
			await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var size := img.get_size()
		if sheet == null:
			sheet = Image.create_empty(size.x * 3, size.y * 2, false, img.get_format())
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, size), Vector2i(i % 3 * size.x, i / 3 * size.y))
	sheet.save_png(Args.text("out", "arms") + ".png")
	get_tree().quit()
