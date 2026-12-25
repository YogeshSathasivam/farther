class_name TrailerVisual
extends Node3D
## What a trailer looks like: its model with turning wheels, legs that wind up, the lorry's lamps repeated at the
## back, its colours, and what it carries. Give it a Trailer with build(), or show one by itself with dress().

const FOLDER := "res://assets/vehicles/trailers"
## Main colour, second colour and the name on the side, for the box and the tanker. All of them made up.
const LIVERIES := [
	[Color(0.82, 0.83, 0.82), Color(0.05, 0.20, 0.42), "Northwater Freight"],
	[Color(0.80, 0.80, 0.76), Color(0.42, 0.05, 0.05), "Halden & Rowe"],
	[Color(0.10, 0.26, 0.20), Color(0.78, 0.76, 0.66), "Greenfold Foods"],
	[Color(0.83, 0.83, 0.84), Color(0.72, 0.34, 0.02), "Tamber Logistics"],
	[Color(0.05, 0.10, 0.20), Color(0.62, 0.64, 0.66), "Velmor Haulage"],
	[Color(0.84, 0.84, 0.83), Color(0.08, 0.34, 0.34), "Pellacourt"],
]
const CONTAINERS := [Color(0.34, 0.07, 0.04), Color(0.03, 0.14, 0.30), Color(0.05, 0.22, 0.13), Color(0.42, 0.42, 0.41), Color(0.52, 0.22, 0.03), Color(0.30, 0.28, 0.09)]
const FRAMES := [Color(0.42, 0.04, 0.03), Color(0.04, 0.12, 0.30), Color(0.05, 0.05, 0.055), Color(0.05, 0.22, 0.12)]
## What the flatbed can carry.
const LOADS: Array[String] = ["timber", "pipes", "machine", "bales"]
const LEG_LIFT := 0.42
const REPEATED: Array[String] = ["taillight", "brake", "ind_l", "ind_r", "reverse"]

static var _meshes := {} # file name -> {part: mesh}
static var _light := {}

## The Trailer it belongs to, or null when it is only being shown.
var trailer: Node3D
## One node for each wheel, axle by axle, left then right.
var wheels: Array[Node3D] = []
var spin: Array[Node3D] = []
var parts := {}
var lamps := {}
var look := 0
var cargo := ""
var _tow_visual: VehicleVisual
var _tow: Node


## Builds the look of a Trailer, which must have spec, spec_id, wheel_count and the rest.
func build(t: Node3D) -> void:
	trailer = t
	dress(t.get("spec_id"), look, cargo)


## Puts it together: which trailer, which of its colours, and the flatbed's load ("" for none).
func dress(id: String, its_look: int = 0, load_name: String = "") -> void:
	look = its_look
	for c in get_children():
		remove_child(c)
		c.queue_free()
	wheels.clear()
	spin.clear()
	parts.clear()
	var spec := TrailerSpecs.get_spec(id)
	var own := {}
	for n in REPEATED:
		own[n] = VehicleMaterials.lamp(n)
	lamps = own.duplicate()
	var c := colours(id, look)
	own["paint"] = VehicleMaterials.paint(c[0], 1)
	own["paint_stripe"] = VehicleMaterials.paint(c[1], 1)
	var meshes := _load(id)
	for n: String in meshes:
		var mi := MeshInstance3D.new()
		mi.name = n
		mi.mesh = meshes[n]
		VehicleModel._dress(mi, own)
		add_child(mi)
		parts[n] = mi
	_wheels(spec, own)
	set_cargo(load_name if load_name != "" or id != "flatbed" else "")
	set_legs(1.0)
	_words(id, spec, c)


## [main colour, second colour, name] of one of its looks.
static func colours(id: String, which: int) -> Array:
	match id:
		"container": return [CONTAINERS[posmod(which, CONTAINERS.size())], FRAMES[posmod(which, FRAMES.size())], ""]
		"flatbed": return [FRAMES[posmod(which, FRAMES.size())], Color.WHITE, ""]
	var l: Array = LIVERIES[posmod(which, LIVERIES.size())]
	return [l[1], l[1], l[2]] if id == "tanker" else l


static func _load(file: String) -> Dictionary:
	if not _meshes.has(file):
		var entry := {}
		var root := VehicleModel.open("trailers/" + file)
		if root != null:
			for node: Node in root.find_children("*", "MeshInstance3D", true, false):
				entry[String(node.name)] = (node as MeshInstance3D).mesh
			root.free()
		_meshes[file] = entry
	return _meshes[file]


func _wheels(spec: Dictionary, own: Dictionary) -> void:
	var running := _load("running")
	var rim := VehicleModel.rim_mesh("rim_hgv_front")
	var radius: float = spec["wheel_radius"]
	var width: float = spec["wheel_width"]
	var rim_r := radius - 0.215
	own["tyre"] = VehicleMaterials.make("tyre")
	own["tyre"].set_shader_parameter("blocky", 0.15)
	own["rim"] = VehicleMaterials.make("rim")
	for z: float in spec["axles"]:
		for side: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(float(spec["track"]) * 0.5 * side, radius, z)
			add_child(pivot)
			var turning := Node3D.new()
			pivot.add_child(turning)
			var facing := Node3D.new()
			facing.rotation.y = PI if side < 0.0 else 0.0
			turning.add_child(facing)
			for n: String in ["tyre", "disc"]:
				if running.has(n):
					var w := MeshInstance3D.new()
					w.mesh = running[n]
					VehicleModel._dress(w, own)
					facing.add_child(w)
			if rim != null:
				var r := MeshInstance3D.new()
				r.mesh = rim
				r.scale = Vector3(width * 0.5 / VehicleModel.RIM_SIZE.y * 0.97, rim_r / VehicleModel.RIM_SIZE.x, rim_r / VehicleModel.RIM_SIZE.x)
				VehicleModel._dress(r, own)
				facing.add_child(r)
			wheels.append(pivot)
			spin.append(turning)


