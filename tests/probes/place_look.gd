extends Node
## Takes pictures of places in the world from beside and above, without anybody driving.
##   tools/godot_run.sh 170 --resolution 1280x720 res://tests/probes/place_look.tscn -- --at=5097,-2494;2774,-2769 [--off=45,30,45]
##   gives tests/output/place_<n>.png


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": int(Args.number("seed", 20261224)), "start": 1, "time": 13.0, "weather": "fair"})
	var world: World = session.world
	world.sync_loading = true
	if session.hud != null:
		session.hud.visible = false
	var eye := Camera3D.new()
	eye.far = 3000.0
	add_child(eye)
	var o := Args.text("off", "45,30,45").split(",")
	var n := 0
	for place in Args.text("at").split(";"):
		var p := place.split(",")
		var x := p[0].to_float()
		var z := p[1].to_float()
		session.vehicle.place(world.teleport(x, z, Vector3.FORWARD))
		session.vehicle.freeze = true
		for i in 240:
			await get_tree().process_frame
		var at := Vector3(x - world.origin_x, 0.0, z - world.origin_z)
		at.y = world.ground_at(at + Vector3.UP * 50.0)
		eye.global_position = at + Vector3(o[0].to_float(), o[1].to_float(), o[2].to_float())
		eye.look_at(at)
		eye.make_current()
		for i in 6:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://tests/output/place_%d.png" % n)
		n += 1
	get_tree().quit()
