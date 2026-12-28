class_name Animals
extends Node3D
## Cows, sheep and horses in the fields, deer near the woods at dusk, birds on the road and in the sky, and the dogs
## that people walk. They get out of the way of every car, and none is ever hurt.

enum Do { STAND, GRAZE, WALK, RUN, SIT, FLY, HEEL }

const CELL := 260.0
const SHOWN := 420.0 # metres to which herds are kept
const LEVELS := [22.0, 70.0, 420.0]
const SPECIES := {
	# walk and run in metres a second; stride: metres for one round of the legs at a walk, trot and gallop
	"cow": {"coat": 0, "walk": 0.9, "run": 5.5, "stride": [1.45, 2.3, 3.6], "long": 1.3, "wide": 0.45},
	"sheep": {"coat": 1, "walk": 0.8, "run": 5.0, "stride": [0.78, 1.3, 2.0], "long": 0.7, "wide": 0.30},
	"horse": {"coat": 2, "walk": 1.4, "run": 9.5, "stride": [1.70, 2.7, 4.6], "long": 1.3, "wide": 0.40},
	"doe": {"coat": 3, "walk": 1.1, "run": 11.0, "stride": [1.22, 2.0, 3.6], "long": 0.8, "wide": 0.25},
	"stag": {"coat": 3, "walk": 1.1, "run": 11.0, "stride": [1.22, 2.0, 3.6], "long": 0.9, "wide": 0.35},
	"dog": {"coat": 4, "walk": 1.3, "run": 6.0, "stride": [0.60, 1.0, 1.7], "long": 0.45, "wide": 0.15},
	"bird": {"coat": 5, "walk": 0.3, "run": 11.0, "stride": [1.0, 1.0, 1.0], "long": 0.2, "wide": 0.2},
}


class Beast:
	var kind := ""
	var x := 0.0 # world
	var y := 0.0
	var z := 0.0
	var yaw := 0.0
	var pitch := 0.0
	var speed := 0.0
	var want := 0.0
	var phase := 0.0
	var gait := 0.0
	var down := 0.0 # head at the grass
	var turned := 0.0 # head to the side
	var want_turned := 0.0
	var fold := 0.0
	var seed := 0.0
	var scale := 1.0
	var shown := 1.0
	var doing := Do.STAND
	var until := 0.0
	var tx := 0.0
	var tz := 0.0
	var ty := 0.0
	var ground := 0.0
	var ground_at := 0.0
	var herd: Dictionary
	var owner: Person
	var climb := 0.0


var world: World
var player: Vehicle
var clock := 0.0
var last_ms := 0.0
var stats := {"fled": 0, "flew": 0, "vanished": 0}
var herds := {} # cell -> {"kind", "beasts", "x", "z", "r"}, or null while it is looked for
var loose: Array[Beast] = [] # birds and dogs
var _draws := {} # species -> [[MultiMesh, instance, room], ...] by level
var _rows := {} # what was drawn last: [species, level] -> the places
var _materials := {}
var _rng := RandomNumberGenerator.new()
var _look := 0.0
var _birds := 6.0
var _leads: MultiMeshInstance3D


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.randomize()
	for kind: String in SPECIES:
		if ResourceLoader.exists("res://assets/animals/%s_0.res" % kind):
			_make_draw(kind)
	var thread := CylinderMesh.new()
	thread.top_radius = 0.006
	thread.bottom_radius = 0.006
	thread.height = 1.0
	thread.radial_segments = 5
	thread.rings = 0
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.09, 0.05, 0.04)
	thread.material = m
	_leads = MultiMeshInstance3D.new()
	_leads.multimesh = MultiMesh.new()
	_leads.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_leads.multimesh.mesh = thread
	_leads.visibility_range_end = 40.0
	add_child(_leads)


func set_player(v: Vehicle, _d: PlayerDriver) -> void:
	player = v


