class_name Instruments
extends Node
## The live picture behind the steering wheel and on the centre screen. Drawn a few dozen times a
## second at most, and only while the camera is inside.

var visual: VehicleVisual
var gauges: Face
var centre: Face
var night := false
## Set by the drive: what the centre screen says.
var info := {"clock": "12:00", "outside": 18, "road": "", "limit": 0.0, "next": "", "heading": 0.0}
var _views: Array[SubViewport] = []
var _wait := 0.0
var _since := 0.0
var nav_face: NavFace # the sat-nav on the centre screen, once the drive has one to show


func setup(v: VehicleVisual) -> void:
	visual = v
	gauges = Face.new()
	gauges.kind = String((v.spec.get("look", {}) as Dictionary).get("gauges", "dials"))
	centre = Face.new()
	centre.kind = "centre"
	_screen(v.cluster, gauges)
	_screen(v.screen, centre)


func _screen(mesh: MeshInstance3D, face: Face) -> void:
	face.owner_node = self
	if mesh == null:
		return
	var box := mesh.get_aabb().size
	var wide := maxf(box.x, 0.05)
	var tall := maxf(Vector2(box.y, box.z).length(), 0.02)
	var view := SubViewport.new()
	view.size = Vector2i(1024, int(1024.0 * tall / wide)) if wide > tall else Vector2i(int(1024.0 * wide / tall), 1024)
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.msaa_2d = Viewport.MSAA_4X
	add_child(view)
	face.size = view.size
	view.add_child(face)
	_views.append(view)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.004, 0.004, 0.005)
	m.roughness = 0.25
	m.metallic_specular = 0.12 # coated against glare
	m.emission_enabled = true
	m.emission = Color.WHITE
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission_texture = view.get_texture()
	m.emission_energy_multiplier = 0.9
	m.set_meta("face", true)
	mesh.set_surface_override_material(0, m)
	face.screen_material = m


## Puts the drive's sat-nav on the centre screen, if there is one.
func navigate(world: World, nav: Navigator, acts: Activities) -> void:
	if nav_face != null or visual.screen == null:
		return
	nav_face = NavFace.new()
	nav_face.corner = 0.0
	nav_face.show_clock = true
	nav_face.u = minf(centre.size.x / 370.0, centre.size.y / 250.0)
	nav_face.size = centre.size
	centre.get_parent().add_child(nav_face)
	centre.hide()
	nav_face.setup(world, nav, acts)
	nav_face.arrange()


## Whether the driver can read the centre screen from where the camera is. Some dashboards hide it.
func in_sight(cam: Camera3D) -> bool:
	if nav_face == null or cam == null:
		return false
	var box := visual.screen.get_aabb()
	var room := cam.get_viewport().get_visible_rect()
	var seen := Rect2()
	for i in 8:
		var p := visual.screen.global_transform * box.get_endpoint(i)
		if cam.is_position_behind(p):
			return false
		var at := cam.unproject_position(p)
		seen = Rect2(at, Vector2.ZERO) if i == 0 else seen.expand(at)
	return room.grow(-4.0).encloses(seen) and seen.size.x > room.size.x * 0.1


func _process(dt: float) -> void:
	_since += dt
	_wait -= dt
	if _wait > 0.0 or visual == null:
		return
	var cam := get_viewport().get_camera_3d()
	var near := cam != null and cam.global_position.distance_to(visual.global_position) < 2.2
	_wait = 0.033 if near else 0.5
	for f: Face in [gauges, centre]:
		if f.screen_material != null:
			f.screen_material.emission_energy_multiplier = (0.35 if night else 1.1) if f == gauges or nav_face == null else 0.5
		f.queue_redraw()
	if nav_face != null and near:
		nav_face.vehicle = visual.vehicle
		nav_face.step(_since)
	_since = 0.0
	for v in _views:
		v.render_target_update_mode = SubViewport.UPDATE_ONCE


