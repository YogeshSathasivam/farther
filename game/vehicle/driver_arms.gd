class_name DriverArms
extends Node3D
## The driver: arms that hold and turn the wheel, change gear and follow the body, and the body itself.
##
## The arms are one model for every vehicle (tools/art/vehicles/arms.py). Their hands are shaped as they
## hold a rim, so a hand is simply put where GripPlan says and the arm is worked out back from there to the
## shoulder. The body (legs, torso, head) comes with each vehicle and can be replaced: any node with the
## same origin will do. Everything is in the axes of the vehicle's model.

enum Seen { NOTHING, OWN_EYES, WHOLE } ## nobody there; without the head, for the driver's own view; all of them

## How far each joint opens when the hand lets go of the rim, in degrees.
const OPEN := {"index1": -30.0, "index2": -46.0, "index3": -26.0, "middle1": -30.0, "middle2": -46.0, "middle3": -26.0,
	"ring1": -28.0, "ring2": -46.0, "ring3": -26.0, "little1": -24.0, "little2": -42.0, "little3": -24.0,
	"thumb1": -14.0, "thumb2": -16.0, "thumb3": -14.0}
const MODEL := "driver_arms"
const MODEL_GRIP := 0.0168 # thickness of the rim the hands are shaped round
const KNOB := Vector3(0.0, 0.0, -0.004) # the middle of a gear knob in the hand, in the hand model's axes
const FLAT := 1.05 # how far a hand rolls off the rim towards the driver, radians
const CLEAR := 0.045 # how far it rises off it, metres
const SHOULDER := Vector3(0.185, -0.030, -0.050) # from the bottom of the neck, on the right
const APART := 0.092 # between the middles of two crossed forearms
const NEAR := 2.0 # metres: seen from outside, the lighter arms take over beyond this
const GO := 0.24 # seconds from the wheel to the gear lever


## One arm, its bones and where they rest.
class Arm:
	var side := 1.0
	var hand: GripPlan.Hand
	var upper := 0
	var fore := 0
	var twist_a := 0
	var twist_b := 0
	var palm := 0
	var fingers: Array[int] = []
	var finger_rest: Array[Quaternion] = []
	var finger_open: Array[float] = []
	var rest := {} # bone -> Transform3D
	var long_upper := 0.285
	var long_fore := 0.262
	var back := Vector3.ZERO # from the wrist to the elbow, as modelled
	var fore_frame := Basis.IDENTITY # rest directions: bone, elbow's hinge
	var upper_frame := Basis.IDENTITY
	var turned := 0.0 # of the wrist, kept so it never jumps a whole turn
	var curl := -1.0 # fingers as last set
	var gone := 0.0 # 0 on the wheel, 1 at the lever
	var roll := 0.0 # of the hand round the rim, to spare the wrist
	var raised := 0.0 # elbow, to pass over the other arm (or under it, below zero)
	var pole := Vector3.ZERO # which way the elbow points, following a little late
	var held := Transform3D.IDENTITY # where the palm is now, for tests
	var wrist := Vector3.ZERO
	var elbow := Vector3.ZERO
	var shoulder := Vector3.ZERO


var plan := GripPlan.new()
var bones: Skeleton3D
var arms: Array[Arm] = []
var rim: RimShape
var wheel: Transform3D ## middle and tilt of the steering wheel
var seen := Seen.NOTHING:
	set(value):
		seen = value
		_show()
## The parts of the body that come with the vehicle. Any may be missing.
var legs: Node3D
var torso: Node3D
var head: Node3D
var lever: Node3D
## Set while the driver changes gear by hand.
var by_hand := false

var _visual: VehicleVisual
var _near: Array[MeshInstance3D] = [] # the arms in full detail
var _far: Array[MeshInstance3D] = [] # and with fewer triangles, for looking in from outside
var _torso_rest := Transform3D.IDENTITY
var _head_rest := Transform3D.IDENTITY
var _lever_rest := Transform3D.IDENTITY
var _neck := Vector3.ZERO
var _lever_arm: Arm
var _on_top: Arm # the arm that last reached across
var _gear := 1
var _lever_at := Vector2.ZERO # sideways and forwards, -1 to 1
var _shift := -1.0 # seconds into a gear change
var _look := 0.0
var _lean := 0.0
var _nod := 0.0
var _sag := Vector3.ZERO # the arms' own weight, bounced by the road
var _sag_speed := Vector3.ZERO
var _last_velocity := Vector3.ZERO
var _noise := FastNoiseLite.new()
var _time := 0.0


