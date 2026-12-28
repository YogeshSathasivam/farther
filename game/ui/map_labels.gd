class_name MapLabels
extends Control
## Writes on a map: towns, districts, streets along their bends, road numbers on shields, and signs for
## things worth going to. The most important come first and nothing is ever written over anything else.
## Which names there is room for is worked out a few times a second; where they stand, every frame.

## Metres in a point beyond which each kind is no longer written, and how important it is.
const PLACES := [[0.0, 0.0], [20.0, 300.0], [55.0, 600.0], [200.0, 900.0]] # nothing, village, town, city
const FACILITIES := {"fuel": [5.0, 260.0], "services": [14.0, 290.0], "station": [9.0, 280.0], "hospital": [5.0, 240.0], "depot": [7.0, 250.0], "parking": [2.6, 180.0], "bus_depot": [4.0, 200.0], "cafe": [2.2, 140.0], "taxi_rank": [1.6, 150.0], "bus_stop": [1.1, 100.0], "rail_crossing": [2.0, 120.0]}
const ROADS: Array[float] = [60.0, 1.5, 32.0, 14.0, 2.6, 0.9, 6.0]
const SIGNS := { # icon and colour of the round signs
	"fuel": ["fuel", "d8472f"], "services": ["fuel", "2f7dc4"], "station": ["train", "5a4fb0"], "hospital": ["hospital", "d23c4a"], "depot": ["truck", "8a6a2f"], "parking": ["parking", "2b6fd0"],
	"bus_depot": ["bus", "1f8a70"], "cafe": ["cafe", "a8652c"], "taxi_rank": ["taxi", "c79a12"], "bus_stop": ["bus", "1f8a70"], "airfield": ["airfield", "4a6d8c"], "quarry": ["quarry", "8a7558"], "circuit": ["track", "444a52"], "rail_crossing": ["crossing", "b8322e"], "landmark": ["star", "8a4fb0"]}
const SITE_KINDS := {1: "airfield", 2: "quarry", 3: "circuit"}
const PAD := Vector2(4.0, 2.0)

var painter: MapPainter
var store: MapStore
var most := 110 # signs and names at once
var text_size := 1.0
var show_roads := true
var show_kinds := {} # kinds of sign to show; empty for all
var only := "" # one kind asked for: shown at every zoom, before anything else
var near_places := true # false leaves out the name of the place one is in, close in
var names := true # false writes only roads and places
var visited: Callable # label -> whether the player has been there
var kept_clear: Array[Rect2] = [] # where nothing may be written
var bounds := Rect2() # where writing may stand; the whole control when empty
var ball := 0.0 # when above 0, only within a circle of this radius round the middle of bounds
var sign_words := true # false leaves signs without their names
var road_gap := 520.0 # points between two places where the name of the same road may stand
var leave_out := "" # a road whose name is written elsewhere
var steady := 0.13 # seconds between choosing again
var share_out := false # chooses a little in each picture instead of all at once, for a map that must never cost much
var at_once := 200 # microseconds of choosing in one picture when shared out
var cost := 0.0 # milliseconds spent drawing since somebody last set it to 0
var items: Dictionary = {} # id -> Item

var _wait := 0.0
var _grid: Dictionary = {}
var _seen_at := Vector4.ZERO

# What is being chosen, over several pictures when shared out.
var _choosing := false
var _found: Array[Item] = []
var _sorted := false
var _cells: Array[Vector2i] = []
var _next := 0 # the label of the cell, or the item, to look at next
var _box := Rect2()
var _plan: Dictionary = {} # id -> Item: what there is room for
var _plan_grid: Dictionary = {}
var _plan_roads: Dictionary = {} # names of roads in it, when each is written only once

static var _widths: Dictionary = {}
static var _letters: Dictionary = {} # Vector2i(size, letter) -> width, in the font of road names


