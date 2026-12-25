class_name Waters
extends Node3D
## Draws rivers and lakes around the player, a square of land at a time: with true shores
## nearby, and roughly out to the horizon. The sea is one large plane, made here too.

const SIZE := 2048.0
const NEAR := 6200.0 # rivers, and lakes with true shores
const FAR := 24000.0
const SEA := -0.15

var world: World
var material: ShaderMaterial
var sea: MeshInstance3D
var squares: Dictionary = {} # Vector2i -> {near, node, waiting}
var _last := Vector2(1e12, 1e12)
var _ice := 0.0


func _ready() -> void:
	material = ShaderMaterial.new()
	material.shader = load("res://game/shaders/water.gdshader")
	sea = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60000.0, 60000.0)
	sea.mesh = plane
	sea.position.y = SEA
	_dress(sea)
	add_child(sea)
	apply_quality()
	Settings.changed.connect(_on_setting)


func _on_setting(key: String) -> void:
	if key == "" or key.begins_with("graphics/"):
		apply_quality()


func apply_quality() -> void:
	var level := maxi(["low", "medium", "high", "ultra", "cinematic"].find(String(Settings.v("graphics/preset"))), 0)
	material.set_shader_parameter("mirror_steps", [0, 8, 14, 20, 28][level])


func _dress(node: MeshInstance3D) -> void:
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func update(fx: float, fz: float) -> void:
	sea.position = Vector3(snappedf(fx - world.origin_x, 64.0), SEA, snappedf(fz - world.origin_z, 64.0))
	var here := Vector2(fx, fz)
	if here.distance_to(_last) < 200.0:
		return
	_last = here
	var reach := int(ceil(FAR / SIZE))
	var cx := int(floor(fx / SIZE))
	var cz := int(floor(fz / SIZE))
	var wanted: Dictionary = {}
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var key := Vector2i(cx + dx, cz + dz)
			var d := Vector2(maxf(maxf(key.x * SIZE - fx, fx - (key.x + 1) * SIZE), 0.0), maxf(maxf(key.y * SIZE - fz, fz - (key.y + 1) * SIZE), 0.0)).length()
			if d > FAR:
				continue
			wanted[key] = true
			var had: Dictionary = squares.get(key, {})
			# A square changes over a little later on the way out than on the way in.
			var near := d < NEAR + (400.0 if had.get("near", false) else 0.0)
			if had.is_empty() or bool(had["near"]) != near:
				if had.is_empty():
					had = {"node": null}
					squares[key] = had
				had["near"] = near
				world.jobs.add(d + 300.0, _build.bind(key, near), _deliver.bind(key, near))
	for key: Vector2i in squares.keys():
		if not wanted.has(key):
			if squares[key]["node"] != null:
				(squares[key]["node"] as Node).queue_free()
			squares.erase(key)


func _build(key: Vector2i, near: bool) -> ArrayMesh:
	var d := world.gen.build_water(key.x, key.y, near)
	if d.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = d["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = d["uvs"]
	arrays[Mesh.ARRAY_COLOR] = d["colors"]
	arrays[Mesh.ARRAY_INDEX] = d["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _deliver(mesh: ArrayMesh, key: Vector2i, near: bool) -> void:
	if not squares.has(key) or bool(squares[key]["near"]) != near:
		return
	var s: Dictionary = squares[key]
	if s["node"] != null:
		(s["node"] as Node).queue_free()
		s["node"] = null
	if mesh == null:
		return
	var node := MeshInstance3D.new()
	node.mesh = mesh
	_dress(node)
	node.position = Vector3(key.x * SIZE - world.origin_x, 0.0, key.y * SIZE - world.origin_z)
	add_child(node)
	s["node"] = node


func shift_origin() -> void:
	for key: Vector2i in squares:
		var node: MeshInstance3D = squares[key]["node"]
		if node != null:
			node.position = Vector3(key.x * SIZE - world.origin_x, 0.0, key.y * SIZE - world.origin_z)


## Rain rings, and ice on still water after a while of hard frost.
func set_weather(rain: float, winter: bool, temperature: float, dt: float) -> void:
	var target := smoothstep(0.0, -6.0, temperature) if winter else 0.0
	_ice = target if dt <= 0.0 else move_toward(_ice, target, dt / 120.0)
	material.set_shader_parameter("rain", rain)
	material.set_shader_parameter("ice", _ice)
