extends Node
## Free drive and the career know nothing of each other: every vehicle driven about in free drive, with a knock, fuel and
## a job for fun, and not one byte of the career's file or of its folder is different afterwards.
##   --saves=<folder>, a new and empty one

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _files(folder: String) -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(folder):
		out[f] = [FileAccess.get_md5(folder.path_join(f)), FileAccess.get_modified_time(folder.path_join(f))]
	return out


func _run() -> void:
	var folder := Args.text("saves")
	if folder == "" or not Settings.sandbox:
		print("FAILED: it needs --saves=<folder> and --quit")
		get_tree().quit(1)
		return
	Traffic.apply_preset("empty")
	var c := Career.me()
	c.money = 12345
	c.count("km", 10.0)
	c.save(true)
	var told := JSON.stringify(c._give())
	Career.let_go()
	await get_tree().create_timer(1.1, true, false, true).timeout # so that a later write would have a later time
	var before := _files(folder)
	check(before.has("career.json"), "there is a career on file")
	for id: String in VehicleSpecs.ORDER:
		var s := DriveSession.new()
		get_tree().root.add_child(s)
		s.start({"scene": "world", "vehicle": id, "seed": int(Settings.base("world/seed"))})
		(s.world as World).sync_loading = true
		var duty := s.acts.duty
		s.driver.set_autodrive(true)
		for i in 60 * 8:
			await get_tree().physics_frame
		var went := s.acts.trip_distance
		s.vehicle.impact.emit(6.0)
		var fun := false
		for t: String in duty.board:
			for o: Dictionary in duty.board[t]:
				if not fun and duty.cannot(o) == "":
					fun = duty.start(o)
		for i in 60:
			await get_tree().physics_frame
		if duty.job != null:
			duty.cancel()
		check(duty.career == null and went > 3.0, "%s: %d m driven, no career%s" % [id, int(went), ", and a job for fun" if fun else ""])
		s.acts.finish() # as when the game is left
		s.queue_free()
		for i in 4:
			await get_tree().process_frame
		if _files(folder) != before:
			check(false, "%s left something behind: %s" % [id, _files(folder)])
			before = _files(folder)
	check(JSON.stringify(Career.me()._give()) == told, "the career is what it was")
	print("APART TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)