func _make_draw(kind: String) -> void:
	var first: ArrayMesh = load("res://assets/animals/%s_0.res" % kind)
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/animal.gdshader")
	var a: PackedFloat32Array = first.get_meta("fore")
	var b: PackedFloat32Array = first.get_meta("hind")
	var n: PackedFloat32Array = first.get_meta("neck")
	var t: PackedFloat32Array = first.get_meta("tail")
	var g: PackedFloat32Array = first.get_meta("graze")
	m.set_shader_parameter("fore_a", Vector4(a[0], a[1], a[2], a[3]))
	m.set_shader_parameter("fore_b", Vector4(a[4], a[5], 0.0, 0.0))
	m.set_shader_parameter("hind_a", Vector4(b[0], b[1], b[2], b[3]))
	m.set_shader_parameter("hind_b", Vector4(b[4], b[5], 0.0, 0.0))
	m.set_shader_parameter("neck", Vector4(n[0], n[1], n[2], n[3]))
	m.set_shader_parameter("tail", Vector2(t[0], t[1]))
	m.set_shader_parameter("graze", Vector4(g[0], g[1], g[2], g[3]))
	m.set_shader_parameter("leg_x", float(first.get_meta("leg_x")))
	m.set_shader_parameter("coat", int(SPECIES[kind]["coat"]))
	_materials[kind] = m
	var list := []
	for level in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = load("res://assets/animals/%s_%d.res" % [kind, level])
		var i := MultiMeshInstance3D.new()
		i.multimesh = mm
		i.material_override = m
		i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(i)
		list.append(mm)
	_draws[kind] = list


func _process(dt: float) -> void:
	var from := Time.get_ticks_usec()
	clock += dt
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := (world.people as People).eye
	var ex := eye.x + world.origin_x
	var ez := eye.z + world.origin_z
	var on := String(Settings.v("people/density")) != "off"
	_look -= dt
	if _look <= 0.0:
		_look = 0.6
		_find_herds(ex, ez, on)
	_birds -= dt
	if _birds <= 0.0 and on:
		_birds = _rng.randf_range(5.0, 14.0)
		_send_birds(cam)
	for cell: Vector2i in herds:
		var h: Dictionary = herds[cell]
		for b: Beast in h.get("beasts", []):
			_live(b, dt, ex, ez)
	for i in range(loose.size() - 1, -1, -1):
		var b := loose[i]
		_live(b, dt, ex, ez)
		if b.shown <= 0.0 or b.owner == null and Vector2(b.x - ex, b.z - ez).length() > 320.0:
			loose.remove_at(i)
	_draw(ex, ez)
	last_ms = (Time.get_ticks_usec() - from) / 1000.0


# --- Herds ---

func _find_herds(ex: float, ez: float, on: bool) -> void:
	var c := Vector2i(floori(ex / CELL), floori(ez / CELL))
	if on:
		for i in range(-1, 3):
			for j in range(-1, 3):
				var cell := c + Vector2i(i - (0 if fposmod(ex, CELL) > CELL * 0.5 else 1), j - (0 if fposmod(ez, CELL) > CELL * 0.5 else 1))
				if not herds.has(cell):
					herds[cell] = {}
					var a := world.atmosphere as Node
					var dusk := a != null and float(a.get("daylight")) < 0.62
					world.jobs.add(900.0, _plan_herd.bind(world.places, cell, dusk), _accept_herd.bind(cell))
	for cell: Vector2i in herds.keys():
		var h: Dictionary = herds[cell]
		if h.is_empty():
			if maxi(absi(cell.x - c.x), absi(cell.y - c.y)) > 3:
				herds.erase(cell)
		elif not on or Vector2(float(h["x"]) - ex, float(h["z"]) - ez).length() > SHOWN + 80.0:
			herds.erase(cell)


