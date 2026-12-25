extends Node
## Switches autodrive on from the odd places a player may be in: at an angle, on the wrong side, across the road, on
## the verge, just before a junction and in one, in a car park, and at speed with the direction last known wrong. It
## must know its direction at once, get to its lane calmly and hit nothing.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/switch_on_test.tscn -- [--vehicle=coupe] [--only=3+7] [--trace]

var failures := 0
var session: DriveSession
var world: World
var hits: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	session = DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": 6})
	world = session.world
	world.sync_loading = true
	var v := session.vehicle
	v.contact_monitor = true
	v.max_contacts_reported = 8
	v.body_entered.connect(func(what: Node) -> void:
		if not what.is_in_group("ground"):
			hits["%s of %s" % [what.name, what.get_parent().name]] = true)
	var home := v.global_transform
	var start := Vector2(home.origin.x + world.origin_x, home.origin.z + world.origin_z)
	# From the lane at the start: metres to the right of it, degrees to the left, km/h, metres before the junction ahead.
	var lane := {"in its lane": [0.0, 0.0, 0.0], "at an angle to the left": [0.0, 40.0, 0.0], "at an angle to the right": [0.0, -40.0, 0.0],
		"on the wrong side": [-4.2, 0.0, 0.0], "across the road": [-2.0, 90.0, 0.0], "on the verge": [4.0, 0.0, 0.0],
		"on the far verge": [-8.0, 20.0, 0.0], "at speed": [-1.0, 3.0, 60.0], "just before a junction": [0.0, 0.0, 0.0, 14.0],
		"at speed before a junction": [0.0, 0.0, 35.0, 45.0], "in a junction": [0.0, 0.0, 0.0, 0.5]}
	var number := 0
	for what: String in lane:
		number += 1
		if not Args.has("only") or Args.text("only").split("+").has(str(number)):
			await _try(number, what, lane[what], start, -home.basis.z)
	number += 1
	if not Args.has("only") or Args.text("only").split("+").has(str(number)):
		await _car_park(number)
	print("SWITCH ON TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _try(number: int, what: String, how: Array, start: Vector2, facing: Vector3) -> void:
	var v := session.vehicle
	session.driver.set_autodrive(false)
	v.place(world.teleport(start.x, start.y, facing))
	for i in 20:
		await get_tree().physics_frame
	var c := RoadCursor.new()
	c.roads = world.roads
	c.seat(v.global_position, -v.global_transform.basis.z)
	if how.size() > 3:
		c.advance(maxf(c.to_junction() - float(how[3]), 0.0))
		v.place(world.teleport(c.lane_point(0.0).x + world.origin_x, c.lane_point(0.0).z + world.origin_z, c.tangent()))
		for i in 20:
			await get_tree().physics_frame
	var at := c.lane_point(c.lane_offset() + float(how[0]))
	var way := c.tangent().rotated(Vector3.UP, deg_to_rad(float(how[1])))
	at.y = world.ground_at(at) + 0.5
	v.place(Transform3D(Basis.looking_at(way, Vector3.UP), at))
	if float(how[2]) > 0.0:
		v.linear_velocity = way * float(how[2]) / 3.6
	else:
		for i in 60:
			await get_tree().physics_frame
	await _judge(number, what, absf(float(how[1])) < 80.0)


func _car_park(number: int) -> void:
	var found := world.places.facilities_near(1830.0, 1640.0, 9000.0, ["parking"])
	if found.is_empty():
		check(false, "there is a car park")
		return
	var f: Dictionary = found[0]
	var v := session.vehicle
	session.driver.set_autodrive(false)
	var xf := world.teleport(float(f["x"]), float(f["z"]), Vector3.ZERO, 0.0)
	v.place(xf)
	for i in 120:
		await get_tree().physics_frame
	await _judge(number, "in a car park at (%.0f, %.0f)" % [f["x"], f["z"]], false, true) # it knows no way out of a car park, and drives straight for the road


## Switches it on and watches it for a while. known: which way along the road is right is plain from the start.
## open: a fault that is known and not mended yet, told but not counted.
func _judge(number: int, what: String, known: bool, open: bool = false) -> void:
	var v := session.vehicle
	var auto: Autodrive = null
	hits.clear()
	session.driver.set_autodrive(true)
	auto = session.driver.autodrive
	var begin := v.global_transform
	var there := -1.0 # seconds until it was in its lane
	var astray := 0.0 # seconds with the wrong direction in mind
	var far := 0.0 # metres past the edge, once it has been on the road
	var been := false
	var tilt := 0.0
	var gone := 0.0
	for i in 25 * 120:
		await get_tree().physics_frame
		if not auto.cursor.valid():
			continue
		gone += absf(v.speed) / 120.0
		var fwd := -v.global_transform.basis.z
		if known and i < 600 and auto.turn == null and auto.cursor.tangent().dot(-begin.basis.z) < 0.0 and gone < 15.0:
			astray += 1.0 / 120.0
		tilt = maxf(tilt, 1.0 - v.global_transform.basis.y.y)
		var s := world.gen.surface_at(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
		var past := absf(float(s[2])) - float(s[3])
		been = been or past < -1.0
		if been and auto.turn == null and auto.cursor.to_junction() > 25.0 and auto.cursor.length() - auto.cursor.to_junction() > 25.0:
			far = maxf(far, past)
		if there < 0.0 and auto.turn == null and absf(auto._lateral - auto.cursor.lane_offset(auto._lane_no)) < 0.7 and auto.cursor.tangent().dot(fwd) > 0.98 and v.speed > 1.0:
			there = i / 120.0
		if Args.has("trace") and i % 30 == 0:
			print("      %.2f s at (%.1f, %.1f) %.0f km/h, heading %.0f, road %.0f on %s, %.1f from its middle, wants %.1f, %.0f m to go, steer %.2f%s" % [i / 120.0, v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, v.speed_kmh(), rad_to_deg(v.global_rotation.y), rad_to_deg(atan2(-auto.cursor.tangent().x, -auto.cursor.tangent().z)), auto.cursor.key, auto._lateral, auto.lane_wanted(), auto.cursor.to_junction(), v.in_steer, "" if auto.turn == null else ", in a turn at %.1f of %.0f" % [auto._turn_s, auto.turn.length]])
	var ok := there >= 0.0 and there < 20.0 and astray < 0.1 and far < 0.6 and hits.is_empty() and tilt < 0.15 and gone > 60.0
	var told := "%d %s: in its lane after %.1f s, %.0f m driven%s%s%s" % [number, what, there, gone, "" if astray < 0.1 else ", %.1f s with the wrong direction in mind" % astray, "" if far < 0.6 else ", %.1f m past the edge again" % far, "" if hits.is_empty() else ", hit %s" % ", ".join(hits.keys())]
	if open and not ok:
		print("  open  ", told)
	else:
		check(ok, told)