func _words(id: String, spec: Dictionary, c: Array) -> void:
	if String(c[2]) == "":
		return
	for side: float in [-1.0, 1.0]:
		var words := Label3D.new()
		words.text = c[2]
		words.font_size = 128
		words.pixel_size = 0.0052 if id == "box" else 0.0026
		words.outline_size = 0
		words.modulate = c[1] if id == "box" else Color(0.92, 0.92, 0.90)
		words.shaded = true
		words.double_sided = false
		words.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
		words.visibility_range_end = 160.0
		words.rotation.y = PI * 0.5 * side
		var x := float(spec["width"]) * 0.5
		words.position = Vector3(side * (x + 0.004), 3.25, -float(spec["length"]) * 0.18) if id == "box" else Vector3(side * 1.243, (float(spec["deck"]) + float(spec["height"]) - 0.16) * 0.5, 0.0)
		add_child(words)


## Which load the flatbed shows, and whether the frame has its container on. "" takes it off.
func set_cargo(what: String) -> void:
	cargo = what
	for n in LOADS:
		if parts.has("load_" + n):
			(parts["load_" + n] as Node3D).visible = n == what
	if parts.has("container"):
		(parts["container"] as Node3D).visible = what != "none"


## 0 wound up, 1 standing on them.
func set_legs(down: float) -> void:
	if parts.has("legs"):
		(parts["legs"] as Node3D).position.y = LEG_LIFT * (1.0 - down)


## How bright each lamp at the back is: "taillight", "brake", "ind_l", "ind_r", "reverse".
func set_lamp(n: String, energy: float) -> void:
	(lamps[n] as StandardMaterial3D).emission_energy_multiplier = energy


func _process(_dt: float) -> void:
	if trailer == null:
		return
	var tow: Node = trailer.get("tow")
	if tow != _tow:
		_tow = tow
		_tow_visual = null
		if tow != null:
			for c in tow.get_children():
				if c is VehicleVisual:
					_tow_visual = c
	for n in REPEATED:
		var bright := 0.0
		if _tow_visual != null and _tow_visual.lamps.has(n):
			bright = (_tow_visual.lamps[n] as StandardMaterial3D).emission_energy_multiplier
		set_lamp(n, bright)
	set_legs(float(trailer.get("legs")))


func _physics_process(_dt: float) -> void:
	if trailer == null:
		return
	for i in wheels.size():
		wheels[i].position = trailer.call("wheel_local_position", i)
		spin[i].rotation.x = -float(trailer.get("wheel_spin")[i])


## The light copy for traffic: {"root", "wheels", "body", "tail", "indicators"}, as VehicleModel.light() gives.
static func light(id: String, its_look: int = 0, load_name: String = "") -> Dictionary:
	var meshes := _load(id + "_lod")
	var spec := TrailerSpecs.get_spec(id)
	var c := colours(id, its_look)
	var root := Node3D.new()
	var tail := -1
	var ind := {}
	var body: MeshInstance3D
	for n: String in meshes:
		if n.begins_with("load_") and n != "load_" + load_name:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[n]
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var mat_name: String = src.resource_name if src != null else ""
			mi.set_surface_override_material(s, _light_paint(c[1]) if mat_name == "paint_stripe" else (_light_paint(c[0]) if mat_name == "paint" else VehicleModel.light_material(mat_name)))
			if mat_name == "taillight":
				tail = s
			elif mat_name == "ind_l" or mat_name == "ind_r":
				ind[-1 if mat_name == "ind_l" else 1] = s
		mi.visibility_range_end = 900.0
		root.add_child(mi)
		if n == "body":
			body = mi
	var tyre: Mesh = _load("running").get("lod_tyre")
	var rolling: Array[Node3D] = []
	for z: float in spec["axles"]:
		for side: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(float(spec["track"]) * 0.5 * side, spec["wheel_radius"], z)
			root.add_child(pivot)
			var w := MeshInstance3D.new()
			w.mesh = tyre
			for s in tyre.get_surface_count():
				w.set_surface_override_material(s, VehicleModel.light_material(tyre.surface_get_material(s).resource_name))
			w.rotation.y = PI if side < 0.0 else 0.0
			w.visibility_range_end = 250.0
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			pivot.add_child(w)
			rolling.append(pivot)
	return {"root": root, "wheels": rolling, "body": body, "tail": tail, "indicators": ind}


static func _light_paint(colour: Color) -> Material:
	var key := colour.to_html(false)
	if not _light.has(key):
		_light[key] = VehicleMaterials.paint(colour, 1)
	return _light[key]