## Whether a cell has a herd, and where each animal stands. The same place always has the same one.
static func _plan_herd(places: Places, cell: Vector2i, dusk: bool) -> Dictionary:
	var gen := places.gen
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([cell.x, cell.y, 77])
	var x := 0.0
	var z := 0.0
	var out := false # in the country, not among houses
	for i in 24: # grazing land rather than somebody's wheat
		x = (cell.x + rng.randf_range(0.08, 0.92)) * CELL
		z = (cell.y + rng.randf_range(0.08, 0.92)) * CELL
		out = _grazing(gen, x, z) and places.place_near(x, z).is_empty()
		if out:
			break
	if not out and not places.place_near(x, z).is_empty():
		return {}
	var b := gen.biome_at(x, z)
	if b[2] > 0.45 or b[6] > 0.3 or b[9] < 1.5:
		return {}
	var kind := ""
	var roll := rng.randf()
	if b[7] > 0.28 and b[8] < 0.4:
		if roll < (0.40 if dusk else 0.05):
			kind = "doe"
	elif b[8] > 0.35:
		if roll < 0.88:
			kind = "cow" if roll < 0.42 else ("sheep" if roll < 0.70 else "horse")
	elif b[7] < 0.12 and roll < 0.24:
		kind = "sheep"
	if kind == "":
		return {}
	var count := {"cow": rng.randi_range(5, 12), "sheep": rng.randi_range(8, 18), "horse": rng.randi_range(2, 5), "doe": rng.randi_range(2, 5)}[kind] as int
	var r := {"cow": 30.0, "sheep": 24.0, "horse": 26.0, "doe": 12.0}[kind] as float
	var list: Array[Beast] = []
	var facing := rng.randf() * TAU # most look the same way, as herds do
	for i in count * 3:
		if list.size() >= count:
			break
		var g := rng.randf() * TAU
		var d := sqrt(rng.randf()) * r
		var a := Beast.new()
		a.kind = "stag" if kind == "doe" and list.is_empty() and rng.randf() < 0.6 else kind
		a.x = x + cos(g) * d
		a.z = z + sin(g) * d
		var s := gen.surface_at(a.x, a.z)
		if not _is_open(s, 16.0) or not _grazing(gen, a.x, a.z) or s[8] >= 1.0 and s[4] < 60.0 or s[11] < 30.0 or not places.place_near(a.x, a.z).is_empty():
			continue
		if absf(gen.height(a.x + 3.0, a.z) - s[6]) > 1.1 or absf(gen.height(a.x, a.z + 3.0) - s[6]) > 1.1:
			continue
		var close := false
		for o in list:
			close = close or Vector2(o.x - a.x, o.z - a.z).length() < 2.4
		if close:
			continue
		a.y = s[6]
		a.ground = a.y
		a.yaw = facing + rng.randfn(0.0, 0.8)
		a.seed = rng.randf()
		a.scale = rng.randf_range(0.93, 1.05) * (0.66 if rng.randf() < 0.14 and kind != "horse" and list.size() > 1 else 1.0)
		a.phase = rng.randf()
		a.doing = Do.GRAZE if rng.randf() < 0.7 else Do.STAND
		a.down = 1.0 if a.doing == Do.GRAZE else 0.0
		a.until = rng.randf_range(2.0, 14.0)
		list.append(a)
	if list.is_empty():
		return {}
	return {"kind": kind, "beasts": list, "x": x, "z": z, "r": r}


func _accept_herd(h: Dictionary, cell: Vector2i) -> void:
	if not herds.has(cell) or h.is_empty():
		return
	for b: Beast in h["beasts"]:
		b.herd = h
		b.until += clock
	herds[cell] = h


# --- One animal ---

