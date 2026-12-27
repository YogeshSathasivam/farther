class_name HeldJob
extends RefCounted
## A job in hand on file: enough of it to go on after a break, and a check that its places are still there.
## A job is always taken up at the beginning of a way, never half way through loading or parking.

const VERSION := 1
const REACH := 60.0 # metres that a place may lie beside where its road was


## Everything that is needed to go on with a job, in plain values that a file can hold. {} when it is not worth keeping.
static func pack(job: Job) -> Dictionary:
	if job == null or job.over or job.trade == "parking" or job.safe.is_empty():
		return {}
	var out := {"v": VERSION, "world": str(job.duty.link.world_seed), "vehicle": job.duty.vehicle.spec_id, "title": job.title, "line": String(job.safe["line"]),
		"offer": JSON.from_native(job.offer), "job": (job.safe["job"] as Dictionary).duplicate(true), "own": JSON.from_native(job.safe["own"]), "score": job.score.give()}
	# The time runs on, whatever is being done.
	out["job"]["time"] = job.time
	out["job"]["helped"] = job.helped
	return out


## The number of a world is too long for the numbers in a file, so it is kept as text; older files have it cut short.
static func same_world(kept: Dictionary, world_seed: int) -> bool:
	var w: Variant = kept.get("world")
	return w == str(world_seed) if w is String else (w is float or w is int) and float(w) == float(world_seed)


## The offer in it, or {} if this is not a job that can be read.
static func offer_of(kept: Dictionary) -> Dictionary:
	if int(Career._num(kept.get("v"), 0.0)) != VERSION or not kept.get("job") is Dictionary or not kept.get("score") is Dictionary:
		return {}
	var o: Variant = JSON.to_native(kept.get("offer"))
	if not o is Dictionary or not Economy.TRADES.has((o as Dictionary).get("trade", "")):
		return {}
	return o


## What a job says about itself in a list: {title, line, vehicle}, or {}.
static func about(kept: Dictionary) -> Dictionary:
	if not (kept.get("title") is String and kept.get("line") is String and kept.get("vehicle") is String):
		return {}
	return {"title": kept["title"], "line": kept["line"], "vehicle": kept["vehicle"]}


## Whether every place of an offer is where it was. Does some searching: to be called off the main thread.
static func still_there(offer: Dictionary, link: WorldLink) -> bool:
	for spot: Dictionary in spots_of(offer):
		if not _spot_there(spot, link):
			print("a job in hand: %s is no longer there" % spot.get("name", "a place"))
			return false
	for end: String in ["from", "to"]:
		if offer.has("bay_" + end) and not _bay_there(offer["bay_" + end], link):
			return false
	return true


static func spots_of(offer: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k: String in ["from", "to", "via", "stop"]:
		if offer.get(k) is Dictionary:
			out.append(offer[k])
	for k: String in ["drops", "stops", "vias"]:
		for one: Variant in offer.get(k, []):
			if one is Dictionary:
				out.append(one)
	return out


static func _spot_there(spot: Dictionary, link: WorldLink) -> bool:
	if not (spot.get("road") is Vector3i and spot.has("x") and spot.has("z") and spot.has("along")):
		return false
	var k: Vector3i = spot["road"]
	var road := link.gen.get_road(k.x, k.y, k.z)
	if not road.get("exists", false):
		return false
	var pts: PackedFloat64Array = road["points"]
	var n := pts.size() / 2
	if n < 2 or float(spot["along"]) > float(road["length"]) + 5.0:
		return false
	var left := maxf(float(spot["along"]), 0.0)
	var at := Vector2(pts[n * 2 - 2], pts[n * 2 - 1])
	for i in range(1, n):
		var a := Vector2(pts[i * 2 - 2], pts[i * 2 - 1])
		var b := Vector2(pts[i * 2], pts[i * 2 + 1])
		var long := a.distance_to(b)
		if long >= left:
			at = a.lerp(b, left / maxf(long, 0.01))
			break
		left -= long
	var beside := at.distance_to(Vector2(float(spot["x"]), float(spot["z"])))
	# A railway station lies along its line, well away from where the road crosses it.
	if beside > REACH + (120.0 if String(spot.get("kind", "")) == "station" else 60.0):
		return false
	var kind := String(spot.get("kind", ""))
	if not LotUse.KINDS.has(kind):
		return true
	return not link.places.facilities_near(float(spot["x"]), float(spot["z"]), 90.0, [kind]).is_empty()


static func _bay_there(bay: Dictionary, link: WorldLink) -> bool:
	for f: Dictionary in link.places.facilities_near(float(bay["x"]), float(bay["z"]), 90.0, ["depot"]):
		for b: Dictionary in f.get("bays", []):
			if Vector2(float(b["x"]) - float(bay["x"]), float(b["z"]) - float(bay["z"])).length() < 1.5:
				return true
	return false
