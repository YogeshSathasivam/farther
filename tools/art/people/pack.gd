extends SceneTree
## Turns what build.py wrote into what the game loads: near and middling shapes, one sheet of points for all far ones, and the skeletons.
##   Godot --headless --path . -s tools/art/people/pack.gd -- <people's folder> <props' folder>

const LEVELS := 2


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var from := args[0]
	var to := "res://assets/people"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(to + "/shapes"))
	var names: Array[String] = []
	for f in DirAccess.get_files_at(from):
		if f.ends_with(".json"):
			names.append(f.get_basename())
	names.sort()
	var folk := PeopleCast.new()
	var far: Array = [[], []]
	var counts := [0, 0]
	for n in names:
		var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from + "/" + n + ".json"))
		var parts := _parts(head, from + "/" + n + ".bin")
		for level in LEVELS:
			var mesh := _mesh(parts, level)
			ResourceSaver.save(mesh, "%s/shapes/%s_%d.res" % [to, n, level], ResourceSaver.FLAG_COMPRESS)
		for i in 2:
			far[i].append(_far_row(parts, 2 + i))
			counts[i] = maxi(counts[i], (parts["%d/code" % (2 + i)] as PackedByteArray).size() / 4)
		folk.names.append(n)
		folk.tall.append(float(head["tall"]))
		folk.gender.append(float(head["gender"]))
		folk.age.append(float(head["age"]))
		folk.fair.append(float(head["fair"]))
		folk.tags.append(PackedStringArray(head["tags"]))
		for j: Array in head["joints"]:
			for v: float in j:
				folk.joints.append(v)
		for m: Array in head["fix"]:
			for r: Array in m:
				for v: float in r:
					folk.fix.append(v)
	for i in 2:
		var wide: int = counts[i] * 5
		var all := PackedByteArray()
		for row: PackedByteArray in far[i]:
			row.resize(wide * 4)
			all.append_array(row)
		var img := Image.create_from_data(wide, names.size(), false, Image.FORMAT_RGBA8, all)
		ResourceSaver.save(ImageTexture.create_from_image(img), "%s/far_%d.res" % [to, i], ResourceSaver.FLAG_COMPRESS)
		folk.far_points.append(counts[i])
	folk.props.resize(8)
	for f in DirAccess.get_files_at(args[1]):
		if f.ends_with(".json"):
			var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[1] + "/" + f))
			var n := f.get_basename()
			folk.props[int(head["order"])] = n
			ResourceSaver.save(_mesh(_parts(head, args[1] + "/" + n + ".bin"), 0), "%s/shapes/prop_%s.res" % [to, n], ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(folk, to + "/cast.res", ResourceSaver.FLAG_COMPRESS)
	print("packed %d people, far points %s" % [names.size(), counts])
	quit()


func _parts(head: Dictionary, path: String) -> Dictionary:
	var blob := FileAccess.get_file_as_bytes(path)
	var parts := {}
	for a: Array in head["arrays"]:
		var size := 1
		for k: float in a[3]:
			size *= int(k)
		size *= 1 if a[2] == "uint8" else 4
		parts["%d/%s" % [int(a[0]), a[1]]] = blob.slice(int(a[4]), int(a[4]) + size)
	return parts


func _v3(b: PackedByteArray) -> PackedVector3Array:
	return b.to_vector3_array()


func _mesh(parts: Dictionary, level: int) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var key := "%d/" % level
	a[Mesh.ARRAY_VERTEX] = _v3(parts[key + "p"])
	a[Mesh.ARRAY_NORMAL] = _v3(parts[key + "n"])
	a[Mesh.ARRAY_TEX_UV] = (parts[key + "uv"] as PackedByteArray).to_vector2_array()
	a[Mesh.ARRAY_TANGENT] = (parts[key + "tan"] as PackedByteArray).to_float32_array()
	a[Mesh.ARRAY_INDEX] = (parts[key + "index"] as PackedByteArray).to_int32_array()
	var code: PackedByteArray = parts[key + "code"]
	var colours := PackedColorArray()
	colours.resize(code.size() / 4)
	for i in colours.size():
		colours[i] = Color8(code[i * 4], code[i * 4 + 1], code[i * 4 + 2], code[i * 4 + 3])
	a[Mesh.ARRAY_COLOR] = colours
	a[Mesh.ARRAY_CUSTOM0] = parts[key + "bones"]
	a[Mesh.ARRAY_CUSTOM1] = parts[key + "weights"]
	var morph: PackedFloat32Array = (parts[key + "morph"] as PackedByteArray).to_float32_array()
	var half := PackedByteArray()
	half.resize(morph.size() * 2)
	for i in morph.size():
		half.encode_half(i * 2, morph[i])
	a[Mesh.ARRAY_CUSTOM2] = half
	var flags := (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
	return mesh


## Five dots a point: place and height of it, direction, texture place, what it is made of, and its two strongest bones.
func _far_row(parts: Dictionary, level: int) -> PackedByteArray:
	var key := "%d/" % level
	var p := _v3(parts[key + "p"])
	var n := _v3(parts[key + "n"])
	var uv: PackedVector2Array = (parts[key + "uv"] as PackedByteArray).to_vector2_array()
	var code: PackedByteArray = parts[key + "code"]
	var bones: PackedByteArray = parts[key + "bones"]
	var weights: PackedByteArray = parts[key + "weights"]
	var out := PackedByteArray()
	out.resize(p.size() * 20)
	for i in p.size():
		var o := i * 20
		out.encode_u16(o, _short((p[i].x + 2.0) / 4.0))
		out.encode_u16(o + 2, _short((p[i].y + 1.0) / 4.0))
		out.encode_u16(o + 4, _short((p[i].z + 2.0) / 4.0))
		var e := n[i].octahedron_encode()
		out[o + 6] = roundi(e.x * 255.0)
		out[o + 7] = roundi(e.y * 255.0)
		out.encode_u16(o + 8, _short(uv[i].x))
		out.encode_u16(o + 10, _short(uv[i].y))
		for k in 4:
			out[o + 12 + k] = code[i * 4 + k]
		out[o + 16] = bones[i * 4]
		out[o + 17] = bones[i * 4 + 1]
		var sum := weights[i * 4] + weights[i * 4 + 1]
		out[o + 18] = roundi(255.0 * weights[i * 4] / maxf(sum, 1.0))
	return out


func _short(v: float) -> int:
	return clampi(roundi(v * 65535.0), 0, 65535)
