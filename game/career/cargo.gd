class_name Cargo
extends RefCounted
## What is carried: parcels for cars and vans, loads for a box truck, and full loads for a lorry with a trailer.

## fragile: how quickly it suffers from rough driving, 1 as usual. pay: against the usual. from, to: kinds of place.
const PARCELS := [
	{"name": "a stack of parcels", "fragile": 1.0, "pay": 1.0}, {"name": "bicycle parts", "fragile": 0.6, "pay": 0.97}, {"name": "books for the library", "fragile": 0.5, "pay": 0.97},
	{"name": "computer parts", "fragile": 1.6, "pay": 1.05}, {"name": "tools for a workshop", "fragile": 0.5, "pay": 0.97}, {"name": "seed potatoes", "fragile": 0.5, "pay": 0.97},
	{"name": "sacks of coffee", "fragile": 0.5, "pay": 1.0}, {"name": "a mended pair of boots", "fragile": 0.4, "pay": 0.97}, {"name": "balls of wool", "fragile": 0.2, "pay": 0.97}, {"name": "a very old radio", "fragile": 1.5, "pay": 1.05},
]
const VAN_LOADS := [
	{"name": "a wardrobe", "fragile": 1.2, "pay": 1.25}, {"name": "garden furniture", "fragile": 0.8, "pay": 1.2}, {"name": "a piano", "fragile": 2.2, "pay": 1.45}, {"name": "a market stall", "fragile": 0.8, "pay": 1.2},
	{"name": "roof tiles", "fragile": 1.2, "pay": 1.25}, {"name": "paint", "fragile": 0.9, "pay": 1.2}, {"name": "a prize pumpkin", "fragile": 1.8, "pay": 1.35},
]
## tonnes: what is loaded; cold: it has to be kept cold; door: shops and cafés take it too; trailers: which may carry it, "" is a box truck without one.
const LOADS := [
	{"name": "Furniture", "tonnes": [3.0, 9.0], "trailers": ["", "box"], "fragile": 1.0, "pay": 1.0, "door": true},
	{"name": "Groceries", "tonnes": [3.5, 18.0], "trailers": ["", "box"], "fragile": 0.9, "pay": 1.05, "cold": true, "door": true},
	{"name": "Printer paper", "tonnes": [4.0, 22.0], "trailers": ["", "box"], "fragile": 0.5, "pay": 1.0},
	{"name": "Machine parts", "tonnes": [4.0, 20.0], "trailers": ["", "box", "flatbed"], "fragile": 0.7, "pay": 1.05},
	{"name": "Glass panes", "tonnes": [3.0, 14.0], "trailers": ["", "box"], "fragile": 2.4, "pay": 1.3, "kind": "fragile"},
	{"name": "Televisions", "tonnes": [2.5, 11.0], "trailers": ["", "box"], "fragile": 2.0, "pay": 1.22, "kind": "fragile", "door": true},
	{"name": "Fresh fish", "tonnes": [3.0, 16.0], "trailers": ["", "box"], "fragile": 0.9, "pay": 1.18, "cold": true, "door": true},
	{"name": "Ice cream", "tonnes": [3.0, 14.0], "trailers": ["", "box"], "fragile": 0.9, "pay": 1.16, "cold": true, "door": true},
	{"name": "Mountain cheese", "tonnes": [3.0, 15.0], "trailers": ["", "box"], "fragile": 0.7, "pay": 1.12, "cold": true, "door": true},
	{"name": "Porcelain", "tonnes": [2.5, 12.0], "trailers": ["", "box"], "fragile": 2.3, "pay": 1.26, "kind": "fragile", "door": true},
	{"name": "Timber", "tonnes": [16.0, 24.0], "trailers": ["flatbed"], "fragile": 0.4, "pay": 1.05},
	{"name": "Steel beams", "tonnes": [20.0, 25.0], "trailers": ["flatbed"], "fragile": 0.3, "pay": 1.14, "kind": "heavy"},
	{"name": "A digger", "tonnes": [19.0, 25.0], "trailers": ["flatbed"], "fragile": 0.6, "pay": 1.22, "kind": "heavy"},
	{"name": "Concrete pipes", "tonnes": [21.0, 25.0], "trailers": ["flatbed"], "fragile": 1.0, "pay": 1.16, "kind": "heavy"},
	{"name": "Hay bales", "tonnes": [8.0, 14.0], "trailers": ["flatbed"], "fragile": 0.3, "pay": 0.98},
	{"name": "Milk", "tonnes": [16.0, 24.0], "trailers": ["tanker"], "fragile": 1.0, "pay": 1.12, "cold": true},
	{"name": "Heating oil", "tonnes": [17.0, 24.0], "trailers": ["tanker"], "fragile": 1.2, "pay": 1.18, "kind": "heavy"},
	{"name": "Orange juice", "tonnes": [15.0, 23.0], "trailers": ["tanker"], "fragile": 0.9, "pay": 1.1},
	{"name": "A container of toys", "tonnes": [9.0, 17.0], "trailers": ["container"], "fragile": 0.8, "pay": 1.06},
	{"name": "A container of tea", "tonnes": [12.0, 21.0], "trailers": ["container"], "fragile": 0.6, "pay": 1.06},
	{"name": "A container of motorcycles", "tonnes": [10.0, 18.0], "trailers": ["container"], "fragile": 1.6, "pay": 1.2, "kind": "fragile"},
]
const TRAILER_NAMES := {"": "Box truck", "box": "Box trailer", "flatbed": "Flatbed", "tanker": "Tanker", "container": "Container trailer"}
const FULL := 24.5 # tonnes in a full trailer


