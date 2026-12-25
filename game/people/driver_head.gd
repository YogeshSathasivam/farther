class_name DriverHead
## Gives the person at the wheel a real face: the head of one of the people in the streets, in place of the plain one in the vehicle's model.

const FOLDER := "res://assets/people/"

static var _mesh: ArrayMesh
static var _material: ShaderMaterial


## `part` is the vehicle's own head, with its origin at the bottom of the neck. It keeps its place and only changes its shape.
static func put_on(part: MeshInstance3D) -> void:
	if part == null or not ResourceLoader.exists(FOLDER + "driver_head.res"):
		return
	if _mesh == null:
		_mesh = load(FOLDER + "driver_head.res")
		_material = ShaderMaterial.new()
		_material.shader = load("res://game/shaders/person_head.gdshader")
		for sheet: Array in [["cloth_tex", "cloth_albedo.webp"], ["surface_tex", "cloth_surface.webp"], ["hair_tex", "hair.webp"], ["skin_tex", "skin.webp"]]:
			_material.set_shader_parameter(sheet[0], load(FOLDER + sheet[1]))
		var hair := Color("1d1714").srgb_to_linear()
		var iris := Color("4b2f1a").srgb_to_linear()
		var grey := Vector4(0.1, 0.1, 0.1, 0.0)
		_material.set_shader_parameter("looks", [Vector4(1.0, 0.99, 0.97, -1.0), grey, grey, grey, grey, grey, Vector4(hair.r, hair.g, hair.b, 0.0), Vector4(iris.r, iris.g, iris.b, 0.0)])
	for i in part.mesh.get_surface_count():
		part.set_surface_override_material(i, null)
	part.mesh = _mesh
	part.material_override = _material
