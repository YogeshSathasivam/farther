extends Node3D
## Pictures of what the building kit makes, without the rest of the world.
##   tools/godot_run.sh 120 --windowed --resolution 1600x900 res://tools/art/look_buildings.tscn -- --defaults --out=/path/prefix
##     --show=house,shop        one lot of each in all six styles, side by side (default)
##     --show=street --style=0 --district=3   a made-up street
##     --hour=10 --weather=fair --lod=0
##     --cams=x;y;z;tx;ty;tz;fov,...   where from, where to
##     --stats                  only prints triangles and time for everything

const SIZES := { # use: [w, d]
	"house": [16.0, 26.0], "semi": [10.0, 24.0], "terrace": [6.5, 20.0], "farmhouse": [26.0, 24.0], "flats": [26.0, 24.0], "shop": [9.0, 16.0],
	"office": [26.0, 24.0], "tower": [36.0, 36.0], "school": [80.0, 62.0], "church": [34.0, 48.0], "hospital": [90.0, 66.0], "station": [70.0, 34.0],
	"hotel": [28.0, 24.0], "hall": [40.0, 32.0], "stadium": [170.0, 140.0], "factory": [80.0, 56.0], "warehouse": [50.0, 40.0], "barn": [24.0, 18.0],
	"park": [80.0, 60.0], "square": [50.0, 40.0], "car_park": [62.0, 40.0], "fuel": [40.0, 30.0], "bus_stop": [16.0, 3.0], "bus_depot": [90.0, 74.0],
	"taxi_rank": [18.0, 3.0], "depot": [100.0, 86.0], "parking": [40.0, 30.0], "cafe": [16.0, 18.0], "services": [70.0, 50.0],
	"lodge": [12.0, 8.0], "pits": [66.0, 10.0], "shed": [9.0, 8.0],
}

## Just enough of a world for the sky.
class Place:
	extends Node3D
	var options := {}
	var wetness := 0.0
	var snow_cover := 0.0