class Item:
	var id: String
	var data: Dictionary
	var kind: String # place, district, road, shield, sign, peak
	var text := ""
	var font := "strong"
	var size := 14
	var rank := 0.0
	var alpha := 0.0
	var chosen := false
	var option := -1 # where the words stand beside a sign
	var metre := 0.0 # along the road
	var world := Vector2.ZERO
	var at := Vector2.ZERO
	var words := Vector2.ZERO # left end of the words, on their line
	var boxes: Array[Rect2] = []
	var glyphs: Array[Transform2D] = []
	var width := 0.0
	var dot := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func step(dt: float) -> void:
	_wait -= dt
	var from := Time.get_ticks_usec()
	var view := Vector4(painter.centre_x, painter.centre_z, painter.mpp, painter.heading)
	if _wait <= 0.0 and not _choosing:
		_wait = steady
		_begin()
	var changing := view != _seen_at or _choosing
	if _choosing:
		if share_out:
			_go_on(Time.get_ticks_usec() + at_once)
		else:
			while _choosing:
				_go_on(1 << 62)
	FrameProbe.note("map names chosen", from)
	from = Time.get_ticks_usec()
	for id: String in items:
		var it: Item = items[id]
		if (it.chosen and it.alpha < 1.0) or not it.chosen:
			changing = true
			break
	if not changing:
		return
	_seen_at = view
	_settle(dt)
	FrameProbe.note("map names moved", from)
	queue_redraw()


## Forgets everything written, for a change of what is shown.
func again() -> void:
	_wait = 0.0


# --- Choosing what to write ---

func _begin() -> void:
	_box = painter.seen()
	_choosing = true
	_sorted = false
	_found.clear()
	_plan.clear()
	_plan_roads.clear()
	_next = 0
	_cells.clear()
	var c := MapSource.CELL
	for j in range(floori(_box.position.y / c), floori(_box.end.y / c) + 1):
		for i in range(floori(_box.position.x / c), floori(_box.end.x / c) + 1):
			if store.labels.has(Vector2i(i, j)):
				_cells.append(Vector2i(i, j))


## Goes on choosing: first what could be written, then, most important first, what there is room for.
func _go_on(until: int) -> void:
	while not _cells.is_empty() and Time.get_ticks_usec() < until:
		var cell := _cells[_cells.size() - 1]
		var list: Array = store.labels.get(cell, [])
		var end := mini(_next + 24, list.size())
		for n in range(_next, end):
			_offer(list[n], cell)
		_next = end
		if end >= list.size():
			_cells.pop_back()
			_next = 0
	if not _cells.is_empty():
		return
	if not _sorted:
		_sorted = true
		if names and painter.mpp > 2.5 and painter.mpp < 26.0:
			_offer_peaks(_box, _found)
		_found.sort_custom(func(a: Item, b: Item) -> bool: return a.rank > b.rank if a.rank != b.rank else a.id < b.id)
		var kept := _grid
		_grid = {}
		_book_all(kept_clear)
		_plan_grid = _grid
		_grid = kept
		if share_out:
			return
	var shown := _grid
	_grid = _plan_grid
	while _next < mini(_found.size(), 420) and _plan.size() < most and Time.get_ticks_usec() < until:
		var it := _found[_next]
		_next += 1
		if ball > 0.0 and ((it.kind == "road" and it.text == leave_out) or (it.kind in ["road", "shield"] and _plan_roads.has(it.text))):
			continue # a small map says each name once
		# What is written already stays on its side of the sign while there is room for it.
		if (it.alpha > 0.0 and _lay(it, false)) or _lay(it, true):
			_book(it)
			_plan[it.id] = it
			_plan_roads[it.text] = true
	_grid = shown
	if _next < mini(_found.size(), 420) and _plan.size() < most:
		return
	_choosing = false
	for id: String in items:
		(items[id] as Item).chosen = false
	for id: String in _plan:
		var it: Item = _plan[id]
		it.chosen = true
		if not items.has(id):
			items[id] = it
	_found.clear()