func _live(b: Beast, dt: float, ex: float, ez: float) -> void:
	var dx := b.x - ex
	var dz := b.z - ez
	var far := dx * dx + dz * dz
	var what: Dictionary = SPECIES[b.kind]
	# The car comes first, even when the camera is somewhere else.
	var warned := player != null and is_instance_valid(player) and b.kind != "dog" and _mind_car(b, what)
	if far > SHOWN * SHOWN and not warned and b.herd != null and not b.herd.is_empty():
		return
	if b.owner != null:
		_heel(b, dt)
	elif b.doing == Do.FLY:
		_fly(b, dt)
		return
	elif clock > b.until:
		_choose(b, what)
	var way := b.yaw
	if b.doing == Do.WALK or b.doing == Do.RUN:
		var gx := b.tx - b.x
		var gz := b.tz - b.z
		if gx * gx + gz * gz < 1.5:
			b.want = 0.0
			b.until = minf(b.until, clock + 0.3)
		else:
			way = atan2(-gx, -gz)
	b.speed = move_toward(b.speed, b.want, dt * (7.0 if b.want > 3.0 else 1.6))
	if b.speed > 0.02:
		b.yaw = rotate_toward(b.yaw, way, dt * (2.6 if b.doing == Do.RUN else 0.9) * clampf(b.speed, 0.3, 1.0))
		b.x -= sin(b.yaw) * b.speed * dt
		b.z -= cos(b.yaw) * b.speed * dt
		var stride: Array = what["stride"]
		var gait := 1.0 + clampf((b.speed - float(what["walk"]) * 1.5) / 1.2, 0.0, 1.0) + clampf((b.speed - float(what["run"]) * 0.55) / 1.5, 0.0, 1.0)
		b.gait = move_toward(b.gait, gait * clampf(b.speed / 0.35, 0.0, 1.0), dt * 4.0)
		var g := clampf(b.gait, 1.0, 3.0)
		var long := lerpf(stride[0], stride[1], clampf(g - 1.0, 0.0, 1.0)) if g < 2.0 else lerpf(stride[1], stride[2], g - 2.0)
		b.phase = fposmod(b.phase + b.speed * dt / (long * b.scale), 1.0)
		if clock > b.ground_at and b.owner == null:
			b.ground_at = clock + (0.12 if far < 3600.0 else 0.4)
			b.ground = world.gen.height(b.x, b.z)
			var l := float(what["long"]) * 0.6
			if b.kind != "bird":
				_mind_water(b)
			b.climb = atan2(world.gen.height(b.x - sin(b.yaw) * l, b.z - cos(b.yaw) * l) - b.ground, l)
	else:
		b.gait = move_toward(b.gait, 0.0, dt * 3.0)
	b.y = lerpf(b.y, b.ground, 1.0 - exp(-9.0 * dt))
	b.pitch = lerpf(b.pitch, clampf(b.climb, -0.4, 0.4), 1.0 - exp(-4.0 * dt))
	b.down = move_toward(b.down, 1.0 if b.doing == Do.GRAZE else 0.0, dt * (0.7 if b.doing != Do.RUN else 2.5))
	b.turned = lerpf(b.turned, b.want_turned, 1.0 - exp(-2.5 * dt))


func _choose(b: Beast, what: Dictionary) -> void:
	b.want_turned = 0.0
	if b.kind == "bird":
		b.until = clock + _rng.randf_range(0.4, 2.0)
		b.doing = Do.WALK if _rng.randf() < 0.4 else Do.STAND
		b.want = 0.25 if b.doing == Do.WALK else 0.0
		b.tx = b.x + _rng.randf_range(-1.5, 1.5)
		b.tz = b.z + _rng.randf_range(-1.5, 1.5)
		return
	var r := _rng.randf()
	b.want = 0.0
	if r < 0.55:
		b.doing = Do.GRAZE
		b.until = clock + _rng.randf_range(8.0, 30.0)
	elif r < 0.75:
		b.doing = Do.STAND
		b.want_turned = _rng.randf_range(-0.8, 0.8)
		b.until = clock + _rng.randf_range(3.0, 9.0)
	else:
		# A few steps to fresh grass, within the herd's own piece of land.
		b.doing = Do.WALK
		b.want = float(what["walk"]) * _rng.randf_range(0.7, 1.0)
		b.until = clock + _rng.randf_range(4.0, 14.0)
		var h := b.herd
		for i in 5:
			b.tx = b.x + _rng.randf_range(-9.0, 9.0)
			b.tz = b.z + _rng.randf_range(-9.0, 9.0)
			if Vector2(b.tx - float(h["x"]), b.tz - float(h["z"])).length() < float(h["r"]) * 1.3 and _open(b.tx, b.tz):
				return
		b.doing = Do.STAND
		b.want = 0.0


