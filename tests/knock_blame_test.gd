extends Node3D
## Whose doing a knock was: a taxi that is run into while it stands, or from behind, keeps its marks and pays no
## repairs; one that drives into somebody loses them.
##   godot --headless --fixed-fps 60 --path . res://tests/knock_blame_test.tscn

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(900.0, 4.0, 600.0)
	shape.shape = slab
	shape.position.y = -2.0
	body.add_child(shape)
	body.set_meta("surface", 0)
	add_child(body)
	# Name, the taxi's speed, where the other car is (ahead is minus), turned by, its speed, whether it was the taxi's doing.
	await _meet("run into from behind while it stands", 0.0, Vector3(0.0, 0.0, 6.0), 0.0, 8.0, false)
	await _meet("run into from the side while it stands", 0.0, Vector3(-4.6, 0.0, 0.0), -PI / 2.0, 7.0, false)
	await _meet("run into from behind while it drives slowly", 4.0, Vector3(0.0, 0.0, 6.0), 0.0, 13.0, false)
	await _meet("drives into a standing car", 9.0, Vector3(0.0, 0.0, -12.0), 0.0, 0.0, true)
	await _meet("drives into the back of a slower one", 13.0, Vector3(0.0, 0.0, -12.0), 0.0, 4.0, true)
	await _meet("backs into a standing car", -5.0, Vector3(0.0, 0.0, 6.0), 0.0, 0.0, true)
	print("KNOCK BLAME TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _meet(what: String, mine: float, at: Vector3, turned: float, theirs: float, my_doing: bool) -> void:
	var v := Vehicle.new()
	add_child(v)
	v.setup("taxi")
	v.apply_settings(1.0, 1.0, 1.0, true, true, false)
	v.place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 0.0)))
	for i in 90:
		await get_tree().physics_frame
	var score := DriveScore.new()
	var words: PackedStringArray = []
	score.noticed.connect(func(_w: String, text: String) -> void: words.append(text))
	score.attach(v)
	score.loaded = true
	var strengths: PackedStringArray = []
	v.impact.connect(func(s: float) -> void: strengths.append("%.1f" % s))
	var other := TrafficCar.new()
	other.setup(self, "sedan_ev", Color.WHITE, true)
	add_child(other)
	other.global_transform = Transform3D(Basis(Vector3.UP, turned), v.global_position * Vector3(1.0, 0.0, 1.0) + at + Vector3(0.0, 0.05, 0.0))
	other.state = TrafficCar.State.WRECKED # the physics has it
	other.freeze = false
	other.linear_velocity = -other.global_transform.basis.z * theirs
	other.speed = theirs
	v.linear_velocity = Vector3(0.0, 0.0, -mine)
	for i in 150:
		await get_tree().physics_frame
		if not strengths.is_empty():
			break
		other.speed = other.linear_velocity.length()
	for i in 5:
		await get_tree().physics_frame
	check(not strengths.is_empty(), "%s: they met (%s m/s)" % [what, ", ".join(strengths)])
	if my_doing:
		check(score.knocks > 0.0 and score.care < 1.0, "    it counts: %.1f, the load %d%% whole" % [score.knocks, roundi(score.care * 100.0)])
	else:
		check(score.knocks == 0.0 and score.care == 1.0, "    it does not count: %.1f, the load %d%% whole; “%s”" % [score.knocks, roundi(score.care * 100.0), ", ".join(words)])
		check(score.words().any(func(w: Array) -> bool: return w[0] == "Not a scratch"), "    and the summary says so")
	score.detach(v)
	v.queue_free()
	other.queue_free()
	for i in 3:
		await get_tree().physics_frame