## What a kind of delivery carries: {name, fragile, pay}.
const BY_KIND := {
	"fragile": [{"name": "a birthday cake", "fragile": 2.6, "pay": 1.04}, {"name": "a painting", "fragile": 2.2, "pay": 1.0}, {"name": "glasses for a restaurant", "fragile": 2.4, "pay": 1.0}, {"name": "a cat on its way home", "fragile": 1.9, "pay": 0.96}, {"name": "an old violin", "fragile": 2.3, "pay": 1.02}, {"name": "a ship in a bottle", "fragile": 2.8, "pay": 1.05}, {"name": "two dozen eggs", "fragile": 2.7, "pay": 1.0}],
	"urgent": [{"name": "medicine for the chemist's", "fragile": 1.2, "pay": 1.0}, {"name": "a forgotten passport", "fragile": 0.3, "pay": 1.0}, {"name": "a spare part for a tractor", "fragile": 0.5, "pay": 1.0}, {"name": "the ring for a wedding", "fragile": 0.5, "pay": 1.05}, {"name": "the notes for a concert", "fragile": 0.4, "pay": 1.0}],
	"round": [{"name": "parcels", "fragile": 1.0, "pay": 1.0}, {"name": "newspapers", "fragile": 0.4, "pay": 0.97}, {"name": "library books", "fragile": 0.5, "pay": 0.97}, {"name": "invitations to a fair", "fragile": 0.4, "pay": 0.98}, {"name": "boxes of vegetables", "fragile": 0.9, "pay": 1.0}],
	"food": [{"name": "hot soup", "fragile": 1.8, "pay": 1.0}, {"name": "pizza", "fragile": 1.3, "pay": 1.0}, {"name": "dumplings", "fragile": 1.0, "pay": 1.0}, {"name": "a pot of curry", "fragile": 1.7, "pay": 1.0}, {"name": "fish and potatoes", "fragile": 1.1, "pay": 1.0}],
	"flowers": [{"name": "the bride's flowers", "fragile": 2.2, "pay": 1.0}, {"name": "flowers for the tables", "fragile": 1.9, "pay": 1.0}, {"name": "an arch of roses", "fragile": 2.3, "pay": 1.05}],
	"supplies": [{"name": "fresh bread", "fragile": 1.0, "pay": 1.0}, {"name": "milk and butter", "fragile": 1.1, "pay": 1.0}, {"name": "fruit and vegetables", "fragile": 1.2, "pay": 1.0}],
	"van": VAN_LOADS,
	"move": [{"name": "the last boxes and a sofa", "fragile": 1.3, "pay": 1.0}, {"name": "a kitchen table and eight chairs", "fragile": 1.2, "pay": 1.0}, {"name": "a grandfather clock and forty boxes", "fragile": 1.7, "pay": 1.05}],
}


static func draw(rng: RandomNumberGenerator, kind: String) -> Dictionary:
	var list: Array = BY_KIND.get(kind, PARCELS)
	return list[rng.randi() % list.size()]


## A load that a truck (without a trailer) or a lorry (with one) can take.
static func pick(rng: RandomNumberGenerator, kind: String, with_trailer: bool) -> Dictionary:
	var fits: Array = []
	for l: Dictionary in LOADS:
		var trailers: Array = l["trailers"]
		if not ((with_trailer and trailers != [""]) or (not with_trailer and trailers.has(""))):
			continue
		var cold := bool(l.get("cold", false))
		var sort := String(l.get("kind", ""))
		var good := not cold and sort == ""
		match kind:
			"chilled", "trailer_cold":
				good = cold
			"glass":
				good = sort == "fragile"
			"heavy":
				good = sort == "heavy"
			"shops":
				good = bool(l.get("door", false)) and sort == ""
			"haul":
				good = not cold
			"trailer":
				good = not cold and sort != "heavy"
		if good:
			fits.append(l)
	var load: Dictionary = (fits[rng.randi() % fits.size()] as Dictionary).duplicate()
	var kinds: Array = (load["trailers"] as Array).filter(func(t: String) -> bool: return (t != "") == with_trailer)
	load["trailer"] = kinds[rng.randi() % kinds.size()]
	var from := float(load["tonnes"][0])
	var to := minf(float(load["tonnes"][1]), 5.5 if not with_trailer else FULL)
	if with_trailer:
		from = lerpf(from, to, 0.35)
	load["weight"] = snappedf(rng.randf_range(minf(from, to), to), 0.5)
	return load
