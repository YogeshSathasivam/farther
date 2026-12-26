class_name ContactShadow
extends MeshInstance3D
## The dark under a vehicle and at each of its tyres, in every light. One flat box for each vehicle, which finds the
## drawn ground by itself: see contact_shadow.gdshader. A vehicle with springs calls follow() so that the dark stays
## on the road when the body leans, and fades under a wheel that lifts.

const AROUND := 1.0 # how far past the body it reaches, metres
const DEEP := 0.34 # how far below the wheels it still finds the ground

static var _box: BoxMesh
static var _look: ShaderMaterial

var _axles: PackedFloat32Array = []
var _track := 1.5
var _lift: PackedFloat32Array = []


## For a car or trailer of these measures. Its place is the ground below the middle of the axles' own measures.
static func make(spec: Dictionary, trailer: bool = false) -> ContactShadow:
	if _box == null:
		_box = BoxMesh.new()
		_look = ShaderMaterial.new()
		_look.shader = preload("res://game/shaders/contact_shadow.gdshader")
		_look.render_priority = -20 # before marks, glass and spray
	var s := ContactShadow.new()
	var list: Array = spec["axles"] if trailer else VehicleSpecs.axles(spec)
	var width := float(spec["wheel_width"])
	var track := 0.0
	for a: Variant in list:
		s._axles.append(float(a) if trailer else float(a["z"]))
		var t := float(spec["track"]) if trailer else float(a["track"])
		track += t / list.size()
	s._track = track
	# Twin tyres stand as one wide one.
	var twin := not trailer and list.any(func(a: Dictionary) -> bool: return bool(a.get("dual", false)))
	var half := Vector2(float(spec["width"]) * 0.5, float(spec["length"]) * 0.5)
	var middle := 0.0 if trailer else VehicleSpecs.body_middle(spec)
	s.mesh = _box
	s.material_override = _look
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	s.visibility_range_end = 112.0
	# The box is one metre each way and is stretched by its size, so the shader's measures stay in metres.
	s.set_instance_shader_parameter("size", Vector4(half.x + AROUND, half.y + AROUND, middle, 0.0))
	s.set_instance_shader_parameter("body", Vector4(half.x * 0.97, half.y * 0.97, float(spec["clearance"]) * (1.6 if trailer else 1.0), float(spec["height"])))
	s.set_instance_shader_parameter("tyre", Vector4(track * 0.5, width * (0.8 if twin else 0.5), float(spec["wheel_radius"]), s._axles.size()))
	var z := Vector4.ZERO
	for i in mini(s._axles.size(), 4):
		z[i] = s._axles[i]
	s.set_instance_shader_parameter("axles", z)
	s.custom_aabb = AABB(Vector3(-half.x - AROUND, -DEEP, middle - half.y - AROUND), Vector3((half.x + AROUND) * 2.0, DEEP + 0.14 + (0.25 if trailer else 0.0), (half.y + AROUND) * 2.0))
	return s


## The sun's share, 0 to 1: in full sun the soft edge beside the body is mostly lit.
static func set_sun(strength: float) -> void:
	if _look != null:
		_look.set_shader_parameter("sun", clampf(strength, 0.0, 1.0))


## Lays it on the road under the wheels as they now stand.
func follow(car: WheeledBody) -> void:
	var n := car.wheel_count
	if _lift.size() != n:
		_lift.resize(n)
		_lift.fill(0.0)
	var radius := car.ray_setup[5]
	var sum := 0.0
	var mid := 0.0
	var lean := 0.0
	for i in n:
		var y := car.wheel_local_position(i).y - radius
		sum += y / n
		mid += car.ray_setup[i * 6 + 2] / n
		lean += y * (-1.0 if i % 2 == 0 else 1.0) / (n * 0.5)
	var up := 0.0
	var over := 0.0
	for i in n:
		var z := car.ray_setup[i * 6 + 2] - mid
		up += z * (car.wheel_local_position(i).y - radius)
		over += z * z
	var pitch := up / over if over > 0.01 else 0.0
	var right := Vector3(1.0, lean / _track, 0.0).normalized()
	var back := Vector3(0.0, pitch, 1.0).normalized()
	transform = Transform3D(Basis(right, back.cross(right).normalized(), back).orthonormalized(), Vector3(0.0, sum - pitch * mid, 0.0))
	var changed := false
	for i in n:
		var h := 0.0 if car.contacts[i * 10] > 0.5 else 0.3
		if absf(h - _lift[i]) > 0.004:
			_lift[i] = move_toward(_lift[i], h, 0.03)
			changed = true
	if changed:
		var l := Vector4.ZERO
		var r := Vector4.ZERO
		for i in mini(n, 8):
			if i % 2 == 0:
				l[i / 2] = _lift[i]
			else:
				r[i / 2] = _lift[i]
		set_instance_shader_parameter("lift_l", l)
		set_instance_shader_parameter("lift_r", r)
