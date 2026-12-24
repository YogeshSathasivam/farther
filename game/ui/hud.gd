class_name Hud
extends Control
## Driving display: speed, gear, revs, driving aids, the small map, directions,
## the clock and whatever activity is going on.

var vehicle: Vehicle
var driver: PlayerDriver
var world: Node3D
var nav: Navigator
var acts: Activities
var show_inputs := false
var show_fps := false
var info_lines: PackedStringArray = []
var hidden_for_photo := false

var _message := ""
var _message_time := 0.0
var _font: Font
var _smooth_rpm := 0.0
var _calm := 0.0
var _fade := 1.0
var _last_speed := 0.0
var _last_gear := ""
var _map_range := 280.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	show_inputs = Settings.v("ui/input_display")


func say(text: String, seconds: float = 3.5) -> void:
	_message = text
	_message_time = seconds
	_calm = 0.0


func _process(dt: float) -> void:
	_message_time = maxf(0.0, _message_time - dt)
	if vehicle != null and is_instance_valid(vehicle):
		_smooth_rpm = lerpf(_smooth_rpm, vehicle.rpm, clampf(dt * 14.0, 0.0, 1.0))
		# Calm: steady speed, same gear, nothing to report.
		var speed := vehicle.speed
		var gear := driver.gear_label() if driver != null else ""
		var busy := absf(speed - _last_speed) > 1.2 or gear != _last_gear or _message_time > 0.0 or absf(speed) < 2.0
		busy = busy or vehicle.out[Vehicle.O_ABS] > 0.5 or vehicle.out[Vehicle.O_TC] > 0.5 or vehicle.out[Vehicle.O_ESC] > 0.5
		busy = busy or (acts != null and acts.current != "") or (nav != null and nav.has_route and nav.turn_dist < 400.0)
		_last_speed = lerpf(_last_speed, speed, clampf(dt * 2.0, 0.0, 1.0))
		_last_gear = gear
		_calm = 0.0 if busy else _calm + dt
		var want := 0.22 if (Settings.v("ui/hud_auto_hide") and _calm > 6.0) else 1.0
		_fade = move_toward(_fade, want, dt * (0.5 if want < _fade else 4.0))
		_map_range = lerpf(_map_range, 240.0 + absf(speed) * 5.0, clampf(dt * 1.5, 0.0, 1.0))
	queue_redraw()


