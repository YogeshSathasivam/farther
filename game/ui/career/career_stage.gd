class_name CareerStage
extends Control
## The large half of the career's pages: the vehicle a line is about, big and in its own paint, and under it what
## the page is for: the next level and goal ("goals"), how it compares with the one in use ("compare"), or how it
## is doing ("own").

const ROW := 32.0 # height of one line of the comparison
const FACTS := 6
const SHOWN := 0.3 # seconds until a vehicle has come up

var career: Career
var mode := "goals"
var goal: Array = [] # [title, words, share of the way there] of what one works towards
var id := ""
var lent := false
var _picture: Texture2D
var _age := 1.0
var _bars := 1.0 # the bars grow to their length
var _facts: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group("vehicle_pictures")
	set_process(false)


## Which vehicle, and whether it is one that is lent for the work.
func put(vehicle: String, is_lent: bool = false) -> void:
	if vehicle != id:
		_picture = null
		_bars = 0.0
	id = vehicle
	lent = is_lent
	_facts.clear()
	if id != "" and mode == "compare":
		_facts = compare(id, career.active, career)
	set_process(true)
	queue_redraw()


func _process(dt: float) -> void:
	_age = minf(_age + dt / SHOWN, 1.0)
	_bars = minf(_bars + dt / 0.35, 1.0)
	queue_redraw()
	if _age >= 1.0 and _bars >= 1.0:
		set_process(false)


# --- The figures ---

## One vehicle beside another. Each: name, a and b (as text), share_a and share_b (0 to 1, for the bars), and
## better: 1 if the first is the better one, -1 if the second, 0 if there is nothing in it.
static func compare(a: String, b: String, of: Career) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sa := of.spec_of(a)
	var sb := of.spec_of(b)
	var ma: Dictionary = sa.get("measured", {})
	var mb: Dictionary = sb.get("measured", {})
	var mph: bool = Settings.v("drive/units") == "mph"
	if ma.has("top") and mb.has("top"):
		var k := 0.6214 if mph else 1.0
		out.append(_fact("Top speed", float(ma["top"]) * k, float(mb["top"]) * k, 1.0, func(v: float) -> String: return "%d %s" % [roundi(v), "mph" if mph else "km/h"]))
	if float(ma.get("t100", 0.0)) > 0.0 and float(mb.get("t100", 0.0)) > 0.0:
		out.append(_fact("Up to %s" % ("62 mph" if mph else "100 km/h"), float(ma["t100"]), float(mb["t100"]), -1.0, func(v: float) -> String: return "%.1f s" % v))
	out.append(_fact("Range on a fill", reach(sa), reach(sb), 1.0, func(v: float) -> String: return Activities.distance_text(v * 1000.0)))
	out.append(_fact("Fuel for %s" % ("60 mi" if mph else "100 km"), cost(sa) * (0.9656 if mph else 1.0), cost(sb) * (0.9656 if mph else 1.0), -1.0, func(v: float) -> String: return Economy.money(v), ["uses less", "uses more"]))
	out.append(_fact("Seats", float(sa.get("seats", 2)), float(sb.get("seats", 2)), 1.0, func(v: float) -> String: return str(roundi(v))))
	out.append(_fact("Price when new", float(Economy.vehicle_price(a)), float(Economy.vehicle_price(b)), -1.0, func(v: float) -> String: return Economy.money(roundi(v)), ["cheaper", "dearer"]))
	return out


static func _fact(what: String, a: float, b: float, way: float, words: Callable, said: Array = ["better", "worse"]) -> Dictionary:
	var most := maxf(maxf(a, b), 0.0001)
	return {"name": what, "a": words.call(a), "b": words.call(b), "share_a": a / most, "share_b": b / most, "words": said,
		"better": 0 if absf(a - b) < most * 0.015 else int(signf((a - b) * way))}


## Kilometres of quiet driving on a full tank, at the pace the game's tanks empty.
static func reach(spec: Dictionary) -> float:
	var f := Fuel.new()
	f.setup(spec)
	return f.tank / maxf(f.per_km, 0.001)


## Credits for the fuel of 100 kilometres.
static func cost(spec: Dictionary) -> float:
	var f := Fuel.new()
	f.setup(spec)
	return f.per_km * 100.0 * float(Economy.FUEL_PRICE[f.kind])


# --- Drawing ---

