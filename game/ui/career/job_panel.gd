class_name JobPanel
extends Control
## What the driving display shows of work: a request with its fare, what the button does now, how a
## vehicle stands against its bay, filling up, and how the last job went. At the foot of the picture and
## to the right, never over the road ahead.

var duty: Duty
var _u := 1.0
var _foot := Control.new()
var _card := Control.new()
var _bay := Control.new()
var _foot_state := ""
var _foot_age := 0.0
var _card_age := 0.0
var _card_on := false
var _gone := 0.0
var _last_result := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for pair: Array in [[_foot, _draw_foot], [_card, _draw_card], [_bay, _draw_bay]]:
		var c: Control = pair[0]
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.draw.connect(pair[1])
		add_child(c)
	resized.connect(_lay_out)
	Settings.changed.connect(func(key: String) -> void:
		if key == "ui/text_scale":
			_lay_out())
	_lay_out()


func _lay_out() -> void:
	_u = 0.3 + 0.7 * float(Settings.v("ui/text_scale"))
	var side := maxf(36.0, (size.x - 2300.0) * 0.5)
	_foot.position = Vector2(size.x * 0.5, size.y - 36.0)
	_card.position = Vector2(size.x - side, size.y * 0.2)
	_bay.position = Vector2(size.x * 0.5, size.y - 128.0 * _u)
	for c: Control in [_foot, _card, _bay]:
		c.queue_redraw()


func _process(dt: float) -> void:
	var hud: Hud = duty.session.hud if duty != null and duty.session != null else null
	visible = hud != null and hud.visible and not hud.hidden_for_photo and bool(Settings.v("ui/hud"))
	if not visible or duty.vehicle == null:
		return
	# The foot: a request, or the button.
	var words := duty.button_words()
	var state := "%s|%s|%s|%s" % [duty.asking.get("id", ""), words[0], words[1], duty.filling]
	if state != _foot_state:
		if (duty.asking.is_empty()) != (not _foot_state.begins_with("|") and _foot_state != "") or not duty.asking.is_empty():
			_foot_age = 0.0
		_foot_state = state
		_foot.queue_redraw()
	_foot_age += dt
	if _foot_age < 0.5 or not duty.asking.is_empty() or duty.filling:
		_foot.queue_redraw()
	# How the last job went.
	var on := not duty.result.is_empty()
	if on:
		if _last_result != duty.result:
			_card_age = 0.0
			_last_result = duty.result
		_gone = 0.0
	else:
		_gone += dt
	_card_age += dt
	_card_on = on or (_gone < 0.4 and not _last_result.is_empty())
	if _card_on and (_card_age < 2.6 or not on):
		_card.queue_redraw()
	elif not _card_on and not _last_result.is_empty():
		_last_result = {}
		_card.queue_redraw()
	_bay.visible = not duty.docking.is_empty() and float(duty.docking["far"]) < 40.0 and duty.result.is_empty()
	if _bay.visible:
		_bay.queue_redraw()


# --- Requests, and the button ---

func _plate(c: Control, r: Rect2, a: float = 1.0) -> void:
	c.draw_rect(r, Color(UiKit.INK, 0.84 * a))


## The button on the control in use, with a ring that closes while it is held.
func _button(c: Control, x: float, y: float, words: String, held: bool, a: float) -> float:
	var s := 26.0 * _u
	var w := UiNav.draw_glyph(c, x, y, glyph(), s, Color(UiKit.TEXT, a))
	if held:
		c.draw_rect(Rect2(x, y + s * 0.72, w, 3.0 * _u), Color(UiKit.ACCENT_HI, a))
		var share := clampf(duty._held / Duty.HOLD, 0.0, 1.0) if duty._was_held and not duty._spent else 0.0
		c.draw_rect(Rect2(x, y + s * 0.72, w * share, 3.0 * _u), Color(UiKit.GOOD, a))
	var text := ("Hold: " if held else "") + words
	UiKit.write_mid(c, "strong", x + w + 9.0 * _u, y, text, int(17.0 * _u), Color(UiKit.TEXT, a))
	return w + 9.0 * _u + UiKit.text_width("strong", text, int(17.0 * _u))


