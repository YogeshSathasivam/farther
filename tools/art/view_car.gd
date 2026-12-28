extends Node
## Studio pictures of a vehicle model file, without importing it first.
##   tools/godot_run.sh 60 --windowed --resolution 1280x720 res://tools/art/view_car.tscn -- --vehicle=coupe [--dir=/folder/with/glb] --out=/path/prefix [--views=front34,side] [--paint=3] [--rim_style=2] [--lights]

const VIEWS := {
	"front34": [Vector3(-3.1, 1.15, -4.7), Vector3(0.0, 0.52, -0.1), 32.0],
	"rear34": [Vector3(3.3, 1.35, 4.7), Vector3(0.0, 0.55, 0.1), 32.0],
	"side": [Vector3(-9.0, 0.95, 0.0), Vector3(0.0, 0.62, 0.0), 29.0],
	"front": [Vector3(0.0, 0.85, -8.0), Vector3(0.0, 0.58, 0.0), 17.0],
	"rear": [Vector3(0.0, 0.95, 8.0), Vector3(0.0, 0.6, 0.0), 17.0],
	"top": [Vector3(-0.01, 10.0, 0.0), Vector3(0.0, 0.0, 0.0), 28.0],
	"high": [Vector3(-3.4, 3.2, -4.2), Vector3(0.0, 0.5, 0.0), 32.0],
	"lamp": [Vector3(-1.75, 0.95, -3.2), Vector3(-0.62, 0.60, -1.75), 30.0],
	"tail": [Vector3(1.75, 1.15, 3.4), Vector3(0.62, 0.72, 1.95), 30.0],
	"door": [Vector3(-2.7, 1.25, 0.9), Vector3(-0.8, 0.72, 0.15), 38.0],
	"wheel": [Vector3(-2.2, 0.55, -1.9), Vector3(-0.8, 0.35, -1.3), 28.0],
}

## Seen from inside: offset from the driver's eye, turn, field of view.
const INSIDE := {
	"drive": [Vector3.ZERO, Vector3(-5.0, 0.0, 0.0), 68.0],
	"dash": [Vector3(0.18, 0.0, 0.15), Vector3(-22.0, -12.0, 0.0), 68.0],
	"across": [Vector3(0.0, 0.0, 0.0), Vector3(-18.0, -62.0, 0.0), 72.0],
	"seats": [Vector3(0.38, 0.06, -0.42), Vector3(-26.0, 180.0, 0.0), 80.0],
	"doorin": [Vector3(0.45, 0.0, 0.1), Vector3(-22.0, 75.0, 0.0), 75.0],
}


func _ready() -> void:
	_run.call_deferred()