var kit := BuildingKit.new()
var names: PackedStringArray
var at: Atmosphere
var cam: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	names = kit.use_names()
	if Args.has("stats"):
		_stats()
		get_tree().quit()
		return
	add_child(GraphicsControl.new())
	KitLook.ready_up()
	var place := Place.new()
	add_child(place)
	at = Atmosphere.new()
	at.world = place
	add_child(at)
	at.dynamic_weather = false
	at.time_speed = 0.0
	at.season = Args.text("season", "summer")
	cam = Camera3D.new()
	cam.far = 6000.0
	cam.near = 0.1
	add_child(cam)
	cam.make_current()
	var hour := Args.number("hour", 10.0)
	var weather := Args.text("weather", "fair")
	at.time_hours = hour
	at.weather = weather
	at.state = Atmosphere.STATES[weather].duplicate()
	at.attributes.auto_exposure_speed = 20.0
	place.wetness = 1.0 if weather in ["rain", "storm"] else 0.0
	place.snow_cover = 1.0 if weather == "snow" else 0.0
	var i := 0
	for what: String in Args.text("show", "house").split(","):
		var holder := Node3D.new()
		add_child(holder)
		var cams: Array = _street(holder) if what == "street" else _row(holder, what)
		if Args.has("cams"):
			cams = []
			for c: String in Args.text("cams", "").split(","):
				cams.append(Array(c.split_floats(";")))
		for c: Array in cams:
			cam.look_at_from_position(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]))
			cam.fov = c[6] if c.size() > 6 else 60.0
			for f in 50:
				await get_tree().process_frame
				KitLook.set_time(1.0 - smoothstep(0.18, 0.42, at.daylight), hour)
			var img := get_viewport().get_texture().get_image()
			var path := "%s_%s_%d.jpg" % [Args.text("out", "look"), what.replace(" ", "_"), i]
			img.save_jpg(path, 0.9)
			print("saved ", path, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " triangles ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
			i += 1
		holder.queue_free()
	get_tree().quit()


func _show(parent: Node3D, r: Dictionary, pos := Vector3.ZERO) -> void:
	for part: Array in [["solid", KitLook.solid], ["loose", KitLook.solid], ["cut", KitLook.cut], ["glass", KitLook.glass]]:
		if r[part[0]] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = r[part[0]]
		mi.material_override = part[1]
		mi.position = pos
		parent.add_child(mi)
	var props: PackedFloat32Array = r["props"]
	for i in range(0, props.size(), 6):
		var mi := MeshInstance3D.new()
		mi.mesh = kit.prop_mesh(int(props[i]))
		mi.set_surface_override_material(0, KitLook.solid)
		if mi.mesh.get_surface_count() > 1:
			mi.set_surface_override_material(1, KitLook.cut)
		mi.position = pos + Vector3(props[i + 1], props[i + 2], props[i + 3])
		mi.rotation.y = props[i + 4]
		parent.add_child(mi)
	var trees: PackedFloat32Array = r["trees"]
	for i in range(0, trees.size(), 5):
		var mi := MeshInstance3D.new()
		mi.mesh = Flora.near_mesh("broadleaf", 1 if i % 2 == 0 else 3)
		mi.position = pos + Vector3(trees[i], trees[i + 1], trees[i + 2])
		mi.scale = Vector3.ONE * trees[i + 3]
		mi.rotation.y = i * 1.7
		parent.add_child(mi)
	if Args.has("boxes"):
		var b: PackedFloat32Array = r["boxes"]
		for i in range(0, b.size(), 7):
			var mi := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(b[i + 4], b[i + 5], b[i + 6])
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(1, 0.2, 0.1, 0.35)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mi.mesh = box
			mi.material_override = m
			mi.position = pos + Vector3(b[i], b[i + 1], b[i + 2])
			mi.rotation.y = b[i + 3]
			parent.add_child(mi)
	print("  tris %d boxes %d doors %d lights %d props %d trees %d" % [r["tris"], r["boxes"].size() / 7, r["doors"].size() / 4, r["lights"].size() / 7, props.size() / 6, trees.size() / 5])


func _ground(parent: Node3D, size: Vector2, y: float, colour: Color, z := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	mi.mesh = plane
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.9
	mi.material_override = m
	mi.position = Vector3(0.0, y, z)
	parent.add_child(mi)


func _row(parent: Node3D, what: String) -> Array:
	var use := names.find(what)
	var size: Array = SIZES[what]
	var w := Args.number("width", float(size[0]))
	var d := Args.number("depth", float(size[1]))
	var only := int(Args.number("style", -1))
	var gap := 0.0 if what == "terrace" or what == "shop" else 3.0
	var count := 6 if only < 0 else 1
	for s in count:
		var style := s if only < 0 else only
		var lot := {"w": w, "d": d, "use": use, "seed": 1000 + s * 17 + int(Args.number("seed", 0)), "left": gap == 0.0 and s > 0, "right": gap == 0.0 and s < 5}
		_show(parent, kit.build(lot, style, int(Args.number("lod", 0))), Vector3((s - (count - 1) * 0.5) * (w + gap), 0.0, 0.0))
	_ground(parent, Vector2(900, 900), -0.06, Color(0.12, 0.17, 0.06))
	_ground(parent, Vector2(900, 8), 0.0, Color(0.06, 0.06, 0.065), d * 0.5 + 6.5)
	if Args.has("each"): # one picture of each, from the front corner
		var all: Array = []
		for s in count:
			var x := (s - (count - 1) * 0.5) * (w + gap)
			var far := maxf(w * 0.62, 7.0)
			var up := Args.number("up", 2.2)
			all.append([x + far * 0.55 * (1 if s % 2 == 0 else -1), up, d * 0.5 + far, x, Args.number("aim", 3.2), d * 0.1, 66.0])
		return all
	var span := (count * (w + gap)) * 0.5
	if only >= 0:
		return [[w * 0.45, 1.7, d * 0.5 + 9.0, 0.0, 3.0, 0.0, 65.0], [-w * 0.8, maxf(d * 0.5, 14.0), d * 0.9 + 8.0, 0.0, 2.0, 0.0, 55.0]]
	return [[-span * 0.5, 3.0, d * 0.5 + 4.0 + span * 0.42, -span * 0.5, 4.0, 0.0, 64.0], [span * 0.5, 3.0, d * 0.5 + 4.0 + span * 0.42, span * 0.5, 4.0, 0.0, 64.0], [0.0, 24.0 + d * 0.4, d * 0.5 + span * 0.8, 0.0, 0.0, -d * 0.1, 60.0]]


func _street(parent: Node3D) -> Array:
	var style := int(Args.number("style", 0))
	var district := int(Args.number("district", 3))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(Args.number("seed", 5))
	var half := {1: 3.2, 2: 5.6, 3: 6.8, 4: 3.0, 5: 5.6, 6: 5.0, 7: 6.0}.get(district, 5.0) as float
	var pave := {1: 1.6, 2: 3.0, 3: 4.2, 4: 1.8, 5: 2.6, 6: 2.0, 7: 2.2}.get(district, 2.5) as float
	var pick := {
		1: ["house", "house", "terrace", "house", "shop", "semi"], 2: ["shop", "shop", "shop", "cafe", "hotel", "shop", "flats"],
		3: ["shop", "office", "shop", "tower", "shop", "hotel", "office", "flats"], 4: ["terrace", "terrace", "shop", "terrace", "cafe"],
		5: ["flats", "flats", "shop"], 6: ["house", "semi", "semi", "house"], 7: ["warehouse", "factory", "warehouse"],
	}.get(district, ["house"]) as Array
	var lots: Array = []
	var streets: Array = []
	var length := 260.0
	for side: int in [-1, 1]:
		var z := -length * 0.5
		var k := rng.randi() % pick.size()
		var last := ""
		while z < length * 0.5:
			var what: String = pick[k % pick.size()]
			k += 1 if last != "semi" or what != "semi" else 1
			var w: float = SIZES[what][0]
			var d: float = SIZES[what][1]
			if what == "shop":
				w = rng.randf_range(6.5, 12.0)
			var x := side * (half + pave + d * 0.5)
			lots.append({"x": x, "z": z + w * 0.5, "y": 0.0, "yaw": -side * PI * 0.5, "w": w, "d": d, "use": names.find(what), "seed": rng.randi(), "style": style, "left": false, "right": false})
			z += w
			last = what
		for i in range(lots.size()):
			pass
		var kerb := PackedVector3Array()
		var away := PackedVector3Array()
		for p in 66:
			kerb.append(Vector3(side * half, 0.12, -length * 0.5 + p * 4.0))
			away.append(Vector3(side, 0.0, 0.0))
		streets.append({"kerb": kerb, "away": away, "s0": 0.0, "pave": pave, "district": district, "side": side, "length": 264.0, "clear": PackedFloat32Array(), "seed": 77 + side, "style": style})
	# Neighbours that touch share a wall.
	for a: Dictionary in lots:
		for b: Dictionary in lots:
			if a == b or signf(a["x"]) != signf(b["x"]):
				continue
			if absf(absf(float(a["z"]) - float(b["z"])) - (float(a["w"]) + float(b["w"])) * 0.5) < 0.1:
				var to_right := (float(b["z"]) - float(a["z"])) * -signf(float(a["yaw"])) > 0.0
				var both := [names[a["use"]], names[b["use"]]]
				if both[0] in ["shop", "terrace"] and both[1] in ["shop", "terrace"]:
					a["right" if to_right else "left"] = true
	var t := Time.get_ticks_usec()
	var r := kit.build_all(lots, streets, 0.0, 0.0, int(Args.number("lod", 0)))
	print("street made in %.1f ms, %d lots" % [(Time.get_ticks_usec() - t) / 1000.0, lots.size()])
	_show(parent, r)
	_ground(parent, Vector2(900, 900), -0.06, Color(0.12, 0.17, 0.06))
	var road := MeshInstance3D.new()
	var box := PlaneMesh.new()
	box.size = Vector2(half * 2.0, 270.0)
	road.mesh = box
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.075, 0.075, 0.08)
	m.roughness = 0.85
	road.material_override = m
	parent.add_child(road)
	for side: int in [-1, 1]:
		var pv := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(pave, 0.12, 270.0)
		pv.mesh = pb
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.3, 0.29, 0.28)
		pv.material_override = pm
		pv.position = Vector3(side * (half + pave * 0.5), 0.055, 0.0)
		parent.add_child(pv)
	return [[1.6, 1.25, 60.0, 0.4, 2.6, 0.0, 66.0], [half + pave * 0.6, 1.75, 40.0, half * 0.2 - 4.0, 3.4, 0.0, 66.0], [half + 1.0, 1.75, -20.0, -half - pave - 3.0, 3.6, -28.0, 62.0], [30.0, 42.0, 80.0, 0.0, 0.0, 0.0, 60.0]]


func _stats() -> void:
	for what in names:
		if not SIZES.has(what):
			print("no size for ", what)
			continue
		var line := "%-10s" % what
		for lod in 3:
			var tris := 0
			var t := Time.get_ticks_usec()
			for style in 6:
				tris += int(kit.build({"w": SIZES[what][0], "d": SIZES[what][1], "use": names.find(what), "seed": 5 + style}, style, lod)["tris"])
			line += "  lod%d %7d tris %6.2f ms" % [lod, tris / 6, (Time.get_ticks_usec() - t) / 6000.0]
		print(line)