## One drawn screen.
class Face extends Control:
	var owner_node: Instruments
	var kind := "dials"
	var screen_material: StandardMaterial3D
	var _font: Font
	var car: Vehicle # null in the garage, where the needles rest
	const INK := Color(0.93, 0.95, 0.97)
	const DIM := Color(0.42, 0.45, 0.49)
	const RED := Color(1.0, 0.13, 0.06)
	const TEAL := Color(0.18, 0.78, 0.86)
	const AMBER := Color(1.0, 0.6, 0.08)
	const GREEN := Color(0.2, 0.95, 0.35)
	const FULL_BLUE := Color(0.2, 0.45, 1.0)

	func _ready() -> void:
		_font = ThemeDB.fallback_font

	func words(at: Vector2, text: String, px: float, c: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
		var x := at.x - (w * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else (w if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0))
		draw_string(_font, Vector2(x, at.y + px * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px), c)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.004, 0.005, 0.007))
		var v := owner_node.visual
		if v == null:
			return
		car = v.vehicle
		match kind:
			"centre": _centre(v)
			"digital": _digital(v)
			"electric": _electric(v)
			"truck", "dials", "classic": _dials(v)
			"vintage": _vintage(v)
			"heavy": _heavy(v)
		if kind != "centre":
			_tell_tales(v)

	func _kmh() -> float:
		return car.speed_kmh() if car != null else 0.0

	func _rpm(v: VehicleVisual) -> float:
		return car.rpm if car != null else float(v.spec.get("idle_rpm", 0.0))

	func _ind() -> int:
		return car.indicator if car != null else 0

	func _g() -> int:
		return car.gear if car != null else 0

	func _in(what: String) -> float:
		return float(car.get(what)) if car != null else 0.0

	func _mph() -> bool:
		return Settings.v("drive/units") == "mph"

	func _speed(v: VehicleVisual) -> float:
		return _kmh() * (0.621371 if _mph() else 1.0)

	## A limit in the driver's own units, rounded as a road sign would be.
	func _sign(kmh: float) -> int:
		return int(round(kmh * 0.621371 / 5.0)) * 5 if _mph() else int(round(kmh / 10.0)) * 10

	func _unit() -> String:
		return "mph" if _mph() else "km/h"

	func _gear(v: VehicleVisual) -> String:
		if v.spec.get("electric", false):
			return "R" if _g() < 0 else "D"
		if car != null and car.gear_name != "":
			return car.gear_name
		return "R" if _g() < 0 else ("N" if _g() == 0 else str(_g()))

	func _dial(c: Vector2, r: float, value: float, most: float, step: float, labels: int, red: float, unit: String, scale_by := 1.0) -> void:
		var a0 := deg_to_rad(138.0)
		var sweep := deg_to_rad(264.0)
		draw_arc(c, r, 0.0, TAU, 96, Color(0.10, 0.11, 0.13), r * 0.03, true)
		draw_arc(c, r * 0.985, a0, a0 + sweep, 96, Color(0.2, 0.22, 0.25), 2.0, true)
		if red < most:
			draw_arc(c, r * 0.94, a0 + sweep * red / most, a0 + sweep, 24, RED, r * 0.045, true)
		var n := int(round(most / step))
		for i in n + 1:
			var a := a0 + sweep * i / n
			var d := Vector2(cos(a), sin(a))
			var big := i % labels == 0
			var hot := i * step >= red - 0.001
			draw_line(c + d * r * (0.84 if big else 0.89), c + d * r * 0.965, RED if hot else (INK if big else DIM), r * (0.018 if big else 0.009), true)
			if big:
				words(c + d * r * 0.70, str(int(i * step * scale_by)), r * 0.135, RED if hot else INK)
		words(c + Vector2(0, r * 0.36), unit, r * 0.085, DIM)
		var q := a0 + sweep * clampf(value / most, 0.0, 1.02)
		var dir := Vector2(cos(q), sin(q))
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([c - dir * r * 0.16 + side * r * 0.022, c + dir * r * 0.86 + side * r * 0.006, c + dir * r * 0.86 - side * r * 0.006, c - dir * r * 0.16 - side * r * 0.022]), Color(1.0, 0.22, 0.05))
		draw_circle(c, r * 0.10, Color(0.05, 0.052, 0.058), true, -1.0, true)
		draw_arc(c, r * 0.10, 0.0, TAU, 32, Color(0.25, 0.27, 0.3), 2.0, true)

	func _dials(v: VehicleVisual) -> void:
		var h := size.y
		var r := minf(h * 0.47, size.x * 0.235)
		var redline := float(v.spec["redline_rpm"])
		var top := ceilf(redline * 1.12 / 1000.0)
		_dial(Vector2(size.x * 0.25, h * 0.5), r, _rpm(v) / 1000.0, top, 0.5 if top > 5.0 else 0.25, 2 if top > 5.0 else 2, redline / 1000.0, "x1000 r/min")
		var most := float(v.spec.get("dial_kmh", 260.0))
		if _mph():
			most = ceilf(most * 0.621371 / 20.0) * 20.0
		_dial(Vector2(size.x * 0.75, h * 0.5), r, _speed(v), most, 10.0, 2 if most <= 240.0 else 4, 1e9, _unit())
		var mid := size.x * 0.5
		words(Vector2(mid, h * 0.42), _gear(v), h * 0.30, INK)
		words(Vector2(mid, h * 0.66), str(int(_speed(v))), h * 0.15, INK)
		words(Vector2(mid, h * 0.77), _unit(), h * 0.065, DIM)

	## One round clock with a cream face, and two small ones let into it, as in a small car of the sixties.
	func _vintage(v: VehicleVisual) -> void:
		var h := size.y
		var c := Vector2(size.x * 0.5, h * 0.5)
		var r := h * 0.485
		var paper := Color(0.80, 0.76, 0.64)
		var ink := Color(0.05, 0.045, 0.04)
		draw_circle(c, r, Color(0.62, 0.62, 0.60), true, -1.0, true)
		draw_circle(c, r * 0.955, paper, true, -1.0, true)
		draw_circle(c, r * 0.60, paper.darkened(0.10), true, -1.0, true)
		var most := float(v.spec.get("dial_kmh", 160.0))
		if _mph():
			most = ceilf(most * 0.621371 / 10.0) * 10.0
		var a0 := deg_to_rad(145.0)
		var sweep := deg_to_rad(250.0)
		for i in int(most / 5.0) + 1:
			var a := a0 + sweep * i * 5.0 / most
			var d := Vector2(cos(a), sin(a))
			var big := i % 4 == 0
			draw_line(c + d * r * (0.84 if big else 0.88), c + d * r * 0.93, ink, r * (0.022 if big else 0.010), true)
			if big:
				words(c + d * r * 0.72, str(i * 5), r * 0.145, ink)
		words(c + Vector2(0, -r * 0.34), _unit(), r * 0.10, ink)
		words(c + Vector2(0, -r * 0.20), String(v.spec.get("make", "")), r * 0.09, Color(0.45, 0.10, 0.06))
		# Fuel on the left and warmth on the right, on one little scale below.
		var fuel := clampf(_in("fuel") if car != null and car.get("fuel") != null else 0.7, 0.0, 1.0)
		for k in 2:
			var at := c + Vector2((k * 2 - 1) * r * 0.27, r * 0.36)
			var value: float = [fuel, 0.5][k]
			draw_arc(at, r * 0.17, PI * 1.15, PI * 1.85, 20, ink, r * 0.014, true)
			words(at + Vector2(0, r * 0.10), ["FUEL", "TEMP"][k], r * 0.062, ink)
			var q := lerpf(PI * 1.18, PI * 1.82, value)
			draw_line(at, at + Vector2(cos(q), sin(q)) * r * 0.16, Color(0.6, 0.08, 0.03), r * 0.018, true)
		if _g() < 0 or _g() == 0:
			words(c + Vector2(0, r * 0.62), _gear(v), r * 0.13, ink)
		var way := a0 + sweep * clampf(_speed(v) / most, 0.0, 1.03)
		var dir := Vector2(cos(way), sin(way))
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([c - dir * r * 0.18 + side * r * 0.025, c + dir * r * 0.86, c - dir * r * 0.18 - side * r * 0.025]), Color(0.62, 0.05, 0.02))
		draw_circle(c, r * 0.075, Color(0.45, 0.45, 0.44), true, -1.0, true)

	## Lorry and bus: engine speed with the thrifty band in green, road speed, and between them the gear,
	## the air for the brakes, the fuel, and a warning while a door is open.
	func _heavy(v: VehicleVisual) -> void:
		var w := size.x
		var h := size.y
		var r := minf(h * 0.47, w * 0.235)
		var redline := float(v.spec["redline_rpm"])
		var top := ceilf(redline * 1.12 / 500.0) * 0.5
		var left := Vector2(w * 0.25, h * 0.5)
		_dial(left, r, _rpm(v) / 1000.0, top, 0.1, 5, redline / 1000.0, "x100 r/min", 10.0)
		var a0 := deg_to_rad(138.0)
		var sweep := deg_to_rad(264.0)
		draw_arc(left, r * 0.94, a0 + sweep * 0.9 / top, a0 + sweep * 1.4 / top, 24, GREEN.darkened(0.25), r * 0.045, true)
		var most := float(v.spec.get("dial_kmh", 120.0))
		if _mph():
			most = ceilf(most * 0.621371 / 10.0) * 10.0
		_dial(Vector2(w * 0.75, h * 0.5), r, _speed(v), most, 5.0, 4, 1e9, _unit())
		var mid := w * 0.5
		words(Vector2(mid, h * 0.36), _gear(v), h * 0.26, INK)
		words(Vector2(mid, h * 0.55), "%d %s" % [int(_speed(v)), _unit()], h * 0.085, INK)
		var fuel := clampf(_in("fuel") if car != null and car.get("fuel") != null else 0.7, 0.0, 1.0)
		var air := clampf(_in("air_pressure") if car != null and car.get("air_pressure") != null else 0.92, 0.0, 1.0)
		words(Vector2(mid - w * 0.062, h * 0.665), "AIR", h * 0.05, DIM, HORIZONTAL_ALIGNMENT_LEFT)
		_bar(Rect2(mid - w * 0.022, h * 0.652, w * 0.085, h * 0.026), air, TEAL if air > 0.55 else RED)
		words(Vector2(mid - w * 0.062, h * 0.735), "FUEL", h * 0.05, DIM, HORIZONTAL_ALIGNMENT_LEFT)
		_bar(Rect2(mid - w * 0.022, h * 0.722, w * 0.085, h * 0.026), fuel, TEAL if fuel > 0.12 else AMBER)
		if v.doors.any_open():
			words(Vector2(mid, h * 0.83), "DOOR OPEN", h * 0.062, RED)

	func _digital(v: VehicleVisual) -> void:
		var w := size.x
		var h := size.y
		var redline := float(v.spec["redline_rpm"])
		var share := clampf(_rpm(v) / redline, 0.0, 1.05)
		# A band of light right across the top that fills with engine speed.
		var bars := 56
		for i in bars:
			var t := float(i) / bars
			var x := w * (0.04 + 0.92 * t)
			var tall := h * (0.13 + 0.10 * absf(t - 0.5) * 2.0)
			var c := RED if t > 0.86 else (AMBER if t > 0.72 else TEAL)
			draw_rect(Rect2(x, h * 0.10, w * 0.92 / bars * 0.72, tall), c if t < share else Color(c, 0.13))
		for k in range(0, int(redline / 1000.0) + 1):
			words(Vector2(w * (0.04 + 0.92 * k * 1000.0 / redline), h * 0.42), str(k), h * 0.075, RED if k * 1000.0 > redline * 0.86 else DIM)
		words(Vector2(w * 0.5, h * 0.62), _gear(v), h * 0.40, RED if share > 0.95 else INK)
		words(Vector2(w * 0.22, h * 0.64), str(int(_speed(v))), h * 0.27, INK)
		words(Vector2(w * 0.22, h * 0.83), _unit(), h * 0.075, DIM)
		words(Vector2(w * 0.80, h * 0.56), "%d r/min" % (int(_rpm(v) / 10.0) * 10), h * 0.085, INK)
		_bar(Rect2(w * 0.70, h * 0.68, w * 0.20, h * 0.035), _in("in_throttle"), GREEN)
		_bar(Rect2(w * 0.70, h * 0.76, w * 0.20, h * 0.035), _in("in_brake"), RED)

	func _electric(v: VehicleVisual) -> void:
		var w := size.x
		var h := size.y
		words(Vector2(w * 0.5, h * 0.42), str(int(_speed(v))), h * 0.46, INK)
		words(Vector2(w * 0.5, h * 0.70), _unit(), h * 0.09, DIM)
		words(Vector2(w * 0.12, h * 0.42), _gear(v), h * 0.26, TEAL)
		# Power used to the right, returned to the battery to the left.
		var y := h * 0.86
		draw_rect(Rect2(w * 0.2, y, w * 0.6, h * 0.03), Color(0.1, 0.11, 0.13))
		var p := _in("in_throttle") if _in("in_throttle") > 0.02 else -clampf(_kmh() / 3.6 / 25.0, 0.0, 0.6)
		var c := w * 0.4
		draw_rect(Rect2(c, y, w * 0.4 * p, h * 0.03) if p > 0.0 else Rect2(c + w * 0.2 * p, y, -w * 0.2 * p, h * 0.03), TEAL if p > 0.0 else GREEN)
		draw_line(Vector2(c, y - 4), Vector2(c, y + h * 0.04), INK, 3.0)
		words(Vector2(w * 0.88, h * 0.38), "84%", h * 0.13, INK)
		words(Vector2(w * 0.88, h * 0.53), "412 km", h * 0.09, DIM)

	func _bar(r: Rect2, share: float, c: Color) -> void:
		draw_rect(r, Color(0.1, 0.11, 0.13))
		draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(share, 0.0, 1.0), r.size.y)), c)

	func _tell_tales(v: VehicleVisual) -> void:
		var w := size.x
		var h := size.y
		var k := h * 0.045
		if v._blink_on:
			for s: float in [-1.0, 1.0]:
				if _ind() == int(s) or _ind() == 2:
					var c := Vector2(w * 0.5 + s * w * 0.085, h * 0.12)
					draw_colored_polygon(PackedVector2Array([c + Vector2(s * k * 1.5, 0), c + Vector2(0, -k * 1.2), c + Vector2(0, -k * 0.5), c + Vector2(-s * k * 1.4, -k * 0.5), c + Vector2(-s * k * 1.4, k * 0.5), c + Vector2(0, k * 0.5), c + Vector2(0, k * 1.2)]), GREEN)
		var x := w * 0.5 - k * 2.6
		var y := h * 0.92
		if v.lights_on:
			draw_circle(Vector2(x, y), k * 0.5, FULL_BLUE if v.full_beam else GREEN, true, -1.0, true)
		if _in("in_handbrake") > 0.1:
			words(Vector2(x + k * 2.6, y), "P", k * 1.8, RED)
		if car != null and car.out[Vehicle.O_ABS] > 0.5:
			words(Vector2(x + k * 5.2, y), "ABS", k * 1.4, AMBER)

	func _centre(_v: VehicleVisual) -> void:
		var w := size.x
		var h := size.y
		var info: Dictionary = owner_node.info
		var tall := h > w
		draw_rect(Rect2(0, 0, w, h * 0.12 if not tall else h * 0.06), Color(0.02, 0.024, 0.03))
		var bar := h * 0.06 if not tall else h * 0.03
		words(Vector2(w * 0.06, bar), String(info["clock"]), bar * 1.1, INK, HORIZONTAL_ALIGNMENT_LEFT)
		words(Vector2(w * 0.94, bar), ("%d°F" % roundi(float(info["outside"]) * 1.8 + 32.0)) if _mph() else "%d°C" % int(info["outside"]), bar * 1.1, INK, HORIZONTAL_ALIGNMENT_RIGHT)
		# Without a sat-nav, as in the garage: a compass.
		var c := Vector2(w * (0.36 if not tall else 0.5), h * (0.60 if not tall else 0.42))
		var r := minf(w, h) * 0.36
		draw_circle(c, r, Color(0.018, 0.03, 0.036), true, -1.0, true)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.12), c + Vector2(r * 0.085, r * 0.10), c + Vector2(0, r * 0.05), c + Vector2(-r * 0.085, r * 0.10)]), INK)
		var n := Vector2(sin(-float(info["heading"])), -cos(float(info["heading"])))
		words(c + n * r * 0.88, "N", r * 0.15, RED)
		var side := Vector2(w * 0.80, h * 0.34) if not tall else Vector2(w * 0.5, h * 0.78)
		if int(info["limit"]) > 0:
			var q := r * 0.36
			draw_circle(side, q, Color(0.9, 0.9, 0.9), true, -1.0, true)
			draw_arc(side, q * 0.88, 0.0, TAU, 48, Color(0.85, 0.03, 0.03), q * 0.22, true)
			words(side, str(_sign(float(info["limit"]))), q * 0.85, Color(0.02, 0.02, 0.02))
		words(side + Vector2(0, r * 0.75), String(info["road"]).left(18), r * 0.16, INK)
		words(side + Vector2(0, r * 1.02), String(info["next"]).left(20), r * 0.13, DIM)