static func studio(parent: Node) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type sky;
void sky() {
	vec3 d = EYEDIR;
	vec3 c = mix(vec3(0.16, 0.17, 0.19), vec3(0.30, 0.33, 0.38), smoothstep(-0.1, 0.9, d.y));
	if (d.y < 0.0) { c = mix(vec3(0.17), vec3(0.05), smoothstep(0.0, 0.5, -d.y)); }
	vec2 p = d.xz / max(d.y, 0.02);
	float top = smoothstep(1.05, 0.9, abs(p.x)) * smoothstep(3.6, 3.3, abs(p.y)) * step(0.0, d.y);
	c += vec3(3.2) * top;
	float a = atan(d.x, -d.z);
	float wall = smoothstep(0.03, 0.06, d.y) * smoothstep(0.36, 0.30, d.y);
	c += vec3(1.5, 1.45, 1.4) * wall * smoothstep(0.75, 0.6, abs(abs(a) - 1.75));
	c += vec3(0.9, 1.0, 1.15) * wall * smoothstep(0.3, 0.2, abs(a - 0.5));
	COLOR = c;
}"""
	mat.shader = sh
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, -140.0, 0.0)
	sun.light_energy = 1.3
	sun.light_angular_distance = 3.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	parent.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.13, 0.13, 0.135)
	gm.roughness = 0.45
	ground.material_override = gm
	parent.add_child(ground)


func _run() -> void:
	studio(self)
	var id := Args.text("vehicle", "coupe")
	if Args.has("lod"): # how far off (in points of the screen) the simpler meshes may be; 0 always shows the full ones
		get_viewport().mesh_lod_threshold = Args.number("lod")
	if Args.has("dir"):
		VehicleModel.folder = Args.text("dir", "")
	if Args.has("trailer"): # behind the lorry when --vehicle=lorry is given too, else by itself
		var towed := TrailerVisual.new()
		add_child(towed)
		var kind := Args.text("trailer", "box")
		if Args.has("light"):
			towed.add_child(TrailerVisual.light(kind, int(Args.number("look", 0)), Args.text("load", ""))["root"])
		else:
			towed.dress(kind, int(Args.number("look", 0)), Args.text("load", ""))
		if Args.has("vehicle"):
			towed.position.z = (VehicleSpecs.SPECS[id]["hitch"] as Vector3).z - (TrailerSpecs.get_spec(kind)["pin"] as Vector3).z
			towed.set_legs(0.0)
	var spec: Dictionary = VehicleSpecs.SPECS[id]
	var car := VehicleVisual.new()
	car.is_player = true
	add_child(car)
	if Args.has("light"): # the copy used for traffic
		var copy: Dictionary = VehicleModel.light(id, spec["paint"])
		for k: String in copy:
			if copy[k] is Node3D and (copy[k] as Node3D).get_parent() == null:
				add_child(copy[k])
		car.visible = false
	var colour: Color = VehicleOptions.PAINTS[int(Args.number("paint", 0))][1] if Args.has("paint") else spec["paint"]
	var chosen := VehicleOptions.DEFAULTS.duplicate()
	for key: String in chosen:
		var short := key.get_slice("/", 1)
		if Args.has(short) and short != "paint" and short != "plate":
			chosen[key] = Args.number(short, 0)
	car.dress(id, spec, colour, chosen)
	if car.driver != null:
		car.driver.seen = DriverArms.Seen.WHOLE if Args.has("driver") else (DriverArms.Seen.OWN_EYES if Args.has("hands") else DriverArms.Seen.NOTHING)
	car.set_lights(Args.has("lights"))
	if Args.has("lights"):
		for l in car.headlights:
			l.visible = false
		car._lamp("brake", 8.0)
		car._lamp("taillight", 2.2)
	if Args.has("open"):
		car.doors.open_all()
		car.doors.process(9.0)
	car.set_route("27", "Riverside")
	if Args.has("fare"):
		car.set_fare("12.40")
	for i in 2:
		if car.wheel_nodes.size() > i:
			car.wheel_nodes[i].rotation.y = deg_to_rad(float(Args.number("steer", 0.0)))
	if Args.has("trailer") and not Args.has("vehicle"):
		car.visible = false
	var seat: Vector3 = spec["seat"]
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()
	var k := maxf(float(spec["length"]) / 4.5, float(spec["height"]) / 2.0)
	var middle := Vector3(0.0, 0.0, VehicleSpecs.body_middle(spec))
	if Args.has("shots"): # many looks in one run: --shots=x,y,z:x,y,z:fov/x,y,z:x,y,z:fov
		cam.near = 0.03
		var n := 0
		for shot: String in Args.text("shots", "").split("/", false):
			n += 1
			var bits := shot.split(":")
			var from := bits[0].split_floats(",")
			var to := bits[1].split_floats(",")
			cam.fov = float(bits[2])
			cam.look_at_from_position(Vector3(from[0], from[1], from[2]), Vector3(to[0], to[1], to[2]))
			for i in 5:
				await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_%d.png" % [Args.text("out", "car"), n])
		get_tree().quit(0)
		return
	if Args.has("at"): # a look of your own: --at=x,y,z --to=x,y,z --fov=40, saved as "own"
		var q := Args.text("at", "").split_floats(",")
		var t := Args.text("to", "0,1,0").split_floats(",")
		cam.fov = Args.number("fov", 40.0)
		cam.near = 0.03
		cam.look_at_from_position(Vector3(q[0], q[1], q[2]), Vector3(t[0], t[1], t[2]))
		for i in 6:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_own.png" % Args.text("out", "car"))
		get_tree().quit(0)
		return
	var want := Args.text("views", "front34,rear34,side,front").split(",")
	for v: String in want:
		cam.near = 0.03
		if INSIDE.has(v):
			var q: Array = INSIDE[v]
			cam.fov = q[2]
			cam.position = seat + (q[0] as Vector3)
			cam.rotation_degrees = q[1]
		else:
			var a: Array = VIEWS[v]
			cam.fov = a[2]
			cam.position = (a[0] as Vector3) * k + middle
			cam.look_at((a[1] as Vector3) * k + middle, Vector3.UP if v != "top" else Vector3(1, 0, 0))
		for i in 4:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [Args.text("out", "car"), v])
	get_tree().quit(0)