func _draw() -> void:
	if id == "" or career == null or size.x < 80.0:
		return
	var foot := _foot_height()
	var head := UiKit.px(74.0)
	var c := VehicleSpecs.card(id)
	UiKit.write_mid(self, "bold", 0.0, UiKit.px(14.0), String(c["make"]).to_upper(), UiKit.fs(15), UiKit.ACCENT_HI)
	UiKit.write_mid(self, "wide", -2.0, UiKit.px(46.0), String(c["model"]), _fit("wide", String(c["model"]), 36, size.x * 0.72), UiKit.TEXT)
	var badge := UiKit.px(26.0)
	UiKit.draw_badge(self, Vector2(size.x - badge * 3.0, UiKit.px(8.0)), c["class"], int(c["rating"]), badge)
	if lent:
		UiKit.write_mid(self, "strong", 0.0, UiKit.px(54.0), "Lent to you", UiKit.fs(14), UiKit.DIM, HORIZONTAL_ALIGNMENT_RIGHT, size.x)
	_draw_vehicle(Rect2(0.0, head, size.x, size.y - head - foot))
	match mode:
		"goals":
			_draw_goals(size.y - foot)
		"compare":
			_draw_compare(size.y - foot)
		"own":
			_draw_own(size.y - foot)


func _foot_height() -> float:
	match mode:
		"compare":
			return UiKit.px(24.0 + ROW * FACTS + 84.0)
		"own":
			return UiKit.px(112.0)
	return UiKit.px(142.0)


func _draw_vehicle(box: Rect2) -> void:
	var t := UiPictures.portrait(id)
	if t != _picture:
		_picture = t
		_age = 0.0
		set_process(true)
	if t == null or box.size.y < 40.0:
		return
	var s := t.get_size()
	var k := minf(box.size.x / s.x, box.size.y / s.y)
	var e := 1.0 - pow(1.0 - _age, 3.0)
	UiPictures.draw_standing(self, t, Rect2(box.get_center() - s * k * 0.5 + Vector2((1.0 - e) * 26.0, 0.0), s * k), e)


## Level on the left, and what one is working towards on the right.
func _draw_goals(y: float) -> void:
	var gap := 44.0
	var w := (size.x - gap) * 0.5
	var l := career.level()
	var to_go := Economy.xp_for(l + 1) - career.xp
	_goal(Vector2(0.0, y), w, "LEVEL", str(l), "%d experience to level %d%s" % [maxi(to_go, 0), l + 1, _opens(l)], career.level_share())
	if goal.is_empty():
		return
	_goal(Vector2(w + gap, y), w, "NEXT GOAL", String(goal[0]), String(goal[1]), float(goal[2]))


func _goal(at: Vector2, w: float, what: String, title: String, words: String, share: float) -> void:
	draw_rect(Rect2(at, Vector2(w, 1.0)), Color(1, 1, 1, 0.2))
	UiKit.write_mid(self, "bold", at.x, at.y + UiKit.px(20.0), what, UiKit.fs(14), UiKit.ACCENT_HI)
	UiKit.write_mid(self, "wide", at.x - 1.0, at.y + UiKit.px(48.0), title, _fit("wide", title, 26, w), UiKit.TEXT)
	var b := Rect2(at.x, at.y + UiKit.px(70.0), w, UiKit.px(7.0))
	draw_rect(b, Color(1, 1, 1, 0.16))
	draw_rect(Rect2(b.position, Vector2(w * clampf(share, 0.0, 1.0), b.size.y)), UiKit.ACCENT)
	var f := UiKit.font("body")
	draw_multiline_string(f, Vector2(at.x, b.end.y + UiKit.px(8.0) + f.get_ascent(UiKit.fs(15))), words, HORIZONTAL_ALIGNMENT_LEFT, w, UiKit.fs(15), 2, UiKit.TEXT)


## Which licences the next levels allow.
func _opens(from: int) -> String:
	var next := 999
	for l: String in Economy.LICENCES:
		var need := int(Economy.LICENCES[l]["level"])
		if need > from and not career.has_licence(l) and not Economy.closed(l):
			next = mini(next, need)
	if next == 999:
		return "."
	var names: PackedStringArray = []
	for l: String in Economy.LICENCES:
		if int(Economy.LICENCES[l]["level"]) == next and not career.has_licence(l) and not Economy.closed(l):
			names.append(String(Economy.LICENCES[l]["name"]).to_lower())
	return ". Level %d opens: %s licence." % [next, " and ".join(names)]


