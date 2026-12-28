class_name RoadLine
extends RefCounted
## Walks along the line a vehicle will take: its lane, the way through each junction, and the lane beyond.
## For looking out for whatever is on it.

var cursor: RoadCursor # a copy: it is moved along
var way: TurnWay # the junction it is in, or null
var s := 0.0 # metres along that
var aside := 0.0 # metres to the right of where the line would be
var lane := 0.0 # the lane on this road, metres to the right of its middle
var ways: Callable # (cursor) -> TurnWay or null
var p := Vector3.ZERO # where it is, in the scene
var t := Vector3.FORWARD # and which way it goes there
var bend := 0.0 # one over the radius of the sharpest place in the last step
var entered := false # whether the last step came into a junction


func _init(from: RoadCursor, in_way: TurnWay, at: float, lane_now: float, find: Callable) -> void:
	cursor = from.copy()
	way = in_way
	s = at
	lane = lane_now
	ways = find
	_look()


## Begins this far to the right of the line.
func start_aside(metres: float) -> void:
	aside = metres
	_look()


func _look() -> void:
	if way == null:
		p = cursor.lane_point(lane + aside)
		t = cursor.tangent()
		return
	var w := cursor.roads.world
	var d := way.direction(s)
	t = Vector3(d.x, 0.0, d.y)
	way.place(cursor, s)
	p = way.scene_point(s, w.origin_x, w.origin_z) + Vector3(-t.z, 0.0, t.x) * aside
	p.y = cursor.point().y


## Moves on. False if the roads end here for now.
func step(metres: float) -> bool:
	bend = 0.0
	entered = false
	var guard := 0
	while metres > 0.0 and guard < 12:
		guard += 1
		if way != null:
			var on := minf(metres, maxf(way.length - s, 0.0))
			var to := s + on
			while s < to:
				s = minf(s + 1.5, to)
				bend = maxf(bend, absf(way.bend(s)))
			metres -= on
			if metres > 0.0:
				way.place(cursor, way.length)
				if not cursor.valid():
					return false
				cursor.lane = way.lane_out
				lane = cursor.lane_offset(way.lane_out)
				way = null
			continue
		if not cursor.valid():
			return false
		var next: TurnWay = ways.call(cursor)
		var room := cursor.to_junction() - (next.lead if next != null else 0.0)
		var on_road := clampf(room, 0.0, metres)
		if on_road > 0.0:
			var before := cursor.tangent()
			if not cursor.advance(on_road):
				return false
			bend = maxf(bend, before.angle_to(cursor.tangent()) / maxf(on_road, 2.0))
			metres -= on_road
		if metres > 0.0:
			entered = true
			if next != null:
				way = next
				s = maxf(-room, 0.0)
			else:
				if not cursor._take_junction():
					return false
				entered = not cursor.joined # where lanes only part or come together nobody slows down
				lane = cursor.lane_offset()
	_look()
	return true
