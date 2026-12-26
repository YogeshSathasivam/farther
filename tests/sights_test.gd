extends Node
## The small places beside the road: always the same ones, in reasonable numbers, level,
## off the roads and dry; and a car that stops by one gets a page in the album.
##   godot --headless --path . res://tests/sights_test.tscn

const REACH := 8

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _all(g: WorldGen, backwards: bool) -> Dictionary:
	var cells: Array = []
	for cj in range(-REACH, REACH):
		for ci in range(-REACH, REACH):
			cells.append(Vector2i(ci, cj))
	if backwards:
		cells.reverse()
	var out := {}
	for c: Vector2i in cells:
		for n: int in g.get_cell(c.x, c.y)["roads"]:
			for s: Dictionary in g.get_spots(c.x, c.y, n):
				out[int(s["salt"])] = s
	return out


func _run() -> void:
	var kinds := {}
	for sd: int in [7, 42]:
		var g := WorldGen.new()
		g.seed = sd
		var found := _all(g, false)
		var again := WorldGen.new()
		again.seed = sd
		check(_same(found, _all(again, true)), "world %d: the same places whichever way they are asked for" % sd)
		var uneven := 0
		var wet := 0
		var on_road := 0
		for id: int in found:
			var s: Dictionary = found[id]
			kinds[int(s["kind"])] = int(kinds.get(int(s["kind"]), 0)) + 1
			for q: Vector2 in [Vector2.ZERO, Vector2(-0.8, -0.8), Vector2(0.8, -0.8), Vector2(0.8, 0.8), Vector2(-0.8, 0.8)]:
				var u := q.x * float(s["half_u"])
				var v := q.y * float(s["half_v"])
				var x := float(s["x"]) + float(s["ux"]) * u + float(s["vx"]) * v
				var z := float(s["z"]) + float(s["uz"]) * u + float(s["vz"]) * v
				# The edge along the road goes up and down with it.
				var beside := g.surface_at(x, z)
				if absf(g.height(x, z) - float(s["y"])) > 0.6 and beside[4] > beside[3] + 7.5:
					uneven += 1
					if uneven <= 8:
						print("  %s at %.0f, %.0f is %.1f m off at one corner, from the road %.1f" % [Sights.KINDS[int(s["kind"])], x, z, g.height(x, z) - float(s["y"]), g.surface_at(x, z)[4] - g.surface_at(x, z)[3]])
				wet += int(not is_nan(g.water_level_at(x, z)))
				var f := g.surface_at(x, z)
				on_road += int(f[1] >= 0.0 and f[4] < f[3])
		var area := pow(REACH * 2 * 3.0, 2)
		print("world %d: %d places in %.0f square km" % [sd, found.size(), area])
		check(found.size() > 30, "world %d: enough of them (%d)" % [sd, found.size()])
		check(uneven <= found.size() * 5 / 50, "world %d: level ground under them (%d corners of %d off)" % [sd, uneven, found.size() * 5])
		check(wet == 0 and on_road == 0, "world %d: none in water (%d) or on a road (%d)" % [sd, wet, on_road])
	for k: int in Sights.KINDS:
		print("  %s: %d" % [Sights.KINDS[k], kinds.get(k, 0)])
	check(kinds.size() >= 7, "nearly every kind turns up (%d of %d)" % [kinds.size(), Sights.KINDS.size()])
	await _visit()
	print("SIGHTS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for id: int in a:
		if not b.has(id) or not is_equal_approx(float(a[id]["x"]), float(b[id]["x"])) or not is_equal_approx(float(a[id]["y"]), float(b[id]["y"])):
			return false
	return true


func _visit() -> void:
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": 7, "start": 0})
	var world: World = session.world
	world.sync_loading = true
	var acts: Activities = session.acts
	acts.set_physics_process(false)
	var g := world.gen
	var s: Dictionary = {}
	for c in 40:
		var cell := Vector2i(c % 7 - 3, c / 7 - 3)
		for n: int in g.get_cell(cell.x, cell.y)["roads"]:
			for one: Dictionary in g.get_spots(cell.x, cell.y, n):
				s = one
		if not s.is_empty():
			break
	check(not s.is_empty(), "a place near the middle of the world")
	if s.is_empty():
		return
	var gate := Vector2(float(s["x"]) + float(s["vx"]) * float(s["road_v"]), float(s["z"]) + float(s["vz"]) * float(s["road_v"]))
	session.vehicle.place(world.teleport(gate.x, gate.y, Vector3(float(s["ux"]), 0.0, float(s["uz"]))))
	world.settle()
	(world.sights as Sights).refresh()
	var near: Array = (world.sights as Sights).near(float(s["x"]), float(s["z"]))
	check(not near.is_empty() and float(near[0]["dist"]) < 1.0, "the world knows the place")
	check((world.sights as Sights).stands(int(s["salt"])), "and it is built")
	var before := acts.album.pages().size()
	acts.album.look(float(s["x"]), float(s["z"]))
	acts.album.look(float(s["x"]), float(s["z"]))
	check(acts.album.pages().size() == before + 1, "one new page in the album, not two")
	var page: Dictionary = acts.album.pages()[0]
	print("  the page: ", page)
	check(String(page["name"]) != "" and int(page["kind"]) == int(s["kind"]), "it has a name and says what it is")
	if DisplayServer.get_name() != "headless":
		# A picture of an earlier way of taking them is taken again, once; the player's own is left alone.
		var id := String(page["id"])
		var old := acts.album_page(id)
		for own: bool in [false, true]:
			old["take"] = 1
			old["own"] = own
			old["photo"] = "before"
			acts.album_write(id, old)
			acts.album._again.clear()
			acts.album.look(float(s["x"]), float(s["z"]))
			for i in 900:
				await get_tree().process_frame
				if String(acts.album_page(id)["photo"]) != "before":
					break
			var now := acts.album_page(id)
			if own:
				check(String(now["photo"]) == "before", "the player's own picture is left alone")
			else:
				check(String(now["photo"]) != "before" and int(now["take"]) == Album.TAKE, "an old picture is taken again at the next visit")
				check(acts.album.picture(now) != null, "and it can be shown")
		old["own"] = false
		acts.album_write(id, old)
	var img := Image.create(64, 36, false, Image.FORMAT_RGB8)
	check(acts.album.offer(img, float(s["x"]) + 50.0, float(s["z"])) == String(page["name"]), "a picture taken there goes on the page")
	check(acts.album.offer(img, float(s["x"]) + 5000.0, float(s["z"])) == "", "one taken far away does not")