func _offer(l: Dictionary, cell: Vector2i) -> void:
	var mpp := painter.mpp
	match String(l["what"]):
		"road":
			if show_roads and mpp < ROADS[clampi(int(l["class"]), 0, 6)] and _box.intersects(l["box"], true):
				_offer_road(l, mpp, _box, _found)
		"facility":
			_offer_sign(l, String(l["kind"]), "f", mpp, _box, _found)
		"crossing":
			_offer_sign(l, "rail_crossing", "x", mpp, _box, _found)
		"place":
			_offer_place(l, mpp, _box, _found)
		"district":
			if names and mpp > 0.7 and mpp < 7.0 and _box.has_point(Vector2(float(l["x"]), float(l["z"]))):
				var it := _item("d:%s:%d:%d" % [l["text"], cell.x, cell.y], l, "district", String(l["text"]).to_upper(), 200.0)
				it.font = "bold"
				it.size = _px(12.0)
				it.world = Vector2(float(l["x"]), float(l["z"]))
				_found.append(it)
		"site":
			_offer_sign(l, SITE_KINDS.get(int(l["kind"]), "landmark"), "s", mpp, _box, _found)
		"landmark":
			_offer_sign(l, "landmark", "l", mpp, _box, _found)


func _px(size: float) -> int:
	return maxi(int(round(size * text_size)), 8)


## The item of this name, as it was, or a new one.
func _item(id: String, data: Dictionary, kind: String, text: String, rank: float) -> Item:
	var it: Item = items.get(id)
	if it == null:
		it = Item.new()
		it.id = id
	it.data = data
	it.kind = kind
	it.text = text
	# What is already there gives way only to something clearly more important.
	it.rank = rank + (30.0 if it.alpha > 0.0 else 0.0)
	return it


func _offer_place(l: Dictionary, mpp: float, box: Rect2, found: Array[Item]) -> void:
	var type := clampi(int(l["type"]), 0, 3)
	var at := Vector2(float(l["x"]), float(l["z"]))
	if mpp > float(PLACES[type][0]) or not box.has_point(at) or String(l["text"]) == "":
		return
	# Close in, the streets say where one is.
	if (mpp < 0.55 and type < 3) or (not near_places and Vector2(painter.centre_x, painter.centre_z).distance_to(at) < 900.0):
		return
	var it := _item("p:%s:%d" % [l["cell"], int(l.get("slot", 0))], l, "place", l["text"], float(PLACES[type][1]) + 500.0 + minf(float(l["size"]) / 1000.0, 90.0))
	it.font = "strong"
	it.size = _px([0.0, 13.0, 16.0, 21.0][type] * (0.85 if mpp > 30.0 else 1.0))
	it.dot = 0.0 if mpp < 3.0 else float([0.0, 2.6, 3.4, 4.4][type]) * text_size
	it.world = at
	found.append(it)


func _offer_sign(l: Dictionary, kind: String, id: String, mpp: float, box: Rect2, found: Array[Item]) -> void:
	var limit: Array = FACILITIES.get(kind, [26.0, 330.0])
	var wanted := only == kind or (only == "landmark" and kind in ["airfield", "quarry", "circuit"])
	if not wanted and (mpp > float(limit[0]) or (not show_kinds.is_empty() and not show_kinds.has(kind))):
		return
	var at := Vector2(float(l["x"]), float(l["z"]))
	if not box.has_point(at):
		return
	var it := _item("%s:%s:%.0f:%.0f" % [id, kind, at.x, at.y], l, "sign", String(l["text"]) if names and sign_words else "", float(limit[1]) + (2000.0 if wanted else 0.0))
	it.font = "strong"
	it.size = _px(12.0)
	it.dot = (11.0 if mpp < 3.0 or wanted else 9.5) * text_size
	it.world = at
	it.data["sign"] = kind
	found.append(it)


