extends SceneTree
## Packs the animals modelled by animals.py into meshes the game loads.
##   tools/godot_run.sh 60 --headless -s tools/art/people/pack_animals.gd -- <folder with the .json files>


func _init() -> void:
	var from := OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute("res://assets/animals")
	for file in DirAccess.get_files_at(from):
		if not file.ends_with(".json"):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from.path_join(file)))
		for level in (d["levels"] as Array).size():
			var l: Dictionary = d["levels"][level]
			var n: int = (l["chain"] as Array).size()
			var points := PackedVector3Array()
			var normals := PackedVector3Array()
			var uv := PackedVector2Array()
			var bend := PackedFloat32Array()
			for i in n:
				points.append(Vector3(l["p"][i * 3], l["p"][i * 3 + 1], l["p"][i * 3 + 2]))
				normals.append(Vector3(l["n"][i * 3], l["n"][i * 3 + 1], l["n"][i * 3 + 2]).normalized())
				uv.append(Vector2(l["kind"][i], l["ao"][i]))
				bend.append_array(PackedFloat32Array([l["chain"][i], l["w"][i * 3], l["w"][i * 3 + 1], l["w"][i * 3 + 2]]))
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = points
			a[Mesh.ARRAY_NORMAL] = normals
			a[Mesh.ARRAY_TEX_UV] = uv
			a[Mesh.ARRAY_CUSTOM0] = bend
			a[Mesh.ARRAY_INDEX] = PackedInt32Array(l["t"])
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			if level == 0:
				for key: String in ["fore", "hind", "neck", "tail", "graze"]:
					mesh.set_meta(key, PackedFloat32Array(d[key]))
				mesh.set_meta("leg_x", d["leg_x"])
			ResourceSaver.save(mesh, "res://assets/animals/%s_%d.res" % [d["name"], level], ResourceSaver.FLAG_COMPRESS)
		print("packed ", d["name"])
	quit()
