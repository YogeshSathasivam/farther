class_name GroundGuide
extends MeshInstance3D
## Lines painted on the ground for the player only: where to stop at the kerb, which bay to back into, and the
## way the wheels are turned. Follows the slope of the ground, and turns green when the vehicle stands right.

const WAIT := Color(1.0, 0.72, 0.28)
const RIGHT := Color(0.42, 0.95, 0.5)
const LIFT := 0.05

var link: WorldLink
var goal := Transform3D.IDENTITY # the middle of the place, facing the way to stand
var room := Vector2(2.6, 5.0)
var good := false
var _mat := ShaderMaterial.new()
var _shown := false
var _corners: Array[MeshInstance3D] = []


func _init() -> void:
	name = "GroundGuide"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix, depth_draw_never, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float show = 0.0;
varying float far;
void vertex() {
	// A little nearer to the eye than it is, on the same spot of the picture: uneven ground does not swallow it.
	vec3 seen = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	far = length(seen);
	POSITION = PROJECTION_MATRIX * vec4(seen * 0.986, 1.0);
}
void fragment() {
	float edge = smoothstep(0.0, 0.18, UV.x) * smoothstep(1.0, 0.82, UV.x);
	float flow = 0.72 + 0.28 * sin(TIME * 3.0 - UV.y * 6.2831);
	ALBEDO = tint.rgb * 1.15;
	ALPHA = COLOR.a * edge * flow * show * (1.0 - smoothstep(110.0, 170.0, far));
}"""
	_mat.shader = sh
	material_override = _mat
	visible = false


## Shows a place to stand. xform: its middle in the scene, facing the way to stand. nose: which end is marked with an arrow.
func mark(xform: Transform3D, size: Vector2, arrow: bool = true) -> void:
	var same := _shown and goal.origin.distance_to(xform.origin) < 0.05 and room == size
	goal = xform
	room = size
	if same:
		return
	if not _shown:
		_mat.set_shader_parameter("show", 0.0)
		create_tween().tween_property(_mat, "shader_parameter/show", 1.0, 0.5)
	_shown = true
	visible = true
	good = false
	_mat.set_shader_parameter("tint", WAIT)
	_build(arrow)


func set_good(on: bool) -> void:
	if on != good:
		good = on
		_mat.set_shader_parameter("tint", RIGHT if on else WAIT)


func clear() -> void:
	if not _shown:
		return
	_shown = false
	var t := create_tween()
	t.tween_property(_mat, "shader_parameter/show", 0.0, 0.3)
	t.tween_callback(func() -> void: visible = _shown)


func shown() -> bool:
	return _shown


func shift(by: Vector3) -> void:
	goal.origin += by
	global_position += by


func _spot(u: float, v: float) -> Vector3:
	var p := goal * Vector3(u, 0.0, v)
	if link != null and link.world != null:
		p.y = _floor(p) + LIFT
	return p - goal.origin


## The height of what one would stand on: yards and pavements lie a little over the ground.
func _floor(p: Vector3) -> float:
	var y: float = link.world.ground_at(p)
	if is_inside_tree():
		_ray.collision_mask = 1 | 4 # ground and built things, not vehicles
		_ray.from = Vector3(p.x, y + 0.6, p.z)
		_ray.to = Vector3(p.x, y - 0.6, p.z)
		var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
		if not hit.is_empty() and hit["collider"] is StaticBody3D:
			return (hit["position"] as Vector3).y
	return y


var _ray := PhysicsRayQueryParameters3D.new()


func _build(arrow: bool) -> void:
	global_transform = Transform3D(Basis.IDENTITY, goal.origin)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := room.x * 0.5
	var l := room.y * 0.5
	var ring := [Vector2(-w, -l), Vector2(w, -l), Vector2(w, l), Vector2(-w, l)]
	# A soft carpet inside, so that it stands out among a yard's own painted lines.
	_band(st, Vector2(0.0, l), Vector2(0.0, -l), room.x, 0.3)
	for i in 4:
		_band(st, ring[i], ring[(i + 1) % 4], 0.24, 1.0)
	if arrow:
		# An arrow head at the end where the nose goes.
		var tip := -l + 0.7
		var back := minf(w * 0.8, 1.1)
		_band(st, Vector2(-back, tip + back), Vector2(0.0, tip), 0.2, 0.9)
		_band(st, Vector2(0.0, tip), Vector2(back, tip + back), 0.2, 0.9)
	mesh = st.commit()


## A strip along the ground, in pieces short enough to follow it.
func _band(st: SurfaceTool, a: Vector2, b: Vector2, wide: float, alpha: float) -> void:
	var along := (b - a)
	var n := maxi(int(ceil(along.length() / 1.2)), 1)
	var out := Vector2(-along.y, along.x).normalized() * wide * 0.5
	st.set_color(Color(1, 1, 1, alpha))
	for i in n:
		var p := a + along * (float(i) / n)
		var q := a + along * (float(i + 1) / n)
		var t0 := float(i) * 1.2 / 5.0
		var t1 := float(i + 1) * 1.2 / 5.0
		var v := [[p - out, Vector2(0, t0)], [p + out, Vector2(1, t0)], [q + out, Vector2(1, t1)], [q - out, Vector2(0, t1)]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_uv(v[k][1])
			st.set_color(Color(1, 1, 1, alpha))
			st.add_vertex(_spot(v[k][0].x, v[k][0].y))