func _offer_road(l: Dictionary, mpp: float, box: Rect2, found: Array[Item]) -> void:
	var pts: PackedVector2Array = l["points"]
	var length := float(l["length"])
	var cls := int(l["class"])
	var shield := bool(l["shield"])
	var size := _px(11.0 if shield else (12.5 if cls <= MapSource.SECOND else 11.5))
	if length < (60.0 if shield else String(l["text"]).length() * size * 0.4) * mpp:
		return
	if not shield and length < _width("strong", l["text"], size) * mpp * 1.15:
		return
	# Written again every so often along a long road, always at the same spots.
	var gap := pow(2.0, ceilf(log(maxf(road_gap * mpp, 1.0)) / log(2.0)))
	var count := maxi(int(length / gap), 1)
	for k in count:
		var metre := length * (k + 0.5) / count
		var p := _point(l, metre)
		if not box.has_point(p):
			continue
		var it := _item("r:%s:%s:%d:%d" % [l["key"], l["text"], int(gap), k], l, "shield" if shield else "road", l["text"], 220.0 - cls * 25.0 + minf(length / 200.0, 20.0))
		it.size = size
		it.font = "bold" if shield else "strong"
		it.metre = metre
		it.world = p
		found.append(it)


func _offer_peaks(box: Rect2, found: Array[Item]) -> void:
	for key: Vector3i in painter._land:
		if key.x != painter._level or not store.land.has(key):
			continue
		var peak := (store.land[key] as MapStore.Land).peak
		if peak.is_empty() or peak[2] < 60.0 or not box.has_point(Vector2(peak[0], peak[1])):
			continue
		var it := _item("m:%.0f:%.0f" % [peak[0], peak[1]], {"what": "peak", "x": peak[0], "z": peak[1]}, "peak", _height_text(peak[2]), 40.0 + peak[2] * 0.02)
		it.size = _px(11.0)
		it.dot = 4.0 * text_size
		it.world = Vector2(peak[0], peak[1])
		found.append(it)


static func _height_text(metres: float) -> String:
	return "%d ft" % roundi(metres * 3.28084) if Settings.v("drive/units") == "mph" else "%d m" % roundi(metres)


static func _point(l: Dictionary, metre: float) -> Vector2:
	var gone: PackedFloat32Array = l["gone"]
	var pts: PackedVector2Array = l["points"]
	var i := clampi(gone.bsearch(metre), 1, gone.size() - 1)
	return pts[i - 1].lerp(pts[i], clampf((metre - gone[i - 1]) / maxf(gone[i] - gone[i - 1], 0.001), 0.0, 1.0))


static func _width(font: String, text: String, size: int) -> float:
	var key := "%s:%d:%s" % [font, size, text]
	if not _widths.has(key):
		if _widths.size() > 4000:
			_widths.clear()
		_widths[key] = UiKit.text_width(font, text, size)
	return _widths[key]


# --- Finding room ---

func _clear_grid() -> void:
	_grid.clear()
	_book_all(kept_clear)


func _book_all(boxes: Array[Rect2]) -> void:
	for r in boxes:
		_book_box(r)


func _book(it: Item) -> void:
	for r in it.boxes:
		_book_box(r)


func _book_box(r: Rect2) -> void:
	for y in range(floori(r.position.y / 48.0), floori(r.end.y / 48.0) + 1):
		for x in range(floori(r.position.x / 48.0), floori(r.end.x / 48.0) + 1):
			var k := Vector2i(x, y)
			var list: Array = _grid.get(k, [])
			list.append(r)
			_grid[k] = list


func _free(r: Rect2) -> bool:
	for y in range(floori(r.position.y / 48.0), floori(r.end.y / 48.0) + 1):
		for x in range(floori(r.position.x / 48.0), floori(r.end.x / 48.0) + 1):
			for other: Rect2 in _grid.get(Vector2i(x, y), []):
				if other.intersects(r):
					return false
	return true


func _all_free(boxes: Array[Rect2]) -> bool:
	for r in boxes:
		if not _free(r):
			return false
	return true


func _within(r: Rect2) -> bool:
	if ball > 0.0:
		var from := (r.get_center() - bounds.get_center()).abs() + r.size * 0.5 # to the corner furthest out
		return from.length_squared() <= ball * ball
	return (bounds if bounds.has_area() else Rect2(Vector2.ZERO, size)).encloses(r)