## In the middle, unless the words beside the round map reach that far.
func _make_room(half: float) -> void:
	var middle := size.x * 0.5
	var hud: Hud = duty.session.hud if duty.session != null else null
	_foot.position.x = clampf(hud.words_end() + 14.0 * _u + half, middle, middle + 120.0 * _u) if hud != null else middle


static func glyph() -> String:
	if UiNav.device == "pad":
		return "key:←"
	if UiNav.device == "wheel":
		return "key:×"
	return "key:" + Controls.key_text("use").get_slice(" or ", 0)


func _button_width(words: String, held: bool) -> float:
	return UiNav.glyph_width(glyph(), 26.0 * _u) + 9.0 * _u + UiKit.text_width("strong", ("Hold: " if held else "") + words, int(17.0 * _u))


func _draw_foot() -> void:
	if duty == null or duty.vehicle == null:
		return
	var open := 1.0 - pow(1.0 - clampf(_foot_age / 0.3, 0.0, 1.0), 3.0)
	if not duty.asking.is_empty():
		_draw_request(open)
		return
	if duty.filling:
		_draw_filling()
		return
	var words := duty.button_words()
	var list: Array = []
	if words[0] != "":
		list.append([words[0], false])
	if words[1] != "":
		list.append([words[1], true])
	if list.is_empty():
		return
	var w := 0.0
	for one: Array in list:
		w += _button_width(one[0], one[1]) + 34.0 * _u
	w -= 34.0 * _u
	_make_room(w * 0.5 + 20.0 * _u)
	var h := 46.0 * _u
	_plate(_foot, Rect2(-w * 0.5 - 20.0 * _u, -h, w + 40.0 * _u, h), open)
	var x := -w * 0.5
	for one: Array in list:
		x += _button(_foot, x, -h * 0.5, one[0], one[1], open) + 34.0 * _u


func _draw_request(open: float) -> void:
	var o := duty.asking
	var w := 540.0 * _u # beside the clock
	var says := String(o.get("says", ""))
	var h := (150.0 if says != "" else 126.0) * _u
	var y := -h * open
	_plate(_foot, Rect2(-w * 0.5, y, w, h), open)
	_foot.draw_rect(Rect2(-w * 0.5, y, 4.0 * _u, h), Color(UiKit.ACCENT, open))
	UiIcons.draw(_foot, String(o["icon"]), Vector2(-w * 0.5 + 40.0 * _u, y + 36.0 * _u), 38.0 * _u, Color(UiKit.ACCENT_HI, open))
	var x := -w * 0.5 + 76.0 * _u
	var pay := Economy.money(float(o["pay"])) if duty.career != null else Activities.distance_text(float(o["km"]) * 1000.0)
	var pw := UiKit.text_width("num", pay, int(28.0 * _u))
	var room := w - 76.0 * _u - pw - 36.0 * _u
	var head := ("TODAY'S SPECIAL   " if o.get("special", false) else "") + String(o["title"]).to_upper()
	if String(o.get("sub", "")) != "":
		head += "   " + String(o["sub"])
	UiKit.write_mid(_foot, "bold", x, y + 21.0 * _u, head, int(14.0 * _u), Color(UiKit.ACCENT_HI, open), HORIZONTAL_ALIGNMENT_LEFT, room)
	UiKit.write_mid(_foot, "strong", x, y + 46.0 * _u, String(o["line"]), int(18.0 * _u), Color(UiKit.TEXT, open), HORIZONTAL_ALIGNMENT_LEFT, room)
	UiKit.write_mid(_foot, "num", w * 0.5 - pw - 18.0 * _u, y + 30.0 * _u, pay, int(28.0 * _u), Color(UiKit.TEXT, open))
	var far := String(o["far"]) if o.has("far") else "%s away, %s to drive" % [Activities.distance_text(float(o["away"])), Activities.distance_text(float(o["km"]) * 1000.0)]
	UiKit.write_mid(_foot, "body", x, y + 68.0 * _u, far, int(14.0 * _u), Color(UiKit.DIM, open))
	if says != "":
		UiKit.write_mid(_foot, "body", x, y + 91.0 * _u, says, int(14.0 * _u), Color(UiKit.TEXT, open * 0.85), HORIZONTAL_ALIGNMENT_LEFT, w - 94.0 * _u)
	var bx := x
	bx += _button(_foot, bx, y + h - 28.0 * _u, String(o.get("yes", "Take it")), false, open) + 28.0 * _u
	_button(_foot, bx, y + h - 28.0 * _u, String(o.get("no", "No, thanks")), true, open)
	var left := clampf(duty.asking_left / Duty.ASK_TIME, 0.0, 1.0)
	_foot.draw_rect(Rect2(-w * 0.5, -3.0 * _u, w * left, 3.0 * _u), Color(UiKit.ACCENT, open))


