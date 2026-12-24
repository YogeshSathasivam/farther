class_name MaterialKinds
## Every built-in material with its own mix of options is a shader of its own to the graphics
## chip. This writes down the mixes found in a running game (--material-kinds=file, used by
## tools/art/list_materials.sh), so that WarmUp can prepare them before they are first seen.

const LIST := "res://assets/ui/material_kinds.json"


## Adds what is in the tree under a node to the list in a file.
static func gather(root: Node, path: String) -> void:
	var found := {}
	for line: Variant in read(path):
		found[JSON.stringify(line, "", true)] = true
	var before := found.size()
	for n: Node in [root] + root.find_children("*", "", true, false):
		for m: Material in _materials(n):
			while m != null:
				if m is StandardMaterial3D or m is ParticleProcessMaterial:
					found[JSON.stringify(_kind(m), "", true)] = true
				m = m.next_pass
	var lines := found.keys()
	lines.sort()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[\n" + ",\n".join(PackedStringArray(lines)) + "\n]\n")
	print("material kinds: %d, %d of them new" % [found.size(), found.size() - before])


static func read(path: String = LIST) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Array else []


static func make(kind: Dictionary) -> Material:
	var m: Material = StandardMaterial3D.new() if kind["class"] == "StandardMaterial3D" else ParticleProcessMaterial.new()
	for key: String in kind:
		if key != "class":
			m.set(key, kind[key])
	return m


static func _kind(m: Material) -> Dictionary:
	var out := {"class": m.get_class()}
	var plain: Material = StandardMaterial3D.new() if m is StandardMaterial3D else ParticleProcessMaterial.new()
	for p: Dictionary in m.get_property_list():
		if int(p["type"]) != TYPE_BOOL and not (int(p["type"]) == TYPE_INT and int(p["hint"]) == PROPERTY_HINT_ENUM):
			continue
		var key := String(p["name"])
		if key.begins_with("resource_") or m.get(key) == plain.get(key):
			continue
		out[key] = m.get(key) if int(p["type"]) == TYPE_BOOL else float(m.get(key)) # as JSON reads it back
	return out


static func _materials(n: Node) -> Array:
	var out: Array = []
	if n is GeometryInstance3D:
		out.append(n.material_override)
		out.append(n.material_overlay)
	if n is MeshInstance3D and n.mesh != null:
		for i in n.mesh.get_surface_count():
			out.append(n.get_active_material(i))
			out.append(n.mesh.surface_get_material(i))
	elif n is MultiMeshInstance3D and n.multimesh != null and n.multimesh.mesh != null:
		for i in n.multimesh.mesh.get_surface_count():
			out.append(n.multimesh.mesh.surface_get_material(i))
	elif n is GPUParticles3D:
		out.append(n.process_material)
		for i in n.draw_passes:
			var mesh: Mesh = n.get_draw_pass_mesh(i)
			if mesh != null:
				for k in mesh.get_surface_count():
					out.append(mesh.surface_get_material(k))
	elif n is CPUParticles3D and n.mesh != null:
		for k in n.mesh.get_surface_count():
			out.append(n.mesh.surface_get_material(k))
	return out.filter(func(m: Variant) -> bool: return m != null)