## Works out where an item stands now. False when there is no room. With freely, it may move to another
## side of its sign; otherwise it stays on the side it has.
func _lay(it: Item, freely: bool) -> bool:
	if not painter.in_front(it.world.x, it.world.y):
		return false
	it.at = painter.to_screen(it.world.x, it.world.y)
	var h := float(it.size)
	it.width = _width(it.font, it.text, it.size) if it.text != "" else 0.0
	match it.kind:
		"road":
			return _lay_along(it) and _all_free(it.boxes)
		"shield":
			var r := Rect2(it.at - Vector2(it.width * 0.5 + h * 0.45, h * 0.75), Vector2(it.width + h * 0.9, h * 1.5))
			it.boxes = [r.grow(3.0)]
			return _within(r) and _free(it.boxes[0])
	var area := (bounds if bounds.has_area() else Rect2(Vector2.ZERO, size)).grow(-2.0)
	if not area.has_point(it.at):
		return false
	var first: Array[int] = [0, 1, 2, 3]
	if it.option >= 0:
		first = [it.option]
		if freely:
			for o in 4:
				if o != it.option:
					first.append(o)
	var sign := Rect2(it.at - Vector2.ONE * (it.dot + 1.0), Vector2.ONE * (it.dot + 1.0) * 2.0)
	if it.dot > 0.0 and not _free(sign):
		return false
	if it.width <= 0.0:
		it.boxes = [sign]
		return _within(sign)
	for o in first:
		var gap := it.dot + (3.0 if it.dot > 0.0 else 0.0)
		var p := Vector2.ZERO # top left of the words
		match o:
			0:
				p = it.at + (Vector2(gap, -h * 0.62) if it.dot > 0.0 else Vector2(-it.width * 0.5, -h * 0.62))
			1:
				p = it.at + Vector2(-it.width * 0.5, gap + 1.0)
			2:
				p = it.at + Vector2(-gap - it.width, -h * 0.62)
			3:
				p = it.at + Vector2(-it.width * 0.5, -gap - h * 1.25)
		if it.dot <= 0.0 and o != 0:
			break
		var r := Rect2(p - PAD, Vector2(it.width, h * 1.24) + PAD * 2.0)
		if _within(r) and _free(r):
			it.option = o
			it.words = p + Vector2(0.0, h * 0.98)
			it.boxes = [r]
			if it.dot > 0.0:
				it.boxes.append(sign)
			return true
	if it.kind == "sign" and it.dot > 0.0:
		# The sign alone still helps.
		if not _within(sign):
			return false
		it.boxes = [sign]
		it.words = Vector2.INF
		return true
	return false


## Letters along a road, upright, unless it bends too sharply for them.
func _lay_along(it: Item) -> bool:
	var l := it.data
	var pts: PackedVector2Array = l["points"]
	var gone: PackedFloat32Array = l["gone"]
	var half := it.width * painter.mpp * (0.62 if not painter.tilted else 1.6) + 20.0
	var i0 := maxi(gone.bsearch(it.metre - half) - 1, 0)
	var i1 := mini(gone.bsearch(it.metre + half) + 1, pts.size() - 1)
	var line := PackedVector2Array()
	var far := PackedFloat32Array()
	var total := 0.0
	var middle := 0.0
	var set_middle := false
	# Points of the road much closer together than letters are left out.
	var every := maxi(int(7.0 * painter.mpp / maxf(float(l["length"]) / maxf(pts.size() - 1, 1.0), 0.5)), 1)
	var ground := painter.ground()
	var origin := painter.origin()
	var near := painter.nearest()
	for i in range(i0, i1 + 1, every):
		var q := ground * Vector3(pts[i].x - origin.x, pts[i].y - origin.y, 1.0)
		if q.z < near:
			return false
		var p := Vector2(q.x, q.y) / q.z
		if not line.is_empty():
			var d := p.distance_to(line[line.size() - 1])
			if d < 1.5 and i < i1:
				continue
			total += d
		if not set_middle and gone[i] >= it.metre:
			set_middle = true
			middle = total - (p.distance_to(it.at) if not line.is_empty() else 0.0)
		line.append(p)
		far.append(total)
	if line.size() < 2 or middle < it.width * 0.5 or total - middle < it.width * 0.5:
		return false
	var a := _on(line, far, middle - it.width * 0.5)
	var b := _on(line, far, middle + it.width * 0.5)
	if a.distance_to(b) < it.width * 0.86:
		return false # doubles back
	var back := b.x < a.x
	var font := UiKit.font(it.font)
	var s := middle - it.width * 0.5
	it.glyphs.clear()
	it.boxes.clear()
	var drop := it.size * 0.36
	var last_angle := INF
	for k in it.text.length():
		var letter := Vector2i(it.size, it.text.unicode_at(k))
		var w: float = _letters.get(letter, -1.0)
		if w < 0.0:
			w = font.get_string_size(it.text[k], HORIZONTAL_ALIGNMENT_LEFT, -1, it.size).x
			_letters[letter] = w
		var here := s + w * 0.5
		var at0 := 2.0 * middle - here if back else here
		var p := _on(line, far, at0)
		var q0 := _on(line, far, at0 - 4.0)
		var q1 := _on(line, far, at0 + 4.0)
		var way := (q0 - q1 if back else q1 - q0).normalized()
		var angle := way.angle()
		if last_angle != INF and absf(angle_difference(last_angle, angle)) > 0.42:
			return false
		last_angle = angle
		it.glyphs.append(Transform2D(angle, p - way * w * 0.5 + way.orthogonal() * -drop))
		var r := Rect2(p - Vector2.ONE * it.size * 0.6, Vector2.ONE * it.size * 1.2)
		if not _within(r):
			return false
		it.boxes.append(r)
		s += w
	return true


