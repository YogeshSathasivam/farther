extends Node
## On moving traffic, most of it heavy: how far the road under each vehicle lies from where its shadow looks for it
## (contact_shadow.gdshader). A trailer whose tail hangs over the road or in it shows here too.
##   godot --headless --fixed-fps 60 res://tests/under_test.tscn -- --at=2
func _ready() -> void:
	_go.call_deferred()
func _go() -> void:
	Traffic.apply_preset("busy" if Traffic.PRESETS.has("busy") else "realistic")
	for k: Array in [["traffic/trucks", 0.8], ["traffic/density", 1.0]]:
		Settings.put(k[0], k[1])
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 7, "start": int(Args.number("at", 0)), "time": 11.0, "weather": "fair"})
	var world: World = session.world
	var v := session.vehicle
	session.driver.autodrive_on = true
	session.driver.autodrive.style = 1.5
	var sums := {} # kind -> [points, lost above, lost below, worst high, worst low, vehicles seen, vehicles with > 1/4 lost]
	for i in 60 * 150:
		await get_tree().physics_frame
		if i % 60 != 30: continue
		var space := world.get_world_3d().direct_space_state
		for c: TrafficCar in (world.traffic as Traffic).cars:
			if not is_instance_valid(c) or c.global_position.distance_to(v.global_position) > 110.0: continue
			var list: Array = [[String(VehicleSpecs.SPECS.find_key(c.spec)) if VehicleSpecs.SPECS.find_key(c.spec) != null else String(c.spec.get("id", "?")), c.spec, c as Node3D, VehicleSpecs.body_middle(c.spec)]]
			if c.trailer != null: list.append(["trailer", c.trailer.spec, c.trailer as Node3D, 0.0])
			for one: Array in list:
				var s: Dictionary = one[1]
				var n: Node3D = one[2]
				var kind: String = one[0] if one[0] in ["truck", "lorry", "bus", "trailer", "camper"] else "car"
				if not sums.has(kind): sums[kind] = [0, 0, 0, 0.0, 0.0, 0, 0]
				var r: Array = sums[kind]
				var lost := 0; var got := 0
				for fx: float in [-0.45, 0.0, 0.45]:
					for fz: float in [-0.48, -0.25, 0.0, 0.25, 0.48]:
						var p := Vector3(float(s["width"]) * fx, 0.0, float(one[3]) + float(s["length"]) * fz)
						var q := PhysicsRayQueryParameters3D.create(n.global_transform * (p + Vector3.UP * 0.6), n.global_transform * (p + Vector3.DOWN * 0.8), 1)
						q.hit_back_faces = false
						var hit := space.intersect_ray(q)
						if hit.is_empty() or hit["collider"] is AnimatableBody3D or hit["collider"] is RigidBody3D: continue
						var y := (n.global_transform.affine_inverse() * (hit["position"] as Vector3)).y
						got += 1
						r[0] += 1
						if y > (0.33 if kind == "trailer" else 0.08): r[1] += 1; lost += 1
						elif y < -0.23: r[2] += 1; lost += 1
						r[3] = maxf(r[3], y); r[4] = minf(r[4], y)
				if got > 0:
					r[5] += 1
					if lost * 4 > got: r[6] += 1
	var ok := sums.has("trailer") and sums.has("truck") and int(sums["trailer"][5]) > 40
	for k: String in sums:
		var r: Array = sums[k]
		print("start %d %-8s %4d looks: road too high %4.1f %%, too low %4.1f %%, %+.2f..%+.2f m, over a quarter lost in %4.1f %%" % [int(Args.number("at", 0)), k, r[5], 100.0 * r[1] / maxi(r[0], 1), 100.0 * r[2] / maxi(r[0], 1), r[4], r[3], 100.0 * r[6] / maxi(r[5], 1)])
		ok = ok and r[6] * 50 <= r[5] and r[4] > -0.4
	print("UNDER TEST PASSED" if ok else "UNDER TEST FAILED")
	get_tree().quit(0 if ok else 1)