func _draw_filling() -> void:
	var w := 420.0 * _u
	var h := 62.0 * _u
	_plate(_foot, Rect2(-w * 0.5, -h, w, h))
	UiIcons.draw(_foot, "fuel", Vector2(-w * 0.5 + 34.0 * _u, -h * 0.5), 30.0 * _u, UiKit.ACCENT_HI)
	var x := -w * 0.5 + 64.0 * _u
	var full := w - 84.0 * _u
	var f := duty.fuel
	UiKit.write_mid(_foot, "strong", x, -h * 0.66, "%.0f of %.0f %s" % [duty.vehicle.fuel * f.tank, f.tank, f.unit()], int(17.0 * _u), UiKit.TEXT)
	if duty.career != null and not duty.lent:
		UiKit.write_mid(_foot, "num", x, -h * 0.66, Economy.money(duty.fill_cost), int(19.0 * _u), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, full)
	_foot.draw_rect(Rect2(x, -20.0 * _u, full, 8.0 * _u), Color(1, 1, 1, 0.16))
	_foot.draw_rect(Rect2(x, -20.0 * _u, full * duty.vehicle.fuel, 8.0 * _u), UiKit.ACCENT)


# --- Against the bay ---

## A small plan: the place, and how the vehicle or trailer stands in it.
func _draw_bay() -> void:
	if duty.docking.is_empty():
		return
	var c: Dictionary = duty.docking["c"]
	var side := float(c["side"])
	var angle := float(c["angle"])
	var good := duty.guide.good
	var w := 300.0 * _u
	var h := 40.0 * _u
	_plate(_bay, Rect2(-w * 0.5, -h, w, h), 0.9)
	var colour := UiKit.GOOD if good else UiKit.TEXT
	if good:
		UiKit.write_mid(_bay, "strong", -w * 0.5, -h * 0.5, "That's it. Stand still", int(16.0 * _u), colour, HORIZONTAL_ALIGNMENT_CENTER, w)
		return
	# Sideways: a mark on a line. Angle: a needle. To go: metres.
	var mid := -w * 0.5 + 72.0 * _u
	var span := 56.0 * _u
	_bay.draw_rect(Rect2(mid - span, -h * 0.5 - 1.0, span * 2.0, 2.0), Color(1, 1, 1, 0.25))
	_bay.draw_rect(Rect2(mid - 1.5, -h * 0.5 - 8.0 * _u, 3.0, 16.0 * _u), Color(1, 1, 1, 0.5))
	var x := mid + clampf(side / 3.0, -1.0, 1.0) * span
	_bay.draw_circle(Vector2(x, -h * 0.5), 6.0 * _u, UiKit.GOOD if absf(side) < 0.5 else UiKit.ACCENT_HI, true, -1.0, true)
	var at := Vector2(20.0 * _u, -h * 0.5)
	var a := deg_to_rad(clampf(angle, -90.0, 90.0))
	var needle := Vector2(sin(a), -cos(a)) * 14.0 * _u
	_bay.draw_line(at + Vector2(0, 14.0 * _u), at - Vector2(0, 14.0 * _u), Color(1, 1, 1, 0.3), 2.0)
	_bay.draw_line(at - needle, at + needle, UiKit.GOOD if absf(angle) < 5.0 else UiKit.ACCENT_HI, 4.0 * _u, true)
	UiKit.write_mid(_bay, "num", 44.0 * _u, -h * 0.5, "%d°" % roundi(absf(angle)), int(18.0 * _u), UiKit.TEXT)
	UiKit.write_mid(_bay, "num", 0.0, -h * 0.5, "%.1f m" % absf(float(c["ahead"])), int(18.0 * _u), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, w * 0.5 - 14.0 * _u)