static func _on(line: PackedVector2Array, far: PackedFloat32Array, s: float) -> Vector2:
	var i := clampi(far.bsearch(s), 1, far.size() - 1)
	return line[i - 1].lerp(line[i], clampf((s - far[i - 1]) / maxf(far[i] - far[i - 1], 0.001), 0.0, 1.0))


# --- Every frame ---

## Moves everything with the map. Names that would now touch a more important one go at once; new ones
## wait until what stood there has faded.
func _settle(dt: float) -> void:
	var order: Array = items.values()
	order.sort_custom(func(a: Item, b: Item) -> bool:
		if a.chosen != b.chosen:
			return a.chosen
		if (a.alpha > 0.0) != (b.alpha > 0.0):
			return a.alpha > 0.0
		return a.rank > b.rank if a.rank != b.rank else a.id < b.id)
	_clear_grid()
	for it: Item in order:
		if not _lay(it, false):
			it.boxes.clear()
			if it.chosen and it.alpha <= 0.0:
				continue # still waiting for its place
			it.alpha = 0.0
			items.erase(it.id)
			continue
		if it.chosen:
			it.alpha = minf(it.alpha + dt / 0.18, 1.0)
		else:
			it.alpha -= dt / 0.12
			if it.alpha <= 0.0:
				items.erase(it.id)
				it.boxes.clear()
				continue
		_book(it)


## What is written at a point, if anything: its label from the store.
func under(at: Vector2, reach: float) -> Dictionary:
	var best := {}
	var best_d := reach
	for id: String in items:
		var it: Item = items[id]
		if it.alpha <= 0.2 or it.kind in ["road", "shield", "district", "peak"]:
			continue
		var d := it.at.distance_to(at)
		for r in it.boxes:
			if r.has_point(at):
				d = minf(d, 1.0)
		if d < best_d:
			best_d = d
			best = it.data
	return best


# --- Drawing ---

func _draw() -> void:
	var from := Time.get_ticks_usec()
	_draw_all()
	cost += (Time.get_ticks_usec() - from) / 1000.0


