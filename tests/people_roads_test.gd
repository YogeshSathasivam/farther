extends Node
## Nobody is on a carriageway away from a crossing: looked at in five towns, from streets all over each, while the
## player's car drives through.
##   godot --headless --fixed-fps 30 res://tests/people_roads_test.tscn -- [--verbose] [--places=6 looks at in each town] [--seconds=14] [--town=0 for one of the five] [--time=15] [--weather=fair|rain|snow] [--season=summer]

const DT := 1.0 / 30.0
const TOWNS := [[7, 0.0, 0.0], [6, 0.0, 0.0], [7, 30000.0, 9000.0], [6, -20000.0, 14000.0], [8, 8000.0, -16000.0]] # kind of start, and near where

var failed := 0
var told := {}


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok    " + what)
	else:
		failed += 1
		print("  FAIL  " + what)


func _run() -> void:
	await get_tree().process_frame
	for i in TOWNS.size():
		if int(Args.number("town", i)) == i:
			await _town(TOWNS[i])
	print("PASSED" if failed == 0 else "FAILED: %d" % failed)
	get_tree().quit(mini(failed, 1))


func _to_gate(world: World, x: float, z: float) -> float:
	var best := INF
	for c: Rails.Crossing in (world.rails as Rails).gates_near(Vector2(x, z), 60.0):
		best = minf(best, maxf(0.0, absf((x - c.x) * c.rx + (z - c.z) * c.rz) - c.reach))
	return best


func _town(town: Array) -> void:
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "hatchback", "seed": 20261224, "start": town[0], "x": town[1], "z": town[2], "time": Args.number("time", 15.0), "weather": Args.text("weather", "fair"), "season": Args.text("season", "summer")})
	var world: World = session.world
	world.atmosphere.set("dynamic_weather", false)
	var people := world.people as People
	var from := Vector2(session.vehicle.global_position.x + world.origin_x, session.vehicle.global_position.z + world.origin_z)
	var place: Dictionary = {}
	for p: Dictionary in world.places.places_near(from.x, from.y, 2500.0):
		if place.is_empty():
			place = p
	var middle := Vector2(float(place["x"]), float(place["z"]))
	var looks := 0
	var on_road := 0
	var phones := 0
	var close := 0
	var ways_out := {}
	for k in int(Args.number("places", 6)):
		var to := middle + Vector2.from_angle(k * 2.4) * float(place["radius"]) * sqrt(float(k) / 6.0) * 0.9
		session.vehicle.place(world.teleport(to.x, to.y))
		session.rig.snap()
		session.driver.autodrive_on = true
		session.driver.apply_settings()
		for i in 900:
			await get_tree().process_frame
			if i > 40 and world.is_ready():
				break
		for id: int in people.walkways.ways:
			_try_way(world, people.walkways.ways[id], ways_out)
		var jumped := {} # when each was last seen out of the way of a car
		for i in int(Args.number("seconds", 14) / DT):
			await get_tree().process_frame
			if i % 15 != 0:
				continue
			for id: int in people.folk:
				var p: Person = people.folk[id]
				var at := p.place()
				var doing := people.crowd.sim.doing(id)
				if doing >= 4:
					jumped[id] = i
				if p.shown < 0.5 or p.vehicle != null:
					continue
				looks += 1
				var off := _on_carriageway(world, at[0], at[2])
				if off < 0.35:
					continue
				var cross := _to_crossing(people.walkways, at[0], at[2])
				if cross < 3.0:
					phones += int(people.crowd.sim.get_overlay(id, 0) in [PeopleCrowd.Over.PHONE_READ, PeopleCrowd.Over.PHONE_EAR])
					continue
				if p.spot != null and (p.spot as Gatherings.Spot).use == Gatherings.Use.GATE and _to_gate(world, at[0], at[2]) < 6.0:
					continue # over the tracks, on the edge of the road: there is no other way
				if i - int(jumped.get(id, -99999)) < 3.0 / DT: # jumped clear of a car, and on the way back
					close += 1
					continue
				on_road += 1
				_tell("somebody on the road, %.1f m in, %.1f m from a crossing, busy '%s', doing %d, way %s, on crossing %d, with %s, jumped %.1f s ago, at %.1f %.1f" % [off, cross, p.busy, doing, _name(people.walkways, p.way), p.on_crossing, p.with != null, (i - int(jumped.get(id, -99999))) * DT, at[0], at[2]], "%s %d" % [p.busy, id])
	check(looks > 0, "%s: people were there to look at" % place.get("name", "?"))
	check(on_road == 0, "%s: %d of %d looks found somebody on a carriageway away from a crossing (%d more had jumped clear of a car)" % [place.get("name", "?"), on_road, looks, close])
	check(ways_out.is_empty(), "%s: %d pavements lead over a carriageway" % [place.get("name", "?"), ways_out.size()])
	check(phones == 0, "%s: %d looks found somebody crossing with a phone in the hand" % [place.get("name", "?"), phones])
	session.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _name(ways: Walkways, id: int) -> String:
	return Walkways.Kind.keys()[(ways.ways[id] as Walkways.Way).kind] if ways.ways.has(id) else "none"


func _tell(what: String, key: String) -> void:
	if not told.has(key) and told.size() < 40:
		told[key] = true
		print("    " + what)


## Metres from the kerb into the carriageway of a street; less than 0 beside it. Junctions are left to the corners.
func _on_carriageway(world: World, x: float, z: float) -> float:
	var s := world.gen.surface_at(x, z)
	if s[1] < 0.0 or s[4] > 1e5 or s[10] >= 0.0:
		return -1.0
	return s[3] - s[4]


func _to_crossing(ways: Walkways, x: float, z: float) -> float:
	var best := 1e9
	var p := Vector2(x, z)
	for id: int in ways.ways:
		var w: Walkways.Way = ways.ways[id]
		if w.kind != Walkways.Kind.CROSSING or w.mid.distance_to(p) > w.length * 0.5 + 4.0:
			continue
		for i in w.points.size() / 3 - 1:
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2(w.points[i * 3], w.points[i * 3 + 2]), Vector2(w.points[i * 3 + 3], w.points[i * 3 + 5]))))
	return best


func _try_way(world: World, w: Walkways.Way, out: Dictionary) -> void:
	if w.kind == Walkways.Kind.CROSSING or w.looked > 90:
		return
	var along := 0.0
	while along <= w.length:
		var s := Walkways.spot(w, along)
		var off := _on_carriageway(world, s[0], s[2])
		if off > 0.2 and _to_crossing((world.people as People).walkways, s[0], s[2]) > 3.0:
			if not out.has(w.id):
				_tell("a %s leads over the road, %.1f m in, at %.1f %.1f, %.0f of %.0f m, road %s" % [Walkways.Kind.keys()[w.kind], off, s[0], s[2], along, w.length, w.road], "way %d" % w.id)
			out[w.id] = true
			return
		along += 2.0