func _open(x: float, z: float) -> bool:
	return _is_open(world.gen.surface_at(x, z), 14.0) and _grazing(world.gen, x, z)


## Grass: a pasture, or land that is not farmed.
static func _grazing(gen: WorldGen, x: float, z: float) -> bool:
	return gen.crop_at(x, z) in ["", "pasture"]


## Open land: so far from the edge of any road, no junction, no tunnel under it, and dry.
static func _is_open(s: PackedFloat32Array, off_road: float) -> bool:
	var junction := s[1] >= 0.0 and s[4] > 1e5
	return not junction and s[4] > s[3] + off_road and s[10] < 0.0 and int(s[0]) != Surfaces.WATER and s[6] > 0.5


## Running or walking, nobody goes into a river or a lake: turns along the bank, or stands still.
func _mind_water(b: Beast) -> void:
	var d := 3.0 + b.speed * 0.9
	var way := atan2(b.x - b.tx, b.z - b.tz)
	for turn: float in [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9]:
		var fx := -sin(way + turn)
		var fz := -cos(way + turn)
		if is_nan(world.gen.water_level_at(b.x + fx * d, b.z + fz * d)):
			if turn != 0.0:
				b.tx = b.x + fx * 25.0
				b.tz = b.z + fz * 25.0
			return
	b.want = 0.0
	b.doing = Do.STAND


## Away from the player's car in good time, and never under it. Says whether the car is anywhere near.
func _mind_car(b: Beast, what: Dictionary) -> bool:
	var px := player.global_position.x + world.origin_x
	var pz := player.global_position.z + world.origin_z
	var dx := b.x - px
	var dz := b.z - pz
	var d2 := dx * dx + dz * dz
	if d2 > 14400.0:
		return false
	var v := player.linear_velocity
	var speed := Vector2(v.x, v.z).length()
	var d := sqrt(d2)
	if b.kind == "bird":
		if b.doing != Do.FLY and d < 9.0 + speed * 1.1 and (speed > 1.0 or d < 4.0):
			_take_off(b, dx / maxf(d, 0.1), dz / maxf(d, 0.1))
		return true
	var shy := 60.0 if b.kind == "doe" or b.kind == "stag" else 9.0
	var closing := (v.x * dx + v.z * dz) / maxf(d, 0.1)
	var scared := d < shy and (speed > 1.5 or d < shy * 0.4) or closing > 3.0 and d < closing * 2.6 and absf(v.x * dz - v.z * dx) / maxf(speed, 0.1) < 5.0 and d < 60.0
	if scared:
		if b.doing != Do.RUN:
			stats["fled"] += 1
		b.doing = Do.RUN
		b.want = float(what["run"]) * (0.85 + 0.15 * b.seed)
		b.until = clock + _rng.randf_range(1.5, 4.0)
		# Off the car's line first, then simply away.
		var ax := dx / maxf(d, 0.1)
		var az := dz / maxf(d, 0.1)
		if speed > 1.0:
			var side := signf(v.x * dz - v.z * dx)
			if side == 0.0:
				side = 1.0
			ax = ax * 0.5 - v.z / speed * side
			az = az * 0.5 + v.x / speed * side
		b.tx = b.x + ax * 30.0
		b.tz = b.z + az * 30.0
		if d < 14.0:
			b.speed = maxf(b.speed, minf(b.want, 5.0))
			b.yaw = rotate_toward(b.yaw, atan2(-ax, -az), 0.12)
	# The last word: nothing is ever inside the car's outline.
	if d < 9.0 and absf(player.global_position.y - b.y) < 4.0:
		var f := -player.global_transform.basis.z
		var along := dx * f.x + dz * f.z
		var beside := dx * -f.z + dz * f.x
		var hl := float(player.spec["length"]) * 0.5 + float(what["long"])
		var hw := float(player.spec["width"]) * 0.5 + float(what["long"]) * 0.8
		if absf(along) < hl and absf(beside) < hw:
			var push := (hw - absf(beside)) * (1.0 if beside >= 0.0 else -1.0)
			b.x += -f.z * push
			b.z += f.x * push
			if absf(push) > 0.6:
				b.shown = 0.0
				stats["vanished"] += 1
	return true


