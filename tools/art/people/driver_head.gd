extends SceneTree
## Cuts the head for the person at the wheel out of one of the cast: from the crown to just under the collar,
## with the neck bent as that of somebody who leans on a seat. Its origin is the bottom of the neck, as in the vehicles' own models.
##   Godot --headless --path . -s tools/art/people/driver_head.gd -- [name]

const EYES := Vector3(0.0, 0.186, -0.150) # where the eyes are from the bottom of the neck
const NECK_JOINT := 4
const HEAD_JOINT := 5


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var who := args[0] if args.size() > 0 else "m_shirt"
	var folk := load("res://assets/people/cast.res") as PeopleCast
	var mesh := load("res://assets/people/shapes/%s_0.res" % who) as ArrayMesh
	var a := mesh.surface_get_arrays(0)
	var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var code: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var eye := Vector3.ZERO
	var count := 0
	for i in p.size():
		if code[i].g8 == 3:
			eye += p[i]
			count += 1
	eye /= maxf(count, 1.0)
	var base := folk.names.find(who) * folk.joints.size() / folk.names.size()
	var joint := func(j: int) -> Vector3: return Vector3(folk.joints[base + j * 3], folk.joints[base + j * 3 + 1], folk.joints[base + j * 3 + 2])
	var top: Vector3 = joint.call(HEAD_JOINT)
	print("eyes %s, neck %s, head %s" % [eye, joint.call(NECK_JOINT), top])
	var low := eye.y - EYES.y # the bottom of the neck
	var lean: float = EYES.z + (joint.call(NECK_JOINT) as Vector3).z - eye.z # how much further forward the head sits
	var place := func(v: Vector3) -> Vector3:
		var k := smoothstep(top.y + 0.01, low, v.y)
		var q := Vector3(v.x, v.y - low, v.z - eye.z + EYES.z - lean * k)
		# Slim enough at the bottom to go into the collar instead of over it.
		var middle := Vector2(0.0, -0.004 - 0.35 * maxf(q.y, 0.0))
		var out := Vector2(q.x, q.z) - middle
		var widest := lerpf(0.056, 0.20, smoothstep(0.035, 0.12, q.y))
		if out.length() > widest:
			out = out.normalized() * widest
		return Vector3(middle.x + out.x, q.y, middle.y + out.y)
	# Only skin, eyes and hair, and nothing below the collar.
	var new_of := {}
	var picked := PackedInt32Array()
	var tris := PackedInt32Array()
	for t in range(0, index.size(), 3):
		var keep := true
		for k in 3:
			var i := index[t + k]
			keep = keep and code[i].g8 >= 1 and p[i].y > low - 0.075 and absf(p[i].x) < 0.13
		if not keep:
			continue
		for k in 3:
			var i := index[t + k]
			if not new_of.has(i):
				new_of[i] = picked.size()
				picked.append(i)
			tris.append(new_of[i])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for kind: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR, Mesh.ARRAY_TANGENT, Mesh.ARRAY_CUSTOM2]:
		var from: Variant = a[kind]
		var size: int = from.size() / p.size()
		var to: Variant = from.duplicate()
		to.resize(picked.size() * size)
		for i in picked.size():
			for k in size:
				to[i * size + k] = place.call(from[picked[i]]) if kind == Mesh.ARRAY_VERTEX else from[picked[i] * size + k]
		out[kind] = to
	out[Mesh.ARRAY_INDEX] = tris
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	ResourceSaver.save(made, "res://assets/people/driver_head.res", ResourceSaver.FLAG_COMPRESS)
	print("driver's head: %d triangles, %s" % [tris.size() / 3, made.get_aabb()])
	quit()
