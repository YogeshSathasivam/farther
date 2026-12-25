extends Node
## Plans the film shots behind the title at many places, with a small car and a lorry, and checks that there is
## nearly always a good one. Lists what the ideas were turned down for.
##   godot --headless --path . res://tests/film_test.tscn

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := World.new()
	world.options = {"start": 0}
	var gen := WorldGen.new()
	gen.set_seed(int(Args.number("seed", 20481)))
	var tilt := float(Atmosphere.SEASONS["summer"]["declination"])
	var sun := Atmosphere.sun_direction(Landing._sunrise(), tilt)
	var total := 0
	var found := 0
	var some := 0
	var kinds := {}
	var why := {}
	var slowest := 0
	for n in int(Args.number("places", 10)):
		var road := FilmShots.find_road(gen, sun, Landing.STARTS, 100 + n)
		if road.is_empty():
			continue
		var spot: Dictionary = road["spot"]
		var step := 21.0 * FilmShots.AHEAD / FilmShots.SAMPLES
		var line := FilmShots.road_line(gen, spot, step, FilmShots.SAMPLES * 3 + 1)
		for id: String in ["coupe", "truck"]:
			var film := FilmShots.new(null, null, null)
			film.gen = gen
			film.measure(VehicleSpecs.get_spec(id))
			film.tally = func(s: FilmShots.Shot) -> void:
				if not why.has(s.kind):
					why[s.kind] = {}
				var word := s.why if s.why != "" else "GOOD"
				why[s.kind][word] = int(why[s.kind].get(word, 0)) + 1
			var before: Array = []
			var told := ""
			# One shot after another down the road, on the title and then in the menu.
			for part in 3:
				var from := part * FilmShots.SAMPLES
				if line[0].size() <= from + FilmShots.SAMPLES:
					break
				var began := Time.get_ticks_msec()
				var where := Vector2(0.69, 0.60) if part < 2 else Vector2(0.62, 0.44)
				var best := film._think(line[0].slice(from, from + FilmShots.SAMPLES + 1), line[1].slice(from, from + FilmShots.SAMPLES + 1), PackedVector4Array(), sun, spot["x"], spot["z"], where, 1.78, n * 77 + part, "", before)
				slowest = maxi(slowest, Time.get_ticks_msec() - began)
				total += 1
				if best.is_empty():
					told += " -"
					continue
				some += 1
				found += 1 if best[0].why == "" else 0
				var kind: String = best[0].kind
				before.append(kind)
				kinds[kind] = int(kinds.get(kind, 0)) + 1
				told += " %s(%.1f%s)" % [kind, best[0].score, "" if best[0].why == "" else ", " + best[0].why]
			print("  place %d country %d %s:%s" % [n, road["kind"], id, told])
	for k: String in why:
		print("  %s: %s" % [k, why[k]])
	print("  chosen: %s; a plan takes at most %d ms, on a thread" % [kinds, slowest])
	var ok := total > 10 and found >= total * 0.75 and some >= total * 0.95 and kinds.size() >= 6
	print("film test: %d of %d places have a good shot and %d a fair one, %d kinds: %s" % [found, total, some - found, kinds.size(), "PASSED" if ok else "FAILED"])
	world.free()
	get_tree().quit(0 if ok else 1)