func _draw_all() -> void:
	var t := painter.night
	var ink := Color("2b333c").lerp(Color("e3e8ee"), t)
	var halo := Color("fdfcf8").lerp(Color("12171d"), t)
	for id: String in items:
		var it: Item = items[id]
		if it.boxes.is_empty() or it.alpha <= 0.0:
			continue
		var a := it.alpha
		match it.kind:
			"place":
				if it.dot > 0.0:
					draw_circle(it.at, it.dot + 1.6, Color(halo, a), true, -1.0, true)
					draw_circle(it.at, it.dot, Color(ink, a), true, -1.0, true)
					if int(it.data["type"]) >= 2:
						draw_circle(it.at, it.dot * 0.5, Color(halo, a), true, -1.0, true)
				_write(it, ink if not visited.is_valid() or visited.call(it.data) else ink.lerp(halo, 0.2), halo, a)
			"district":
				_write(it, ink.lerp(halo, 0.3), halo, a)
			"peak":
				var u := it.dot
				draw_colored_polygon(PackedVector2Array([it.at + Vector2(0, -u), it.at + Vector2(u, u * 0.8), it.at + Vector2(-u, u * 0.8)]), Color(Color("7d6a4a").lerp(Color("a59a86"), t), a))
				_write(it, Color("6a5a3e").lerp(Color("b5ab98"), t), halo, a)
			"road":
				_draw_along(it, ink.lerp(halo, 0.12), halo, a)
			"shield":
				_draw_shield(it, a)
			"sign":
				_draw_sign(it, ink, halo, a)


func _write(it: Item, colour: Color, halo: Color, a: float) -> void:
	if it.words == Vector2.INF or it.text == "":
		return
	var f := UiKit.font(it.font)
	draw_string_outline(f, it.words, it.text, HORIZONTAL_ALIGNMENT_LEFT, -1, it.size, maxi(int(it.size * 0.34), 4), Color(halo, a * 0.9))
	draw_string(f, it.words, it.text, HORIZONTAL_ALIGNMENT_LEFT, -1, it.size, Color(colour, a))


func _draw_along(it: Item, colour: Color, halo: Color, a: float) -> void:
	var f := UiKit.font(it.font)
	for pass_ in 2:
		for k in mini(it.glyphs.size(), it.text.length()):
			draw_set_transform_matrix(it.glyphs[k])
			if pass_ == 0:
				draw_char_outline(f, Vector2.ZERO, it.text[k], it.size, maxi(int(it.size * 0.34), 4), Color(halo, a * 0.9))
			else:
				draw_char(f, Vector2.ZERO, it.text[k], it.size, Color(colour, a))
	draw_set_transform_matrix(Transform2D.IDENTITY)


static var _plates: Dictionary = {}


static func _plate(fill: Color, edge: Color, radius: int) -> StyleBoxFlat:
	var key := [fill, edge, radius]
	if not _plates.has(key):
		if _plates.size() > 200:
			_plates.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = edge
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(radius)
		sb.corner_detail = 5
		_plates[key] = sb
	return _plates[key]


func _draw_shield(it: Item, a: float) -> void:
	var big := int(it.data["class"]) <= MapSource.SLIP
	var fill := Color("2f5f9e") if big else Color("f6d36f").lerp(Color("6b5830"), painter.night)
	var words := Color.WHITE if big or painter.night > 0.5 else Color("3a3120")
	var r := it.boxes[0].grow(-3.0)
	draw_style_box(_plate(Color(fill, snappedf(a, 0.1)), Color(Color.WHITE if big else fill.darkened(0.25), snappedf(a, 0.1)), int(it.size * 0.3)), r)
	UiKit.write_mid(self, it.font, r.position.x, r.get_center().y, it.text, it.size, Color(words, a), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


func _draw_sign(it: Item, ink: Color, halo: Color, a: float) -> void:
	var sign: Array = SIGNS.get(it.data.get("sign", "landmark"), SIGNS["landmark"])
	draw_sign(self, it.at, it.dot, sign[0], Color(String(sign[1])), a)
	_write(it, ink, halo, a)


## A round sign with an icon on it, as on the map and in its lists.
static func draw_sign(ci: CanvasItem, at: Vector2, r: float, icon: String, colour: Color, a: float = 1.0) -> void:
	ci.draw_circle(at, r + 1.0, Color(0, 0, 0, 0.22 * a), true, -1.0, true)
	ci.draw_circle(at, r, Color(1, 1, 1, a), true, -1.0, true)
	ci.draw_circle(at, r - 1.3, Color(colour, a), true, -1.0, true)
	UiIcons.draw(ci, icon, at, r * 1.32, Color(1, 1, 1, a))