# --- Birds ---

func _take_off(b: Beast, ax: float, az: float) -> void:
	stats["flew"] += 1
	b.doing = Do.FLY
	b.until = clock + _rng.randf_range(12.0, 25.0)
	b.yaw = atan2(-ax, -az) + _rng.randf_range(-0.7, 0.7)
	b.want = _rng.randf_range(8.0, 11.0)
	b.speed = 4.5
	b.ty = b.y + _rng.randf_range(14.0, 34.0)
	b.tx = _rng.randf_range(-0.22, 0.22) # how it turns


func _fly(b: Beast, dt: float) -> void:
	b.speed = move_toward(b.speed, b.want, dt * 6.0)
	b.yaw += b.tx * dt
	var up := clampf((b.ty - b.y) * 0.4, -2.0, 4.6)
	b.x -= sin(b.yaw) * b.speed * dt
	b.z -= cos(b.yaw) * b.speed * dt
	b.y += up * dt
	b.pitch = lerpf(b.pitch, atan2(up, b.speed), 1.0 - exp(-3.0 * dt))
	b.fold = move_toward(b.fold, 0.0, dt * 6.0)
	# Beats hard while climbing, then glides between a few strokes.
	var glide := up < 0.5 and sin(clock * 0.9 + b.seed * 40.0) > 0.25
	b.gait = move_toward(b.gait, 0.12 if glide else 1.0, dt * 4.0)
	b.phase = fposmod(b.phase + dt * (6.5 if up > 1.0 else 4.2), 1.0)


## Now and then a few birds on the road ahead, or a flock crossing the sky.
func _send_birds(cam: Camera3D) -> void:
	var a := world.atmosphere as Node
	if a != null and (float(a.get("daylight")) < 0.25 or float(a.get("rain")) > 0.4) or not _draws.has("bird"):
		return
	var count := 0
	for b in loose:
		count += int(b.kind == "bird")
	if count > 45:
		return
	var hue := _rng.randf()
	if _rng.randf() < 0.5 and player != null and is_instance_valid(player):
		var f := -player.global_transform.basis.z
		var reach := clampf(player.linear_velocity.length() * 5.0, 90.0, 190.0)
		var x := player.global_position.x + world.origin_x + f.x * reach
		var z := player.global_position.z + world.origin_z + f.z * reach
		var s := world.gen.surface_at(x, z)
		if int(s[0]) == Surfaces.WATER or s[6] < 0.3 or s[10] >= 0.0:
			return
		for i in _rng.randi_range(3, 9):
			var b := Beast.new()
			b.kind = "bird"
			b.x = x + _rng.randfn(0.0, 1.6)
			b.z = z + _rng.randfn(0.0, 1.6)
			b.y = world.gen.surface_at(b.x, b.z)[6]
			b.ground = b.y
			b.yaw = _rng.randf() * TAU
			b.fold = 1.0
			b.seed = fposmod(hue + _rng.randf() * 0.004, 1.0)
			b.scale = _rng.randf_range(0.85, 1.05)
			b.until = clock + _rng.randf()
			loose.append(b)
		return
	# A flock, all going the same way.
	var g := _rng.randf() * TAU
	var from := cam.global_position + Vector3(cos(g), 0.0, sin(g)) * 240.0
	var way := g + PI + _rng.randf_range(-0.6, 0.6)
	var high := cam.global_position.y + _rng.randf_range(28.0, 65.0)
	var turn := _rng.randf_range(-0.04, 0.04)
	for i in _rng.randi_range(7, 20):
		var b := Beast.new()
		b.kind = "bird"
		b.doing = Do.FLY
		b.x = from.x + world.origin_x + _rng.randfn(0.0, 7.0)
		b.z = from.z + world.origin_z + _rng.randfn(0.0, 7.0)
		b.y = high + _rng.randfn(0.0, 2.0)
		b.ty = b.y
		b.yaw = atan2(-cos(way), -sin(way)) + _rng.randfn(0.0, 0.04)
		b.speed = 10.0
		b.want = _rng.randf_range(9.5, 10.8)
		b.tx = turn
		b.gait = 1.0
		b.phase = _rng.randf()
		b.seed = fposmod(hue + _rng.randf() * 0.004, 1.0)
		loose.append(b)