# --- How it went ---

func _draw_card() -> void:
	if _last_result.is_empty():
		return
	var r := _last_result
	var a := clampf(1.0 - _gone / 0.4, 0.0, 1.0)
	var open := 1.0 - pow(1.0 - clampf(_card_age / 0.45, 0.0, 1.0), 3.0)
	var w := 400.0 * _u
	var x := -w + (1.0 - open) * 80.0
	a *= open
	var words: Array = r["words"]
	var lines: Array = r["lines"]
	var paid := bool(r.get("paid", false)) and not lines.is_empty()
	var thanks: PackedStringArray = _broken(String(r.get("thanks", "")), w - 48.0 * _u, int(14.0 * _u))
	if r.has("standing"):
		words = words + [["You are now: %s" % String(Economy.STANDING[int(r["standing"])]).to_lower(), true]]
	var h := (118.0 + thanks.size() * 20.0 + words.size() * 24.0 + (lines.size() * 24.0 + 58.0 if paid else 0.0)) * _u
	_plate(_card, Rect2(x, 0, w, h), a)
	_card.draw_rect(Rect2(x, 0, 4.0 * _u, h), Color(UiKit.ACCENT, a))
	var tx := x + 24.0 * _u
	var room := w - 48.0 * _u
	UiKit.write_mid(_card, "bold", tx, 24.0 * _u, String(r["title"]).to_upper(), int(14.0 * _u), Color(UiKit.ACCENT_HI, a), HORIZONTAL_ALIGNMENT_LEFT, room)
	var stars := float(r["stars"])
	if r.has("medal"):
		var m := int(r["medal"])
		var colours := [UiKit.DIM, Color("c98a55"), Color("cfd6dc"), Color("ffc94d")]
		_card.draw_circle(Vector2(tx + 17.0 * _u, 62.0 * _u), 17.0 * _u, Color(colours[m], a), m > 0, -1.0 if m > 0 else 2.0, true)
		UiKit.write_mid(_card, "wide", tx + 46.0 * _u, 62.0 * _u, ParkingJudge.MEDALS[m], int(24.0 * _u), Color(UiKit.TEXT, a))
	else:
		draw_stars(_card, Vector2(tx, 62.0 * _u), 26.0 * _u, stars * clampf((_card_age - 0.3) / 0.8, 0.0, 1.0), a)
		UiKit.write_mid(_card, "strong", tx, 62.0 * _u, Economy.star_words(stars), int(17.0 * _u), Color(UiKit.TEXT, a), HORIZONTAL_ALIGNMENT_RIGHT, room)
	var y := 98.0 * _u
	for t in thanks:
		UiKit.write_mid(_card, "body", tx, y - 4.0 * _u, t, int(14.0 * _u), Color(UiKit.TEXT, a * 0.85))
		y += 20.0 * _u
	for one: Array in words:
		_card.draw_circle(Vector2(tx + 5.0 * _u, y), 3.5 * _u, Color(UiKit.GOOD if one[1] else UiKit.ACCENT_HI, a), true, -1.0, true)
		UiKit.write_mid(_card, "body", tx + 18.0 * _u, y, String(one[0]), int(15.0 * _u), Color(UiKit.TEXT, a), HORIZONTAL_ALIGNMENT_LEFT, room - 18.0 * _u)
		y += 24.0 * _u
	if not paid:
		return
	y += 6.0 * _u
	_card.draw_rect(Rect2(tx, y - 12.0 * _u, room, 1.0), Color(1, 1, 1, 0.16 * a))
	for one: Array in lines:
		UiKit.write_mid(_card, "body", tx, y, String(one[0]), int(15.0 * _u), Color(UiKit.DIM, a))
		UiKit.write_mid(_card, "num", tx, y, ("+" if int(one[1]) > 0 and one != lines[0] else "") + Economy.money(int(one[1])).trim_suffix(" cr"), int(16.0 * _u), Color(UiKit.TEXT, a), HORIZONTAL_ALIGNMENT_RIGHT, room)
		y += 24.0 * _u
	_card.draw_rect(Rect2(tx, y - 11.0 * _u, room, 1.0), Color(1, 1, 1, 0.3 * a))
	var shown := roundi(float(r["total"]) * smoothstep(0.7, 1.9, _card_age))
	UiKit.write_mid(_card, "num", tx, y + 14.0 * _u, Economy.money(shown), int(30.0 * _u), Color(UiKit.TEXT, a), HORIZONTAL_ALIGNMENT_RIGHT, room)
	if int(r.get("xp", 0)) > 0:
		UiKit.write_mid(_card, "strong", tx, y + 14.0 * _u, "+%d experience" % int(r["xp"]), int(15.0 * _u), Color(UiKit.DIM, a))