func _text(pos: Vector2, text: String, size: int, colour: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(_font, pos + Vector2(1, 1), text, align, width, size, Color(0, 0, 0, 0.55 * colour.a))
	draw_string(_font, pos, text, align, width, size, colour)


func _warn() -> Color:
	return Color(1.0, 0.85, 0.25) if Settings.v("ui/colour_safe") else Color(1.0, 0.75, 0.2)


func _alert() -> Color:
	return Color(0.35, 0.65, 1.0) if Settings.v("ui/colour_safe") else Color(1.0, 0.2, 0.15)


func _draw() -> void:
	if hidden_for_photo:
		return
	var s := size
	var scale_f := clampf(s.y / 900.0, 0.7, 2.0) * float(Settings.v("ui/text_scale"))
	var route_on: bool = nav != null and (nav.has_route or nav.planning) and Settings.v("ui/route_hints")
	if _message_time > 0.0:
		var a := clampf(_message_time, 0.0, 1.0)
		var w := _font.get_string_size(_message, HORIZONTAL_ALIGNMENT_LEFT, -1, int(22 * scale_f)).x
		var rect := Rect2(Vector2((s.x - w) * 0.5 - 18, (124 if route_on else 60) * scale_f), Vector2(w + 36, 40 * scale_f))
		draw_rect(rect, Color(0.04, 0.05, 0.06, 0.72 * a))
		_text(Vector2(rect.position.x + 18, rect.position.y + 28 * scale_f), _message, int(22 * scale_f), Color(1, 1, 1, a))
	if show_fps:
		_text(Vector2(16, 26), "%d fps" % Engine.get_frames_per_second(), 16, Color(1, 1, 1, 0.85))
	for i in info_lines.size():
		_text(Vector2(16, 50 + i * 20), info_lines[i], 15, Color(1, 1, 1, 0.85))
	if vehicle == null or not is_instance_valid(vehicle) or not Settings.v("ui/hud"):
		return
	var fade := _fade

	if route_on:
		_draw_route(s, scale_f)
	_draw_status(s, scale_f, fade)
	if Settings.v("ui/minimap") and world is World:
		_draw_minimap(s, scale_f, maxf(fade, 0.45))

	# Speed and gear, bottom right.
	var origin := Vector2(s.x - 300 * scale_f, s.y - 150 * scale_f)
	var mph: bool = Settings.v("drive/units") == "mph"
	var speed := vehicle.speed_kmh() * (0.621371 if mph else 1.0)
	_text(origin + Vector2(0, 70 * scale_f), "%d" % int(round(speed)), int(84 * scale_f), Color(1, 1, 1, fade), HORIZONTAL_ALIGNMENT_RIGHT, 190 * scale_f)
	_text(origin + Vector2(198 * scale_f, 70 * scale_f), "mph" if mph else "km/h", int(18 * scale_f), Color(1, 1, 1, 0.7 * fade))
	var gear := driver.gear_label() if driver != null else str(vehicle.gear)
	_text(origin + Vector2(198 * scale_f, 40 * scale_f), gear, int(34 * scale_f), Color(1.0, 0.82, 0.3, fade))

	# Speed limit, as the sign at the roadside shows it.
	if Settings.v("ui/speed_limit") and nav != null and nav.on_road and nav.cursor.valid():
		var limit := nav.cursor.speed_limit()
		var shown := int(round(limit * 0.621371 / 5.0)) * 5 if mph else int(round(limit / 10.0)) * 10
		var c := origin + Vector2(-58 * scale_f, 34 * scale_f)
		var over := vehicle.speed_kmh() > limit * 1.1 + 3.0
		var rr := 27.0 * scale_f
		draw_circle(c, rr, Color(0.96, 0.96, 0.96, fade))
		draw_arc(c, rr - 2.5 * scale_f, 0.0, TAU, 40, Color(0.85, 0.1, 0.1, fade), 5.0 * scale_f, true)
		draw_string(_font, c + Vector2(-rr, 8 * scale_f), str(shown), HORIZONTAL_ALIGNMENT_CENTER, rr * 2.0, int(22 * scale_f), Color(0.05, 0.05, 0.05, fade))
		if over:
			# Over the limit: a ring round the sign, not just a colour change.
			draw_arc(c, rr + 5.0 * scale_f, 0.0, TAU, 40, Color(_warn(), fade), 3.0 * scale_f, true)

	# Rev bar.
	var redline: float = vehicle.spec["redline_rpm"]
	var bar := Rect2(origin + Vector2(0, 86 * scale_f), Vector2(270 * scale_f, 9 * scale_f))
	draw_rect(bar, Color(0, 0, 0, 0.45 * fade))
	var frac := clampf(_smooth_rpm / redline, 0.0, 1.0)
	var colour := Color(0.95, 0.95, 0.95)
	if frac > 0.93:
		colour = _alert()
	elif frac > 0.82:
		colour = _warn()
	colour.a = fade
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), colour)
	draw_rect(Rect2(bar.position + Vector2(bar.size.x * 0.93, -2), Vector2(2, bar.size.y + 4)), Color(1, 1, 1, 0.9 * fade))
	if not vehicle.spec.get("electric", false):
		_text(bar.position + Vector2(0, 28 * scale_f), "%d rpm" % (int(_smooth_rpm / 50.0) * 50), int(14 * scale_f), Color(1, 1, 1, 0.6 * fade))

	# Lamps for the driving aids.
	var lamps := [["ABS", vehicle.out[Vehicle.O_ABS] > 0.5], ["TC", vehicle.out[Vehicle.O_TC] > 0.5], ["ESC", vehicle.out[Vehicle.O_ESC] > 0.5]]
	if driver != null and driver.low_range:
		lamps.append(["LOW", true])
	if driver != null and driver.autodrive_on:
		lamps.append([{"full": "AUTO", "cruise": "CRUISE", "lane": "LANE"}.get(driver.auto_mode(), "AUTO"), true])
	var x := bar.position.x + 110 * scale_f
	for lamp: Array in lamps:
		var on: bool = lamp[1]
		_text(Vector2(x, bar.position.y + 28 * scale_f), lamp[0], int(14 * scale_f), Color(_warn(), 1.0) if on else Color(1, 1, 1, 0.22 * fade))
		x += 44 * scale_f

	# Input and force display.
	if show_inputs:
		var lift := (250.0 * scale_f) if Settings.v("ui/minimap") else 0.0
		var base := Vector2(24, s.y - 130 * scale_f - lift)
		var names := ["Throttle", "Brake", "Clutch"]
		var values := [vehicle.in_throttle, vehicle.in_brake, vehicle.in_clutch]
		var safe: bool = Settings.v("ui/colour_safe")
		var colours := [Color(0.35, 0.65, 1.0) if safe else Color(0.3, 0.9, 0.4), Color(1.0, 0.6, 0.1) if safe else Color(0.95, 0.3, 0.25), Color(0.8, 0.8, 0.85) if safe else Color(0.4, 0.6, 1.0)]
		for i in 3:
			var r := Rect2(base + Vector2(i * 26 * scale_f, 0), Vector2(18 * scale_f, 80 * scale_f))
			draw_rect(r, Color(0, 0, 0, 0.45))
			var h: float = r.size.y * values[i]
			draw_rect(Rect2(r.position + Vector2(0, r.size.y - h), Vector2(r.size.x, h)), colours[i])
			_text(r.position + Vector2(0, r.size.y + 16 * scale_f), names[i].substr(0, 1), int(13 * scale_f), Color(1, 1, 1, 0.6))
		var sr := Rect2(base + Vector2(90 * scale_f, 30 * scale_f), Vector2(180 * scale_f, 10 * scale_f))
		draw_rect(sr, Color(0, 0, 0, 0.45))
		draw_rect(Rect2(sr.position + Vector2(sr.size.x * (0.5 + vehicle.in_steer * 0.5) - 3, -3), Vector2(6, sr.size.y + 6)), Color.WHITE)
		_text(sr.position + Vector2(0, -8 * scale_f), "Steering", int(13 * scale_f), Color(1, 1, 1, 0.6))
		if driver != null and Controls.has_wheel():
			var fr := Rect2(base + Vector2(90 * scale_f, 66 * scale_f), Vector2(180 * scale_f, 10 * scale_f))
			draw_rect(fr, Color(0, 0, 0, 0.45))
			var f := driver.ffb.force
			var clipping := driver.ffb.clipping > 0.3
			draw_rect(Rect2(fr.position + Vector2(fr.size.x * 0.5, 0), Vector2(fr.size.x * 0.5 * f, fr.size.y)).abs(), _alert() if clipping else _warn())
			_text(fr.position + Vector2(0, -8 * scale_f), "Wheel force" + ("  at its limit" if clipping else ""), int(13 * scale_f), Color(1, 1, 1, 0.6))
		_text(base + Vector2(0, -14 * scale_f), Controls.level_name(), int(13 * scale_f), Color(1, 1, 1, 0.6))


