extends Node
## Whoever is put back on the road never lands on top of others: cars that stand there, along or across the road, a
## lorry's trailer, and those beside the player's own trailer have to make room. Whoever is clear of it stays.
##   godot --headless --fixed-fps 30 --path . res://tests/put_back_test.tscn

var failures := 0
var session: DriveSession
var world: World
var knocks := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


## Something that stands so far to the right of a place and behind it, turned by an angle.
func _stand(id: String, at: Transform3D, right: float, back: float, turned: float) -> TrafficCar:
	var car := TrafficCar.new()
	car.setup(world.traffic, id, Color.GRAY, true)
	car.temporary = false
	world.traffic.add_child(car)
	world.traffic.cars.append(car)
	var origin := Vector3(world.origin_x, 0.0, world.origin_z)
	car.park(at * Vector3(right, 0.0, back) + origin, at.basis.rotated(Vector3.UP, turned), origin, true)
	return car


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	for vehicle: String in ["coupe", "bus", "lorry"]:
		session = DriveSession.new()
		get_tree().root.add_child(session)
		session.start({"scene": "world", "vehicle": vehicle, "seed": 20261224, "start": 0})
		world = session.world
		world.sync_loading = true
		await _wait(2.0)
		var v := session.vehicle
		var front := float(v.spec["length"]) * 0.5
		var long := front # from its middle to the last of it
		if vehicle == "lorry":
			session.add_trailer("box", 0.5)
			await _wait(1.0)
			long += 12.0
		v.impact.connect(func(_dv: float) -> void: knocks += 1)
		await _case(vehicle, "a car on the very spot", [["suv", 0.3, 0.5, 0.0]])
		await _case(vehicle, "a car across the road, its middle well to the side", [["suv", 2.9, 0.0, PI * 0.5]])
		await _case(vehicle, "a lorry's trailer across the road", [["lorry", 9.5, 0.0, -PI * 0.5]])
		await _case(vehicle, "two cars askew at the front and the back", [["pickup", 1.6, -front * 0.8, 0.7], ["hatchback", -1.6, long * 0.8, -0.7]])
		var clear := _stand("suv", world.recover(v.global_transform), 6.0, 0.0, 0.0)
		session.driver.recover()
		await get_tree().physics_frame
		check(is_instance_valid(clear) and clear in world.traffic.cars, "%s: a car that is clear of it stays" % vehicle)
		session.queue_free()
		await _wait(0.3)
	print("PUT BACK TEST PASSED" if failures == 0 else "PUT BACK TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _case(vehicle: String, what: String, others: Array) -> void:
	var v := session.vehicle
	var spot := world.recover(v.global_transform)
	var cars: Array = []
	for o: Array in others:
		cars.append(_stand(o[0], spot, o[1], o[2], o[3]))
	await get_tree().physics_frame
	knocks = 0
	session.driver.recover()
	var left := cars.filter(func(c: Variant) -> bool: return is_instance_valid(c) and c in world.traffic.cars).size()
	await _wait(1.5)
	var moved := Vector2(v.global_position.x - spot.origin.x, v.global_position.z - spot.origin.z).length()
	check(left == 0 and knocks == 0 and moved < 0.6 and v.global_basis.y.y > 0.95, "%s, %s: %d still there, %d knocks, pushed %.2f m" % [vehicle, what, left, knocks, moved])
	for c: Variant in cars:
		if is_instance_valid(c) and c in world.traffic.cars:
			world.traffic.remove(c)
	await get_tree().physics_frame