## A sentence in lines that fit. At most three.
static func _broken(text: String, room: float, size: int) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in text.split(" ", false):
		var longer := word if line == "" else line + " " + word
		if line != "" and UiKit.text_width("body", longer, size) > room:
			out.append(line)
			line = word
		else:
			line = longer
	if line != "":
		out.append(line)
	return out.slice(0, 3)


## The part of a star to the left of a line, in triangles from its middle. Slivers that nobody sees are left out, as
## they cannot be drawn.
static func left_part(pts: PackedVector2Array, middle: Vector2, x: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for i in pts.size():
		var three := [middle, pts[i], pts[(i + 1) % pts.size()]]
		var part := PackedVector2Array()
		for k in 3:
			var p: Vector2 = three[k]
			var q: Vector2 = three[(k + 1) % 3]
			if p.x <= x:
				part.append(p)
			if (p.x <= x) != (q.x <= x):
				part.append(p.lerp(q, (x - p.x) / (q.x - p.x)))
		var area := 0.0
		for k in part.size():
			area += part[k].cross(part[(k + 1) % part.size()]) * 0.5
		if absf(area) > 0.05:
			out.append(part)
	return out


## Five stars, filled as far as a rating goes.
static func draw_stars(ci: CanvasItem, at: Vector2, s: float, stars: float, a: float = 1.0) -> void:
	for i in 5:
		var middle := at + Vector2(s * 0.5 + i * s * 1.12, 0.0)
		var pts := star(middle, s * 0.5)
		ci.draw_colored_polygon(pts, Color(1, 1, 1, 0.16 * a))
		var share := clampf(stars - i, 0.0, 1.0)
		if share > 0.02:
			if share < 0.98:
				for part in left_part(pts, middle, middle.x + s * (share - 0.5)):
					ci.draw_colored_polygon(part, Color(UiKit.ACCENT_HI, a))
			else:
				ci.draw_colored_polygon(pts, Color(UiKit.ACCENT_HI, a))


static func star(middle: Vector2, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 10:
		var turn := -PI * 0.5 + TAU * k / 10.0
		out.append(middle + Vector2(cos(turn), sin(turn)) * (r if k % 2 == 0 else r * 0.46))
	return out