## Clock, weather and place at the top left; the activity at the top right.
func _draw_status(s: Vector2, scale_f: float, fade: float) -> void:
	if Settings.v("ui/clock") and world != null and "atmosphere" in world and world.atmosphere != null:
		var atmos: Node = world.atmosphere
		var temp := float(atmos.temperature)
		var temp_text := "%d°F" % int(round(temp * 1.8 + 32.0)) if Settings.v("drive/units") == "mph" else "%d°C" % int(round(temp))
		var line := "%s   %s   %s" % [atmos.clock(), atmos.describe(), temp_text]
		if world.has_method("describe"):
			line += "   " + world.describe(vehicle.global_position)
		_text(Vector2(18 * scale_f, (30 + (22 if show_fps else 0) + info_lines.size() * 20) * scale_f), line, int(16 * scale_f), Color(1, 1, 1, 0.8 * fade))
	if acts != null:
		var lines := acts.status_lines()
		for i in lines.size():
			var big := i == 0
			_text(Vector2(s.x - 520 * scale_f, (40 + i * 30) * scale_f), lines[i], int((24 if big else 18) * scale_f), Color(1, 1, 1, 0.95) if big else Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, 500 * scale_f)


## Directions for the route: an arrow, how far to the junction, what to do there, how far to go.
func _draw_route(s: Vector2, scale_f: float) -> void:
	var text := "Working out the way…"
	var sub := ""
	var way := 0
	if nav.has_route:
		text = nav.turn
		way = nav.turn_way
		if nav.turn_dist > 15.0 and way != 3:
			text = "%s   %s" % [Activities.distance_text(nav.turn_dist), nav.turn]
		sub = "%s to %s" % [Activities.distance_text(nav.remaining), nav.dest_name]
	var w := maxf(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(24 * scale_f)).x, _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, int(15 * scale_f)).x)
	var rect := Rect2(Vector2((s.x - w) * 0.5 - 70 * scale_f, 18 * scale_f), Vector2(w + 96 * scale_f, 76 * scale_f))
	draw_rect(rect, Color(0.04, 0.05, 0.06, 0.74))
	draw_rect(Rect2(rect.position, Vector2(5 * scale_f, rect.size.y)), UiKit.ACCENT)
	var c := rect.position + Vector2(38 * scale_f, 38 * scale_f)
	var u := 15.0 * scale_f
	var white := Color.WHITE
	if nav.has_route:
		match way:
			-1, 1:
				var f := float(way)
				draw_polyline(PackedVector2Array([c + Vector2(-f * u * 0.5, u), c + Vector2(-f * u * 0.5, -u * 0.3), c + Vector2(f * u * 0.6, -u * 0.3)]), white, 4.0 * scale_f, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(f * u * 1.2, -u * 0.3), c + Vector2(f * u * 0.45, -u * 0.95), c + Vector2(f * u * 0.45, u * 0.35)]), white)
			2:
				draw_circle(c, u * 0.9, white)
				draw_circle(c, u * 0.45, Color(0.04, 0.05, 0.06))
			3:
				draw_arc(c + Vector2(0, -u * 0.2), u * 0.6, PI, TAU, 16, white, 4.0 * scale_f, true)
				draw_line(c + Vector2(u * 0.6, -u * 0.2), c + Vector2(u * 0.6, u), white, 4.0 * scale_f, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-u * 0.6, u * 0.75), c + Vector2(-u * 1.2, -u * 0.05), c + Vector2(0, -u * 0.05)]), white)
			_:
				draw_line(c + Vector2(0, u), c + Vector2(0, -u * 0.4), white, 4.0 * scale_f, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -u * 1.2), c + Vector2(-u * 0.7, -u * 0.3), c + Vector2(u * 0.7, -u * 0.3)]), white)
	_text(rect.position + Vector2(74 * scale_f, 34 * scale_f), text, int(24 * scale_f), white)
	_text(rect.position + Vector2(74 * scale_f, 60 * scale_f), sub, int(15 * scale_f), Color(1, 1, 1, 0.7))


