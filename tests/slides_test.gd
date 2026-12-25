extends Node
## The pictures behind the main menu: the first is there at once, every one has a small copy, and files that cannot
## be read are passed over.
##   godot --headless --path . res://tests/slides_test.tscn

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _ready() -> void:
	_run.call_deferred()


func _until(done: Callable) -> bool:
	var from := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - from < 20000:
		await get_tree().process_frame
	return done.call()


func _run() -> void:
	var s := Slides.new()
	add_child(s)
	check(s._front.texture != null and s._front.texture.get_width() >= 480 and s._front.modulate.a == 1.0, "a picture is there with the first frame, %d wide" % s._front.texture.get_width())
	check(Still.picture != null, "and something for the pages over it")
	check(s._order.size() >= 6, "%d photographs" % s._order.size())
	for path in s._order:
		check(ResourceLoader.exists(Slides.FOLDER + "small/" + path.get_file().get_basename() + ".jpg"), "%s has its small copy" % path.get_file())
	check(await _until(func() -> bool: return s.ready_to_show and not s._fading and s._front.texture is ImageTexture), "then the photograph itself takes its place")
	await _until(func() -> bool: return s._task < 0 and s._coming == "")
	var good := s._order[0]
	s._order = ["res://none_a.webp", "res://none_b.webp", good]
	s._at = 0
	s._next = []
	s._read()
	check(await _until(func() -> bool: return not s._next.is_empty()), "files that are not there are passed over")
	check(s._front.texture != null, "and the picture on show stays")
	s._order = ["res://none_a.webp"]
	s._at = 0
	s._next = []
	s._failed = 0
	s._read()
	await _until(func() -> bool: return s._task < 0 and s._coming == "")
	check(s._front.texture != null and s.ready_to_show, "with no good file at all as well")
	# The same file again and again, as after every round and every drive; and its memory comes back.
	s.queue_free()
	await get_tree().process_frame
	var times := 0
	var memory := 0.0
	for i in 8:
		var again := Slides.new()
		add_child(again)
		again._order = [good]
		if await _until(func() -> bool: return again._task < 0 and again._coming == "") and again._failed == 0:
			times += 1
		again._at = 0
		again._next = []
		again._read()
		if await _until(func() -> bool: return again._task < 0 and again._coming == "") and not again._next.is_empty():
			times += 1
		again.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		if i == 1:
			memory = OS.get_static_memory_usage() / 1048576.0
	check(times == 16, "one photograph can be read again and again: %d of 16 times" % times)
	memory = OS.get_static_memory_usage() / 1048576.0 - memory
	check(memory < 8.0, "and what was read is given back: %+.1f MB after twelve more" % memory)
	check(Slides.small("res://none.webp") != null, "there is always a small one")
	print("slides test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)