func _draw_compare(y: float) -> void:
	var same := id == career.active
	var name_w := UiKit.px(150.0)
	var mark_w := UiKit.px(104.0)
	var value_w := UiKit.px(86.0)
	var x := name_w
	var bar_w := maxf(size.x - name_w - value_w * 2.0 - mark_w, 40.0)
	UiKit.write_mid(self, "strong", x + bar_w, y + UiKit.px(10.0), "This one", UiKit.fs(13), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, value_w)
	UiKit.write_mid(self, "strong", x + bar_w + value_w, y + UiKit.px(10.0), "Yours", UiKit.fs(13), UiKit.DIM, HORIZONTAL_ALIGNMENT_RIGHT, value_w)
	# Which bar is which.
	var mid := y + UiKit.px(10.0)
	var mine := "Yours: %s" % VehicleSpecs.get_spec(career.active)["model"]
	draw_rect(Rect2(x, mid - 4.0, 16.0, 8.0), UiKit.ACCENT)
	UiKit.write_mid(self, "strong", x + 24.0, mid, "This one", UiKit.fs(13), UiKit.TEXT)
	var next := x + 24.0 + UiKit.text_width("strong", "This one", UiKit.fs(13)) + 26.0
	draw_rect(Rect2(next, mid - 2.0, 16.0, 4.0), Color(UiKit.TEXT, 0.6))
	UiKit.write_mid(self, "strong", next + 24.0, mid, mine, UiKit.fs(13), UiKit.DIM)
	var row := UiKit.px(ROW)
	var e := 1.0 - pow(1.0 - _bars, 3.0)
	for i in _facts.size():
		var f := _facts[i]
		var top := y + UiKit.px(24.0) + row * i
		var m := top + row * 0.5
		UiKit.write_mid(self, "strong", 0.0, m, String(f["name"]), UiKit.fs(15), UiKit.TEXT)
		draw_rect(Rect2(x, m - UiKit.px(9.0), bar_w, UiKit.px(9.0)), Color(1, 1, 1, 0.08))
		draw_rect(Rect2(x, m - UiKit.px(9.0), bar_w * float(f["share_a"]) * e, UiKit.px(9.0)), UiKit.ACCENT)
		draw_rect(Rect2(x, m + UiKit.px(4.0), bar_w * float(f["share_b"]) * e, UiKit.px(4.0)), Color(UiKit.TEXT, 0.6))
		UiKit.write_mid(self, "strong", x + bar_w, m, String(f["a"]), _fit("strong", String(f["a"]), 16, value_w - 8.0), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, value_w)
		UiKit.write_mid(self, "strong", x + bar_w + value_w, m, String(f["b"]), _fit("strong", String(f["b"]), 14, value_w - 8.0), UiKit.DIM, HORIZONTAL_ALIGNMENT_RIGHT, value_w)
		if not same:
			_draw_mark(Vector2(x + bar_w + value_w * 2.0 + UiKit.px(18.0), m), int(f["better"]), f["words"])
	_draw_price(y + UiKit.px(24.0) + row * FACTS + UiKit.px(6.0))


## An arrow and a word, so that nobody depends on the colour.
func _draw_mark(at: Vector2, better: int, words: Array) -> void:
	var s := UiKit.px(6.0)
	var colour := UiKit.GOOD if better > 0 else (UiKit.ACCENT_HI if better < 0 else UiKit.DIM)
	if better == 0:
		draw_rect(Rect2(at.x - s, at.y - 1.5, s * 2.0, 3.0), colour)
	else:
		draw_colored_polygon(PackedVector2Array([at + Vector2(-s, s * 0.7 * better), at + Vector2(s, s * 0.7 * better), at + Vector2(0.0, -s * 0.9 * better)]), colour)
	UiKit.write_mid(self, "strong", at.x + s + 7.0, at.y, String(words[0]) if better > 0 else (String(words[1]) if better < 0 else "the same"), UiKit.fs(14), colour)