func _map_point(wx: float, wz: float, px: float, pz: float, right: Vector2, fwd: Vector2, k: float) -> Vector2:
	var rel := Vector2(wx - px, wz - pz)
	return Vector2(rel.dot(right), -rel.dot(fwd)) * k


## A round map that turns with the car: roads, the route, places, other vehicles.
func _draw_minimap(s: Vector2, scale_f: float, fade: float) -> void:
	var w: World = world
	var r := 108.0 * scale_f
	var centre := Vector2(26 * scale_f + r, s.y - 26 * scale_f - r)
	draw_circle(centre, r + 3.0, Color(0, 0, 0, 0.35 * fade))
	draw_circle(centre, r, Color(0.09, 0.11, 0.1, 0.9 * fade))
	var xf := vehicle.global_transform
	var fwd := Vector2(-xf.basis.z.x, -xf.basis.z.z)
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector2(0, -1)
	var right := Vector2(-fwd.y, fwd.x)
	var px := xf.origin.x + w.origin_x
	var pz := xf.origin.z + w.origin_z
	var k := r / _map_range
	var reach := _map_range + 110.0
	var on_route := {}
	if nav != null and nav.has_route:
		for l: Dictionary in nav.route:
			on_route[l["key"]] = true
	var zone_key := Vector3i(0, 0, -1)
	var zone_span: Array = []
	if acts != null and nav != null and nav.on_road:
		zone_span = acts.zone_of(nav.cursor.key)
		zone_key = nav.cursor.key
	var line := PackedVector2Array()
	for key: Vector3i in w.roads.roads:
		var rec: Dictionary = w.roads.roads[key]
		var mids: PackedFloat64Array = rec["mids"]
		var d: Dictionary = rec["data"]
		var pts: PackedFloat64Array = d["points"]
		var n: int = rec["n"]
		var cls := int(d["cls"])
		var col := Color(0.95, 0.95, 0.92, 0.9 * fade) if cls < 2 else Color(0.75, 0.66, 0.5, 0.85 * fade)
		var width := (3.2 if cls == 0 else (2.4 if cls == 1 else 1.8)) * scale_f
		if on_route.has(key):
			col = Color(UiKit.ACCENT, fade)
			width = 4.5 * scale_f
		for sec in mids.size() / 2:
			if absf(mids[sec * 2] - px) > reach or absf(mids[sec * 2 + 1] - pz) > reach:
				continue
			line.clear()
			var i0 := sec * RoadStreamer.SECTION
			var i1 := mini(i0 + RoadStreamer.SECTION, n - 1)
			for i in range(i0, i1 + 1, 2):
				var p := _map_point(pts[i * 2], pts[i * 2 + 1], px, pz, right, fwd, k)
				line.append(centre + (p if p.length() <= r else p.normalized() * r))
			if (i1 - i0) % 2 == 1:
				var p := _map_point(pts[i1 * 2], pts[i1 * 2 + 1], px, pz, right, fwd, k)
				line.append(centre + (p if p.length() <= r else p.normalized() * r))
			if line.size() >= 2:
				draw_polyline(line, col, width, true)
			if key == zone_key and not zone_span.is_empty() and i1 >= int(zone_span[0]) and i0 <= int(zone_span[1]):
				line.clear()
				for j in range(maxi(i0, int(zone_span[0])), mini(i1, int(zone_span[1])) + 1, 2):
					var p := _map_point(pts[j * 2], pts[j * 2 + 1], px, pz, right, fwd, k)
					if p.length() <= r:
						line.append(centre + p)
				if line.size() >= 2:
					draw_polyline(line, Color(0.8, 0.45, 1.0, fade), 4.0 * scale_f, true)
	# Places.
	for cell: Vector2i in w.roads.nodes:
		var node: Dictionary = w.roads.nodes[cell]
		if not node.get("exists", false) or not Navigator.is_place(int(node["type"])):
			continue
		var p := _map_point(float(node["x"]), float(node["z"]), px, pz, right, fwd, k)
		if p.length() < r - 8.0:
			draw_circle(centre + p, (3.0 + int(node["type"])) * scale_f, Color(1, 1, 1, 0.9 * fade))
			_text(centre + p + Vector2(8 * scale_f, 4 * scale_f), PlaceNames.name_for(int(w.gen.get_seed()), cell), int(12 * scale_f), Color(1, 1, 1, 0.85 * fade))
	# Other vehicles.
	if w.traffic != null:
		for car: Node3D in w.traffic.cars:
			var p := _map_point(car.global_position.x, car.global_position.z, xf.origin.x, xf.origin.z, right, fwd, k)
			if p.length() < r - 3.0:
				draw_circle(centre + p, 2.4 * scale_f, Color(0.55, 0.8, 1.0, 0.9 * fade))
	# Where the route ends: on the map, or on its rim in that direction.
	if nav != null and nav.has_route:
		var p := _map_point(nav.dest_x, nav.dest_z, px, pz, right, fwd, k)
		if p.length() > r - 6.0:
			p = p.normalized() * (r - 6.0)
		draw_circle(centre + p, 6.5 * scale_f, Color(UiKit.ACCENT, fade))
		draw_circle(centre + p, 3.0 * scale_f, Color(0.1, 0.1, 0.1, fade))
	# North, and the car.
	var north := Vector2(Vector2(0, -1).dot(right), -Vector2(0, -1).dot(fwd)) * (r - 11.0 * scale_f)
	_text(centre + north + Vector2(-5 * scale_f, 5 * scale_f), "N", int(13 * scale_f), Color(1, 1, 1, 0.8 * fade))
	draw_colored_polygon(PackedVector2Array([centre + Vector2(0, -9) * scale_f, centre + Vector2(6, 7) * scale_f, centre + Vector2(0, 3.5) * scale_f, centre + Vector2(-6, 7) * scale_f]), Color(1, 1, 1, maxf(fade, 0.8)))
	draw_arc(centre, r, 0.0, TAU, 64, Color(1, 1, 1, 0.25 * fade), 1.5 * scale_f, true)
