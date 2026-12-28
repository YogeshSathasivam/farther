extends Node
## What the sat-nav costs on a drive through the biggest city near a start: working it out, and writing on it.
##   tools/godot_run.sh 170 --headless --fixed-fps 60 res://tests/probes/nav_cost.tscn -- --quit=300 --start=7


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://game/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(0.5).timeout
	Settings.put_base("world/start", int(Args.number("start", 7)))
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	while main.session == null or main.loading != null or main.session.vehicle == null:
		await get_tree().process_frame
	var s: DriveSession = main.session
	var from: Array = s.world.places.places_near(s.vehicle.global_position.x + s.world.origin_x, s.vehicle.global_position.z + s.world.origin_z, 15000.0)
	from.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["population"] > b["population"])
	var town: Dictionary = from[0]
	print("city %s, %d people, %s away" % [town["name"], town["population"], Activities.distance_text(town["dist"])])
	await s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, Vector3(town["x"], 0.0, town["z"])))) # and wait until all is there
	s.driver.autodrive_on = true
	await get_tree().create_timer(3.0).timeout
	var there := s.nav.nearest_node(float(town["x"]) + 9000.0, float(town["z"]))
	s.nav.go_to(there["cell"], there["name"], int(there["type"]))
	await get_tree().create_timer(3.0).timeout
	var face: NavFace = s.hud._map
	var steps := PackedFloat32Array()
	var signs := PackedFloat32Array()
	for i in int(Args.number("frames", 1500)):
		await get_tree().process_frame
		steps.append(face.spent)
		signs.append(face.drawn())
	_tell("step", steps)
	_tell("writing", signs)
	print("route %s, speed %.0f km/h, %d names" % [face.route != null, s.vehicle.speed_kmh(), face._names.items.size()])
	get_tree().quit()


func _tell(what: String, all: PackedFloat32Array) -> void:
	all.sort()
	var total := 0.0
	for v in all:
		total += v
	print("%-8s %.3f ms average, %.2f middle, %.2f at 99%%, %.2f most" % [what, total / all.size(), all[all.size() / 2], all[int(all.size() * 0.99)], all[-1]])
