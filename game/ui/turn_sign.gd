class_name TurnSign
extends RefCounted
## Draws what to do at a junction as an arrow in the shape of the junction itself: the way in from
## below, the way out at its real angle, the other roads thin beside it, and roundabouts as rings.

const STRAIGHT := {"way": 0, "out": 0.0}


## sign comes from NavRoute: {way, out, arms, ring, side, exit}. way: -1 left, 1 right, 0 on, 2 arrive, 3 turn round.
static func draw(ci: CanvasItem, at: Vector2, size: float, sign: Dictionary, colour: Color, faint: Color) -> void:
	match int(sign.get("way", 0)):
		2:
			UiIcons.draw(ci, "pin", at, size * 0.86, colour)
			return
		3:
			_line(ci, at, size, _u_turn(float(sign.get("side", 1.0))), [], colour, faint)
			return
	var out := float(sign.get("out", 0.0))
	var arms: PackedFloat32Array = sign.get("arms", PackedFloat32Array())
	var path := PackedVector2Array()
	var others: Array[PackedVector2Array] = []
	var to := Vector2(sin(out), -cos(out))
	if bool(sign.get("ring", false)):
		var r := 0.19
		var side := float(sign.get("side", 1.0))
		path.append(Vector2(0.0, 0.52))
		var from := PI # angles clockwise from straight up
		var turn := -fposmod(PI - out, TAU) if side > 0.0 else fposmod(PI + out, TAU)
		if absf(turn) < 0.2:
			turn = -TAU * signf(side)
		var n := maxi(int(absf(turn) / 0.18), 2)
		for i in n + 1:
			var a := from + turn * i / n
			path.append(Vector2(sin(a), -cos(a)) * r)
		path.append(to * 0.5)
		var ring := PackedVector2Array()
		for i in 33:
			ring.append(Vector2(sin(i * TAU / 32.0), -cos(i * TAU / 32.0)) * r)
		others.append(ring)
		for a in arms:
			var d := Vector2(sin(a), -cos(a))
			others.append(PackedVector2Array([d * r, d * 0.36]))
	else:
		# Round the corner rather than breaking it, more gently the smaller the turn.
		var soft := 0.17
		path.append(Vector2(0.0, 0.52))
		var a := Vector2(0.0, soft)
		var b := to * soft
		for i in 9:
			var t := i / 8.0
			path.append(a * (1.0 - t) * (1.0 - t) + b * t * t)
		path.append(to * 0.5)
		for arm in arms:
			if absf(angle_difference(arm, out)) > 0.3 and absf(angle_difference(arm, PI)) > 0.3:
				others.append(PackedVector2Array([Vector2.ZERO, Vector2(sin(arm), -cos(arm)) * 0.36]))
	_line(ci, at, size, path, others, colour, faint)
	if bool(sign.get("ring", false)) and int(sign.get("exit", 0)) > 0:
		var middle := at + _middle(path, others) * size
		UiKit.write_mid(ci, "bold", middle.x - size * 0.2, middle.y, str(int(sign["exit"])), maxi(int(size * 0.2), 8), colour, HORIZONTAL_ALIGNMENT_CENTER, size * 0.4)


static func _u_turn(side: float) -> PackedVector2Array:
	var p := PackedVector2Array([Vector2(0.17 * side, 0.5), Vector2(0.17 * side, -0.12)])
	for i in range(1, 12):
		var a := PI * i / 11.0
		p.append(Vector2(cos(a) * 0.17 * side, -0.12 - sin(a) * 0.2))
	p.append(Vector2(-0.17 * side, 0.32))
	return p


## What has to be added so that the arrow stands in the middle.
static func _middle(path: PackedVector2Array, others: Array[PackedVector2Array] = []) -> Vector2:
	var box := Rect2(path[0], Vector2.ZERO)
	for p in path:
		box = box.expand(p)
	for o in others:
		for p in o:
			box = box.expand(p)
	return -box.get_center()


static func _line(ci: CanvasItem, at: Vector2, size: float, path: PackedVector2Array, others: Array[PackedVector2Array], colour: Color, faint: Color) -> void:
	var shift := at + _middle(path, others) * size
	for o: PackedVector2Array in others:
		ci.draw_polyline(_moved(o, shift, size), faint, size * 0.1, true)
	var line := _moved(path, shift, size)
	var tip := line[line.size() - 1]
	var way := (tip - line[line.size() - 2]).normalized()
	var across := way.orthogonal()
	var w := size * 0.135
	line[line.size() - 1] = tip - way * size * 0.18
	ci.draw_polyline(line, colour, w, true)
	ci.draw_circle(line[0], w * 0.5, colour, true, -1.0, true)
	var head := PackedVector2Array([tip + way * size * 0.05, tip - way * size * 0.22 + across * size * 0.2, tip - way * size * 0.22 - across * size * 0.2])
	ci.draw_colored_polygon(head, colour)
	head.append(head[0])
	ci.draw_polyline(head, colour, 1.0, true)


static func _moved(p: PackedVector2Array, by: Vector2, size: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in p:
		out.append(by + q * size)
	return out