static func open_angle(bone: String) -> float:
	return deg_to_rad(float(OPEN.get(bone.left(-2), 0.0)))


## Puts a driver in the vehicle. Returns null if there is nothing to hold on to.
static func seat(visual: VehicleVisual, root: Node3D, parts: Dictionary, own: Dictionary) -> DriverArms:
	if visual.steering_wheel == null:
		return null
	var model := VehicleModel.open(MODEL)
	if model == null:
		return null
	var d := DriverArms.new()
	d.name = "Driver"
	d._visual = visual
	root.add_child(d)
	d.add_child(model)
	d.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	d.bones = model.find_children("*", "Skeleton3D", true, false)[0]
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		VehicleModel._dress(mi, own)
		if String(mi.name).ends_with("_far"):
			mi.visibility_range_begin = NEAR
			mi.visibility_range_begin_margin = 0.1
			mi.visibility_range_end = 60.0
			d._far.append(mi)
		else:
			mi.visibility_range_end_margin = 0.1
			d._near.append(mi)
		mi.extra_cull_margin = 0.6 # the arms move well away from where they were modelled
	d.wheel = (visual.steering_wheel.get_parent() as Node3D).transform
	d.rim = RimShape.of((visual.steering_wheel as MeshInstance3D).mesh)
	d.legs = parts.get("driver_legs")
	d.torso = parts.get("driver_torso")
	d.head = parts.get("driver_head")
	DriverHead.put_on(d.head as MeshInstance3D)
	d.lever = parts.get("gear_lever")
	for part: Node3D in [d.torso, d.head, d.lever]:
		if part != null:
			part.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # moved every frame, like the arms
	d._take_place()
	if visual.driven:
		d.seen = Seen.WHOLE
	return d


func _take_place() -> void:
	var spec := _visual.spec
	var eye: Vector3 = spec["seat"]
	if torso != null:
		_torso_rest = torso.transform
	if head != null:
		_head_rest = head.transform
		_neck = head.transform.origin
	else:
		_neck = eye + Vector3(0.0, -0.215, 0.20)
	if lever != null:
		_lever_rest = lever.transform
	plan.home = 1.33
	plan.shuffle = rim.size > 0.212
	plan.spokes.clear()
	# A hand needs this much room either side of a spoke, a little more on the little finger's side.
	for z in rim.spokes:
		var room := 0.041 / rim.size
		plan.spokes.append(Vector2(z.x, z.y + room))
	plan.home = plan.clear_of_spokes(1.0, plan.home)
	_noise.frequency = 1.0
	arms.clear()
	for h: GripPlan.Hand in [plan.right, plan.left]:
		var a := Arm.new()
		a.side = h.side
		a.hand = h
		var tail := "_r" if h.side > 0.0 else "_l"
		a.upper = bones.find_bone("upper" + tail)
		a.fore = bones.find_bone("fore" + tail)
		a.twist_a = bones.find_bone("twist_a" + tail)
		a.twist_b = bones.find_bone("twist_b" + tail)
		a.palm = bones.find_bone("hand" + tail)
		for b: int in [a.upper, a.fore, a.twist_a, a.twist_b, a.palm]:
			a.rest[b] = bones.get_bone_global_rest(b)
		for key: String in OPEN:
			var b := bones.find_bone(key + tail)
			a.fingers.append(b)
			a.finger_rest.append(bones.get_bone_rest(b).basis.get_rotation_quaternion())
			a.finger_open.append(deg_to_rad(OPEN[key]))
		var s: Vector3 = a.rest[a.upper].origin
		var e: Vector3 = a.rest[a.fore].origin
		var w: Vector3 = a.rest[a.palm].origin
		a.long_upper = s.distance_to(e)
		a.long_fore = e.distance_to(w)
		a.back = (e - w).normalized()
		var hinge := (w - s).cross(e - s).normalized()
		a.fore_frame = _frame(w - e, hinge)
		a.upper_frame = _frame(e - s, hinge)
		arms.append(a)
	_lever_arm = null
	if lever != null:
		_lever_arm = arms[0] if lever.position.x > eye.x else arms[1]
	settle(0.0)
	_show()