## What it is good for, what it costs, and whether that is there.
func _draw_price(y: float) -> void:
	draw_rect(Rect2(0.0, y, size.x, 1.0), Color(1, 1, 1, 0.2))
	var mid := y + UiKit.px(24.0)
	var x := 0.0
	var any := false
	for t: String in CareerMenu.TRADE_ORDER:
		if Economy.suits(id, t) and not Economy.closed(t):
			any = true
			UiIcons.draw(self, String(Economy.TRADES[t]["icon"]), Vector2(x + UiKit.px(11.0), mid), UiKit.px(22.0), UiKit.ACCENT_HI)
			var words := String(Economy.TRADES[t]["name"])
			UiKit.write_mid(self, "strong", x + UiKit.px(30.0), mid, words, UiKit.fs(16), UiKit.TEXT)
			x += UiKit.px(30.0) + UiKit.text_width("strong", words, UiKit.fs(16)) + 26.0
	if not any:
		UiKit.write_mid(self, "strong", 0.0, mid, "For the joy of it: no work needs it", UiKit.fs(16), UiKit.TEXT)
	var price := Economy.vehicle_price(id)
	UiKit.write_mid(self, "num", 0.0, mid, Economy.money(price), UiKit.fs(30), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, size.x)
	var low := y + UiKit.px(58.0)
	var why := career.buy_wait(id)
	var left := career.money - price
	var words := "You can buy it, and %s stay." % Economy.money(left) if why == "" else why + "."
	if why != "" and left < 0 and not why.contains("more needed"):
		words = "%s, and %s more." % [why, Economy.money(-left)]
	var w := size.x * 0.36
	UiIcons.draw(self, "star" if why == "" else "clock", Vector2(UiKit.px(11.0), low), UiKit.px(18.0), UiKit.GOOD if why == "" else UiKit.ACCENT_HI)
	UiKit.write_mid(self, "strong", UiKit.px(30.0), low, words, _fit("strong", words, 16, size.x - w - 50.0), UiKit.TEXT)
	var b := Rect2(size.x - w, low - 3.0, w, UiKit.px(7.0))
	draw_rect(b, Color(1, 1, 1, 0.16))
	draw_rect(Rect2(b.position, Vector2(w * clampf(float(career.money) / maxf(price, 1.0), 0.0, 1.0), b.size.y)), UiKit.GOOD if left >= 0 else UiKit.ACCENT)


## How one's own vehicle is doing: driven, tank, service, and what is fitted.
func _draw_own(y: float) -> void:
	if not career.owns(id):
		return
	var v: Dictionary = career.vehicles[id]
	var list := [["DRIVEN", Activities.distance_text(float(v["km"]) * 1000.0)], ["TANK", "%d%%" % roundi(float(v["fuel"]) * 100.0)], ["RANGE", Activities.distance_text(reach(career.spec_of(id)) * float(v["fuel"]) * 1000.0)]]
	if bool(Settings.v("career/wear")):
		list.append(["SERVICE", "due" if career.wear(id) >= 1.0 else "in " + Activities.distance_text((1.0 - career.wear(id)) * Economy.SERVICE_KM * 1000.0)])
	draw_rect(Rect2(0.0, y, size.x, 1.0), Color(1, 1, 1, 0.2))
	var each := size.x / list.size()
	for i in list.size():
		UiKit.write_mid(self, "bold", i * each, y + UiKit.px(20.0), list[i][0], UiKit.fs(13), UiKit.ACCENT_HI)
		UiKit.write_mid(self, "num", i * each, y + UiKit.px(44.0), list[i][1], UiKit.fs(22), UiKit.TEXT)
	var x := 0.0
	var mid := y + UiKit.px(86.0)
	for part: String in Economy.UPGRADES:
		var most := Economy.upgrade_steps(part)
		var words := String(Economy.UPGRADES[part]["name"])
		UiKit.write_mid(self, "strong", x, mid, words, UiKit.fs(14), UiKit.DIM)
		x += UiKit.text_width("strong", words, UiKit.fs(14)) + 10.0
		for k in most:
			var box := Rect2(x, mid - UiKit.px(5.0), UiKit.px(10.0), UiKit.px(10.0))
			draw_rect(box, UiKit.ACCENT if k < career.fitted(id, part) else Color(1, 1, 1, 0.2))
			x += UiKit.px(13.0)
		x += 14.0


## The largest letters, from a size downwards, with which a line has room.
static func _fit(kind: String, text: String, from: int, room: float) -> int:
	var s := UiKit.fs(from)
	while s > 11 and UiKit.text_width(kind, text, s) > room:
		s -= 1
	return s
