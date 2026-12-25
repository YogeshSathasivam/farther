class_name SignPlace
extends RefCounted
## Which junctions get direction signs and how far before them those stand. Apart from RoadSigns, so that
## the plan of a town can ask without loading the whole world.

const WAITS := {"town": 42.0, "open": 100.0, "fast": 380.0} # metres before the junction


## Ordinary corners in a town have no direction signs.
static func says_something(info: Dictionary) -> bool:
	if (info.get("arms", []) as Array).size() < 3:
		return false
	return int(info["district"]) < 1 or int(info["control"]) in [2, 3]


## How far before the junction a sign stands.
static func gap_before(style: String, length: float) -> float:
	return minf(float(WAITS[style]), length * 0.55)


## The same for a street, where it stands before a bus stop or taxi rank rather than behind it. last: at the end of the
## street, not its start. side: 1 for the right-hand kerb, seen along the street. facilities: those of the street's cell.
static func town_gap(key: Vector3i, length: float, last: bool, side: int, facilities: Array) -> float:
	var gap := gap_before("town", length)
	for l: Dictionary in facilities:
		if not int(l["use"]) in [LotUse.BUS_STOP, LotUse.TAXI_RANK] or l.get("road") != key or int(l.get("side", 0)) != side:
			continue
		var far := length - float(l["along"]) if last else float(l["along"])
		var half := float(l["w"]) * 0.5 + 2.0
		if far + half > gap and far - half < gap + 24.0 and far + half < length * 0.75:
			return far + half
	return gap
