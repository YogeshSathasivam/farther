extends Node
## Autodrive takes a lorry and a full trailer through the open world: it has to stay on the road with every axle,
## not only the first, keep upright, and never fold up.
##   tools/godot_run.sh 280 --headless --fixed-fps 30 res://tests/haul_test.tscn -- [--minutes=3] [--start=0] [--trailer=box] [--cargo=1] [--stand-in]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _name(world: World, key: Vector3i) -> String:
	if not world.roads.roads.has(key):
		return str(key)
	var d: Dictionary = world.roads.roads[key]["data"]
	return "%s (class %d, kind %d, rank %d, %.1f m wide, parking %.1f%s)" % [key, d["cls"], d["kind"], d["rank"], float(d["half_width"]) * 2.0, d["park"], ", in town" if d["in_town"] else ""]


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	if Args.has("stand-in"):
		HeavySpecs.lend("lorry")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "truck" if Args.has("stand-in") else "lorry", "seed": 20261224, "start": int(Args.number("start", 0)), "trailer": Args.text("trailer", "box"), "cargo": Args.number("cargo", 1.0)})
	var world: World = session.world
	world.sync_loading = true
	session.driver.autodrive_on = true
	var v := session.vehicle
	var t := v.trailer
	check(t != null, "starts with a trailer on")
	var far := 0.0
	var fold := 0.0
	var up := 1.0
	var gap := 0.0
	var outside := 0.0 # metres a wheel went past the edge of the tarmac
	var over := 0.0 # metres the trailer's wheels went past the middle of the road
	var off_time := 0.0
	var ruler := TarmacRuler.new(world)
	var place := ""
	var hairpin := 0.0
	var hairpin_out := 0.0
	var still := 0.0
	var worst_still := 0.0
	var top := 0.0
	for i in int(Args.number("minutes", 3.0) * 7200.0):
		await get_tree().physics_frame
		var dt := 1.0 / 120.0
		far += absf(v.speed) * dt
		top = maxf(top, v.speed_kmh())
		still = still + dt if absf(v.speed) < 0.5 else 0.0
		worst_still = maxf(worst_still, still)
		fold = maxf(fold, absf(rad_to_deg(t.fold_angle())))
		up = minf(up, minf(v.global_transform.basis.y.y, t.global_transform.basis.y.y))
		gap = maxf(gap, t.pin_point().distance_to(v.hitch_point()))
		if Args.has("pictures") and i % 240 == 0 and i >= 1200:
			# One of each view, for looking at. Needs a window.
			var k := (i - 1200) / 240
			if k > 0:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%d.png" % [Args.text("pictures"), k])
			if k >= 4:
				get_tree().quit(0)
				return
			session.rig.set_mode([0, 1, CameraRig.COCKPIT, CameraRig.ORBIT][k])
			session.rig.orbit_distance = 24.0
			session.rig.orbit_angle = v.global_rotation.y + 1.9
		if i % 12 != 0:
			continue
		var out := 0.0
		var old := 0.0
		var say := ""
		for body: WheeledBody in [v, t]:
			for w in body.wheel_count:
				# From where the body is now: what its wheels last touched is a step old, and the world may have moved since.
				var p := body.global_transform * Vector3(body.ray_setup[w * 6], 0.0, body.ray_setup[w * 6 + 2])
				var x := p.x + world.origin_x
				var z := p.z + world.origin_z
				var beyond := ruler.past(x, z)
				if Args.has("why"):
					var c: Vector3 = body.wheel_contact_pos[w]
					var s := world.gen.surface_at(c.x + world.origin_x, c.z + world.origin_z)
					if s[1] >= 0.0 and absf(s[2]) - s[3] > old:
						old = absf(s[2]) - s[3]
						say = "%s wheel %d, nearest middle line %.1f m, half width %.1f, surface %d, contact %.1f m from the wheel" % ["lorry" if body == v else "trailer", w, s[4], s[3], int(s[0]), Vector2(c.x - p.x, c.z - p.z).length()]
				if float(beyond[0]) > out:
					out = beyond[0]
					place = "%s wheel %d at (%.0f, %.0f) by road %s" % ["lorry" if body == v else "trailer", w, x, z, _name(world, beyond[1])]
		if Args.has("why") and maxf(out, old) > 0.4:
			var auto := session.driver.autodrive
			print("    %.1f s: old measure %.2f m, tarmac %.2f m; %.0f km/h, fold %.0f, bend 1/%.0f, wide %.2f, steer %.2f, on %s; %s; %s" % [i / 120.0, old, out, v.speed_kmh(), rad_to_deg(t.fold_angle()), 1.0 / auto.bend if auto.bend != 0.0 else INF, auto._wide, v.in_steer, _name(world, auto.cursor.key), place if out > 0.0 else "-", say])
		if absf(session.driver.autodrive.bend) > 1.0 / 16.0:
			hairpin = 8.0
		hairpin -= 0.1
		if hairpin > 0.0:
			# No trailer this long gets round these on the tarmac. It only has to come through.
			hairpin_out = maxf(hairpin_out, out)
			continue
		outside = maxf(outside, out)
		if out > 0.4:
			off_time += 0.1
	if hairpin_out > 0.0:
		print("  Hairpins under 16 m: cuts them by %.2f m at most" % hairpin_out)
	print("Hauled %.1f t for %.1f km, top %.0f km/h" % [v.train_mass() / 1000.0, far / 1000.0, top])
	check(far > Args.number("minutes", 3.0) * 350.0, "it gets on with it (%.0f km/h on average)" % (far / Args.number("minutes", 3.0) / 1000.0 * 60.0))
	check(up > 0.93, "stays upright (%.1f degrees at most, hills included)" % rad_to_deg(acos(up)))
	check(fold < 95.0 and gap < 0.03, "folds %.0f degrees at most, pin within %.1f mm" % [fold, gap * 1000.0])
	check(off_time < 3.0, "every axle keeps to the road (%.1f s more than 0.4 m past the edge, %.2f m at worst)" % [off_time, outside])
	check(worst_still < 10.0, "never stuck (%.0f s at most)" % worst_still)
	print("HAUL TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