# --- Dogs ---

## A dog for somebody who is out walking. It trots at their left side on a lead.
func give_dog(p: Person) -> void:
	if not _draws.has("dog"):
		return
	var at := p.place()
	var b := Beast.new()
	b.kind = "dog"
	b.owner = p
	b.x = at[0]
	b.y = at[1]
	b.z = at[2]
	b.yaw = at[3]
	b.seed = _rng.randf()
	b.scale = _rng.randf_range(0.62, 1.12)
	b.doing = Do.HEEL
	b.shown = p.shown
	loose.append(b)


func _heel(b: Beast, dt: float) -> void:
	var p := b.owner
	if not p.alive():
		b.shown = 0.0
		b.owner = null
		return
	b.shown = p.shown
	var at := p.place()
	var fx := -sin(at[3])
	var fz := -cos(at[3])
	var ahead := 0.35 + 0.35 * sin(clock * 0.31 + b.seed * 40.0)
	var gx := at[0] + fx * ahead + fz * 0.52
	var gz := at[2] + fz * ahead - fx * 0.52
	var dx := gx - b.x
	var dz := gz - b.z
	var d := sqrt(dx * dx + dz * dz)
	if d > 6.0:
		b.x = gx
		b.z = gz
		d = 0.0
	b.ground = at[1]
	b.tx = gx
	b.tz = gz
	b.climb = 0.0
	b.until = clock + 1.0
	if d > 0.22:
		b.doing = Do.WALK if d < 1.6 else Do.RUN
		b.want = clampf(d * 1.7, 0.2, 7.0)
		b.speed = lerpf(b.speed, b.want, 1.0 - exp(-5.0 * dt))
	else:
		b.doing = Do.HEEL
		b.want = 0.0
		b.want_turned = 0.6 * sin(clock * 0.5 + b.seed * 9.0)


# --- Drawing ---

