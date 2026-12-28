class_name Fades
extends RefCounted
## Keeps things from popping. Two uses: far() for things that stop being drawn at a distance, which
## then thin out over the last stretch, and arrive() for things finished within sight, which then fade in.
## For shaders of one's own that hand over between two versions, see game/shaders/fade.gdshaderinc.

## Off until a drive is on the screen: behind the loading screen things may simply be there.
static var watched := false


## Draws node only up to end metres, thinning out over the last room metres (an eighth when not given).
static func far(node: GeometryInstance3D, end: float, room: float = -1.0) -> void:
	node.visibility_range_end = end
	node.visibility_range_end_margin = room if room >= 0.0 else end * 0.125
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## Fades in everything under node, which has just been added to the scene.
static func arrive(node: Node, seconds: float = 0.8) -> void:
	if not watched or not node.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var parts: Array[GeometryInstance3D] = []
	if node is GeometryInstance3D:
		parts.append(node)
	for c: Node in node.find_children("*", "GeometryInstance3D", true, false):
		parts.append(c as GeometryInstance3D)
	if parts.is_empty():
		return
	var set_all := func(v: float) -> void:
		for p: GeometryInstance3D in parts:
			if is_instance_valid(p):
				p.transparency = v
	set_all.call(1.0)
	node.create_tween().tween_method(set_all, 1.0, 0.0, seconds)