static func _frame(along: Vector3, across: Vector3) -> Basis:
	var y := along.normalized()
	var x := (across - y * across.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


func _show() -> void:
	visible = seen != Seen.NOTHING
	# The driver's own eyes always see the full arms; from outside the distance decides.
	for mi in _near:
		mi.visibility_range_end = NEAR if seen == Seen.WHOLE and not _far.is_empty() else 60.0
	for mi in _far:
		mi.visible = seen == Seen.WHOLE
	for part: Node3D in [legs, torso]:
		if part != null:
			part.visible = visible
	if head != null:
		head.visible = seen == Seen.WHOLE


## Hands at rest for this angle of the wheel, at once.
func settle(angle: float) -> void:
	plan.reset(angle)
	_shift = -1.0
	for a in arms:
		a.gone = 0.0
		a.turned = 0.0
		a.raised = 0.0
	for i in 4:
		pose(0.0) # the wrist and the elbow depend on each other


## Called once a frame with the angle the wheel is drawn at (clockwise, radians).
func follow(angle: float, dt: float) -> void:
	dt = minf(dt, 0.1)
	_time += dt
	plan.advance(angle, dt)
	if not visible:
		return
	_body(dt)
	_change_gear(dt)
	pose(dt)


## The torso leans a little into a bend and the head turns to look through it.
func _body(dt: float) -> void:
	var v := _visual.vehicle
	if v == null or dt <= 0.0:
		return
	var b := v.global_transform.basis
	var local := b.inverse() * ((v.linear_velocity - _last_velocity) / dt)
	_last_velocity = v.linear_velocity
	local = local.limit_length(25.0)
	var turning := v.angular_velocity.dot(b.y)
	var pace := clampf(absf(v.speed) / 8.0, 0.0, 1.0)
	var bend := clampf(turning * 0.55 * pace - v.in_steer * 0.16 * (1.0 - 0.5 * pace), -0.42, 0.42)
	_look = lerpf(_look, bend, 1.0 - exp(-4.0 * dt))
	_lean = lerpf(_lean, clampf(turning * absf(v.speed) * 0.006, -0.045, 0.045), 1.0 - exp(-3.0 * dt))
	_nod = lerpf(_nod, clampf(local.z * 0.004, -0.04, 0.04), 1.0 - exp(-4.0 * dt))
	# The arms hang from the hands and shoulders and shake with the road.
	var rough := 0.0
	for k in v.wheel_surface.size():
		if int(v.wheel_surface[k]) not in [0, 6]:
			rough += 1.0 / v.wheel_surface.size()
	var push := Vector3(-local.x * 0.0016, -local.y * 0.0022, -local.z * 0.0014).limit_length(0.03)
	push += Vector3(_noise.get_noise_2d(_time * 7.0, 3.0), _noise.get_noise_2d(_time * 9.0, 9.0), 0.0) * 0.012 * rough * pace
	var left := dt
	while left > 0.0:
		var h := minf(left, 0.008)
		_sag_speed += ((push - _sag) * 160.0 - _sag_speed * 15.0) * h
		_sag += _sag_speed * h
		left -= h
	if torso != null:
		var turn := Basis(Vector3.BACK, _lean) * Basis(Vector3.UP, _look * 0.12) * Basis(Vector3.RIGHT, _nod)
		torso.transform = Transform3D(turn * _torso_rest.basis, _torso_rest.origin)
	if head != null and seen == Seen.WHOLE:
		var at := _with_torso(_neck)
		head.transform = Transform3D(Basis(Vector3.UP, _look) * Basis(Vector3.BACK, -_lean * 0.6 + _look * 0.10) * Basis(Vector3.RIGHT, _nod * 1.4) * _head_rest.basis, at)


## Where a point fixed to the torso is now.
func _with_torso(p: Vector3) -> Vector3:
	return torso.transform * (_torso_rest.affine_inverse() * p) if torso != null else p


## Watches for a change of gear, and sends a hand to make it.
func _change_gear(dt: float) -> void:
	var v := _visual.vehicle
	if v == null or _lever_arm == null:
		return
	var hand := _lever_arm.hand
	if _shift < 0.0 and v.gear != _gear and by_hand and plan.lend(hand):
		_shift = 0.0
	if _shift < 0.0:
		_gear = v.gear
	else:
		_shift += dt
		if _shift >= GO:
			_gear = v.gear # it may change again while the hand is there
		if _shift > GO * 2.0 + 0.22:
			_shift = -1.0
			plan.give_back(hand)
	var there := GripPlan.ease_in_out(_shift / GO) * (1.0 - GripPlan.ease_in_out((_shift - GO - 0.22) / GO)) if _shift >= 0.0 else 0.0
	_lever_arm.gone = there
	# A gearbox that changes by itself leaves the lever where it is while going forwards.
	var gate := _gate(_gear if by_hand else mini(_gear, 1))
	if _lever_at != gate:
		# Out of one gear, across, and into the next.
		var step_ := dt * 11.0
		if absf(_lever_at.x - gate.x) > 0.01:
			_lever_at.y = move_toward(_lever_at.y, 0.0, step_)
			if absf(_lever_at.y) < 0.35:
				_lever_at.x = move_toward(_lever_at.x, gate.x, step_)
		else:
			_lever_at.x = gate.x
			_lever_at.y = move_toward(_lever_at.y, gate.y, step_)
	lever.transform = _lever_rest * Transform3D(Basis(Vector3.RIGHT, -_lever_at.y * 0.17) * Basis(Vector3.BACK, -_lever_at.x * 0.13), Vector3.ZERO)


static func _gate(gear: int) -> Vector2:
	if gear == 0:
		return Vector2.ZERO
	if gear < 0:
		return Vector2(1.0, -1.0)
	gear = (gear - 1) % 6 + 1 # a lorry's upper six are in the same places as its lower six
	return Vector2(clampf(float((gear - 1) / 2) - 1.0, -1.0, 1.0), 1.0 if gear % 2 == 1 else -1.0)


# --- Working out the arms ---

func pose(dt: float) -> void:
	_on_top = arms[0] if plan.top == plan.right else arms[1]
	_part(dt)
	for a in arms:
		_reach(a, dt)


## Keeps crossed forearms from running through each other: the one that reached over last is lifted, the other sinks.
func _part(dt: float) -> void:
	var over := _on_top
	var under := arms[1] if over == arms[0] else arms[0]
	var up := (wheel.basis.z + Vector3(0.0, 0.8, 0.0)).normalized()
	var p := over.wrist
	var q := under.wrist
	var u := over.elbow - p
	var v := under.elbow - q
	# Where they cross, looking along `up`.
	var c := up.dot(u.cross(v))
	var lack := 0.0
	if absf(c) > 0.004:
		var s := up.dot((q - p).cross(v)) / c
		var t := up.dot((q - p).cross(u)) / c
		var inside := minf(minf(s + 0.35, 1.25 - s), minf(t + 0.35, 1.25 - t))
		if inside > 0.0:
			var gap := up.dot(p + u * s - q - v * t)
			lack = (APART - gap) * smoothstep(0.0, 0.3, inside)
	if plan.crossed():
		# Make way before the lower arm is drawn out from under the upper one.
		lack = maxf(lack, 0.07 * (1.4 - over.raised))
	var ease_ := 1.0 - exp(-14.0 * dt)
	if lack <= 0.0:
		over.raised *= 1.0 - minf(dt * 2.0, 1.0)
		under.raised *= 1.0 - minf(dt * 2.0, 1.0)
	var most := 5.0 * dt # an arm is not thrown up in an instant
	over.raised = move_toward(over.raised, lerpf(over.raised, clampf(over.raised + lack * 16.0, 0.0, 1.4), ease_), most)
	under.raised = move_toward(under.raised, lerpf(under.raised, clampf(under.raised - lack * 10.0, -1.2, 0.0), ease_), most)


## Where the hand model's origin goes for a hand on the rim.
func _on_rim(a: Arm, roll: float) -> Transform3D:
	var h := a.hand
	var g := rim.hold(h.at, plan.wheel, a.side)
	var fat := RimShape.value(rim.thick, h.at - plan.wheel) - MODEL_GRIP
	# Letting go, the hand rolls round to the driver's side of the rim, fingers across it, and lifts.
	# Passing the other hand it goes higher over it, or nearer the middle of the wheel under its arm.
	var by := h.at - plan.other(h).at
	var passing := h.lift * exp(-by * by * 0.45) * h.big
	var out := fat + CLEAR * h.lift + (0.058 * passing if h.over else 0.0)
	# A long way round is cut short across the face of the wheel, once the fingers are clear of the rim.
	var long := h.big if not h.over else clampf((h.span - 1.7) / 2.2, 0.0, 1.0)
	var inward := smoothstep(0.67, 1.0, h.lift) * long
	g = g * Transform3D(Basis(Vector3.UP, -a.side * (roll + h.lift * FLAT + inward * 0.23)), Vector3.ZERO)
	g = g * Transform3D(Basis.IDENTITY, Vector3(a.side * out, 0.0, 0.0))
	g.origin = Vector3(g.origin.x * (1.0 - 0.30 * inward), g.origin.y * (1.0 - 0.30 * inward), g.origin.z + 0.055 * smoothstep(0.25, 0.9, h.lift) * long)
	return wheel * g


func _at_lever(a: Arm) -> Transform3D:
	# Palm down on the knob, fingers over the far side, thumb towards the driver's other hand.
	var up := (lever.transform.basis.y + Vector3(0.0, 0.0, 0.25)).normalized()
	var ahead := Vector3(-a.side * 0.30, 0.0, -1.0)
	ahead = (ahead - up * ahead.dot(up)).normalized()
	var skew := deg_to_rad(20.0)
	var f := Vector3(0.0, sin(skew), -cos(skew))
	var b := Vector3(a.side, 0.0, 0.0)
	var from := Basis(b, f, b.cross(f))
	var to := Basis(up, ahead, up.cross(ahead))
	var turn := to * from.transposed()
	var knob := lever.transform * Vector3(0.0, _knob_height(), 0.0)
	return Transform3D(turn, knob - turn * KNOB)


func _knob_height() -> float:
	return (lever as MeshInstance3D).mesh.get_aabb().end.y - 0.026 if lever is MeshInstance3D else 0.12


func _reach(a: Arm, dt: float) -> void:
	var base := _neck + Vector3(a.side * SHOULDER.x, SHOULDER.y, SHOULDER.z)
	var shoulder := _with_torso(base) + _sag * 0.3
	var grip := _on_rim(a, a.roll - clampf(a.raised, -0.9, 1.5) * 0.36 * (1.0 - a.hand.lift)) # the upper wrist stands off the wheel, the lower lies along it
	# The elbow the hand would like, and what that asks of the wrist.
	var first := _elbow(a, shoulder, grip)
	var bent := grip.basis.inverse() * (first - grip * (a.rest[a.palm] as Transform3D).origin).normalized()
	var want := Vector2(bent.x * a.side, bent.z).angle() - Vector2(a.back.x * a.side, a.back.z).angle()
	want = clampf(wrapf(want, -PI, PI) * 0.55, -0.45, 0.80)
	a.roll = want if dt <= 0.0 else lerpf(a.roll, want, 1.0 - exp(-10.0 * dt))
	var open := a.hand.open * (1.0 + 0.3 * a.hand.lift * a.hand.big) + a.hand.slip * 0.16
	if a.gone > 0.0:
		var k := a.gone
		var lev := _at_lever(a)
		var q := grip.basis.get_rotation_quaternion().slerp(lev.basis.get_rotation_quaternion(), k)
		var mid := sin(k * PI)
		grip = Transform3D(Basis(q), grip.origin.lerp(lev.origin, k) + Vector3(0.0, 0.045, 0.055) * mid)
		open = lerpf(open, 0.30, k) + mid * 0.55 * (1.0 - open)
	a.held = grip
	var hand: Transform3D = grip * (a.rest[a.palm] as Transform3D)
	var wrist := hand.origin
	# A long reach takes the shoulder with it.
	var most := (a.long_upper + a.long_fore) * 0.965
	var far := shoulder.distance_to(wrist)
	if far > most:
		shoulder += (wrist - shoulder) / far * (far - most)
	var elbow := _elbow(a, shoulder, grip, dt)
	a.wrist = wrist
	a.elbow = elbow
	a.shoulder = shoulder
	var hinge := (wrist - shoulder).cross(elbow - shoulder).normalized()
	var upper_turn := _frame(elbow - shoulder, hinge) * a.upper_frame.transposed()
	var fore_turn := _frame(wrist - elbow, hinge) * a.fore_frame.transposed()
	# How far the wrist is turned about the forearm.
	var rel := (fore_turn.transposed() * grip.basis).get_rotation_quaternion()
	var axis := -a.back
	var t := 2.0 * atan2(Vector3(rel.x, rel.y, rel.z).dot(axis), rel.w)
	a.turned += wrapf(t - a.turned, -PI, PI)
	a.turned = clampf(a.turned, -2.9, 2.9)
	bones.set_bone_pose(a.upper, Transform3D(upper_turn * (a.rest[a.upper] as Transform3D).basis, shoulder))
	bones.set_bone_pose(a.fore, Transform3D(fore_turn * (a.rest[a.fore] as Transform3D).basis, elbow))
	for part: Array in [[a.twist_a, 0.45], [a.twist_b, 1.0]]:
		var r: Transform3D = a.rest[part[0]]
		var turn := fore_turn * Basis(axis, a.turned * float(part[1]))
		var along := (r.origin - (a.rest[a.fore] as Transform3D).origin).length()
		bones.set_bone_pose(part[0], Transform3D(turn * r.basis, elbow + (wrist - elbow).normalized() * along))
	bones.set_bone_pose(a.palm, hand)
	if absf(open - a.curl) > 0.0005:
		a.curl = open
		for i in a.fingers.size():
			bones.set_bone_pose_rotation(a.fingers[i], a.finger_rest[i] * Quaternion(Vector3.RIGHT, a.finger_open[i] * open))


## The elbow hangs down and out, and gives way to what the hand asks for.
func _elbow(a: Arm, shoulder: Vector3, grip: Transform3D, dt := -1.0) -> Vector3:
	var wrist: Vector3 = grip * (a.rest[a.palm] as Transform3D).origin
	var n := wrist - shoulder
	var d := clampf(n.length(), 0.10, (a.long_upper + a.long_fore) * 0.995)
	n = n.normalized()
	var along := (a.long_upper * a.long_upper - a.long_fore * a.long_fore + d * d) / (2.0 * d)
	var h := sqrt(maxf(a.long_upper * a.long_upper - along * along, 0.0004))
	var liked := wrist + grip.basis * a.back * a.long_fore - shoulder
	# Reaching over the top, the arm goes over the other one: the elbow comes up.
	var over := clampf(-a.hand.at * a.side + 0.25, 0.0, 1.2)
	var pole := Vector3(a.side * (0.62 + 0.5 * over), -1.0 + 0.55 * over, 0.12) + liked * 1.6 + _sag * 4.0
	pole += Vector3(a.side * 0.25, 1.0, 0.25) * a.raised
	pole = pole.normalized()
	if dt >= 0.0: # below zero it is only a question, not a move
		a.pole = pole if dt == 0.0 else a.pole.lerp(pole, 1.0 - exp(-18.0 * dt))
		pole = a.pole
	pole = (pole - n * pole.dot(n)).normalized()
	return shoulder + n * along + pole * h