func _draw(ex: float, ez: float) -> void:
	var a := world.atmosphere as Node
	var rows := {}
	_rows = rows
	for cell: Vector2i in herds:
		for b: Beast in (herds[cell] as Dictionary).get("beasts", []):
			_put(rows, b, ex, ez)
	var leads: Array[Transform3D] = []
	for b in loose:
		_put(rows, b, ex, ez)
		if b.owner != null and b.owner.alive():
			var at := b.owner.place()
			var hand := world.to_local_pos(at[0], at[1], at[2]) + Basis(Vector3.UP, at[3]) * (world.people as People).crowd.sim.get_joint(b.owner.id, PeopleCrowd.HAND_LEFT)
			var neck := world.to_local_pos(b.x - sin(b.yaw) * 0.33 * b.scale, b.y + 0.58 * b.scale, b.z - cos(b.yaw) * 0.33 * b.scale)
			var l := hand.distance_to(neck)
			if l > 0.05 and l < 3.0:
				leads.append(Transform3D(Basis(Quaternion(Vector3.UP, (hand - neck) / l)) * Basis.from_scale(Vector3(1.0, l, 1.0)), (hand + neck) * 0.5))
	_leads.multimesh.instance_count = leads.size()
	for i in leads.size():
		_leads.multimesh.set_instance_transform(i, leads[i])
	for kind: String in _draws:
		var m: ShaderMaterial = _materials[kind]
		if a != null:
			m.set_shader_parameter("wet", world.wetness if float(a.get("rain")) > 0.05 else 0.0)
			m.set_shader_parameter("snow", clampf(float(a.get("snow")) * 1.5, 0.0, 1.0))
		for level in 3:
			var mm: MultiMesh = _draws[kind][level]
			var data: PackedFloat32Array = rows.get([kind, level], PackedFloat32Array())
			var n := data.size() / 20
			if n > mm.instance_count:
				mm.instance_count = n + 8
			if n > 0:
				data.resize(mm.instance_count * 20)
				mm.buffer = data
				_box(mm, data, n)
			mm.visible_instance_count = n


## The renderer leaves out a group whose box is out of view: the box lies close round the animals, wherever they are.
func _box(mm: MultiMesh, data: PackedFloat32Array, n: int) -> void:
	var tight := AABB(Vector3(data[3], data[7], data[11]), Vector3.ZERO)
	for i in range(1, n):
		tight = tight.expand(Vector3(data[i * 20 + 3], data[i * 20 + 7], data[i * 20 + 11]))
	var spare := mm.custom_aabb.size - tight.size
	if not mm.custom_aabb.encloses(tight.grow(3.5)) or maxf(spare.x, maxf(spare.y, spare.z)) > 28.0:
		mm.custom_aabb = tight.grow(7.0)


## How many animals are where the renderer would not look for them.
func outside() -> int:
	var sum := 0
	for kind: String in _draws:
		for mm: MultiMesh in _draws[kind]:
			var data: PackedFloat32Array = _rows.get([kind, _draws[kind].find(mm)], PackedFloat32Array())
			for i in (mm.visible_instance_count if not data.is_empty() else 0): # the rows after those are empty
				sum += 0 if mm.custom_aabb.has_point(Vector3(data[i * 20 + 3], data[i * 20 + 7], data[i * 20 + 11])) else 1
	return sum


func _put(rows: Dictionary, b: Beast, ex: float, ez: float) -> void:
	var dx := b.x - ex
	var dz := b.z - ez
	var d := sqrt(dx * dx + dz * dz)
	if d > SHOWN or b.shown <= 0.0:
		return
	var size := 0.35 if b.kind == "bird" or b.kind == "dog" else 1.0
	var level := 0 if d < LEVELS[0] * size else (1 if d < LEVELS[1] * size else 2)
	var key := [b.kind, level]
	if not rows.has(key):
		rows[key] = PackedFloat32Array()
	var basis := Basis.from_euler(Vector3(b.pitch, b.yaw, 0.0)).scaled(Vector3.ONE * b.scale)
	var o := world.to_local_pos(b.x, b.y, b.z)
	var fade := b.shown * clampf((SHOWN - d) / 30.0, 0.0, 1.0)
	rows[key].append_array(PackedFloat32Array([
		basis.x.x, basis.y.x, basis.z.x, o.x, basis.x.y, basis.y.y, basis.z.y, o.y, basis.x.z, basis.y.z, basis.z.z, o.z,
		b.down, b.turned, b.fold, fade, b.phase, b.gait, b.seed, 0.0]))
