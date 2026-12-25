class_name Cargo
extends RefCounted
## What is carried: parcels for cars and vans, loads for a box truck, and full loads for a lorry with a trailer.

## fragile: how quickly it suffers from rough driving, 1 as usual. pay: against the usual. from, to: kinds of place.
const PARCELS := [
	{"name": "a stack of parcels", "fragile": 1.0, "pay": 1.0}, {"name": "flowers for a wedding", "fragile": 2.0, "pay": 1.15}, {"name": "a birthday cake", "fragile": 2.6, "pay": 1.25},
	{"name": "bicycle parts", "fragile": 0.6, "pay": 0.95}, {"name": "medicine for the chemist's", "fragile": 1.2, "pay": 1.15, "urgent": true}, {"name": "books for the library", "fragile": 0.5, "pay": 0.95},
	{"name": "a painting", "fragile": 2.2, "pay": 1.2}, {"name": "fresh bread", "fragile": 1.0, "pay": 1.1, "urgent": true}, {"name": "computer parts", "fragile": 1.6, "pay": 1.1},
	{"name": "a cat on its way home", "fragile": 1.9, "pay": 1.15}, {"name": "tools for a workshop", "fragile": 0.5, "pay": 0.95}, {"name": "glasses for a restaurant", "fragile": 2.4, "pay": 1.2},
	{"name": "seed potatoes", "fragile": 0.5, "pay": 0.95}, {"name": "hot soup for a village fair", "fragile": 1.8, "pay": 1.2, "urgent": true}, {"name": "sacks of coffee", "fragile": 0.5, "pay": 1.0},
]
const VAN_LOADS := [
	{"name": "a wardrobe", "fragile": 1.2, "pay": 1.25}, {"name": "garden furniture", "fragile": 0.8, "pay": 1.2}, {"name": "a piano", "fragile": 2.2, "pay": 1.45}, {"name": "a market stall", "fragile": 0.8, "pay": 1.2},
	{"name": "roof tiles", "fragile": 1.2, "pay": 1.25}, {"name": "paint", "fragile": 0.9, "pay": 1.2}, {"name": "a prize pumpkin", "fragile": 1.8, "pay": 1.35},
]
## tonnes: what is loaded; trailers: which may carry it, "" is a box truck without one.
const LOADS := [
	{"name": "Furniture", "tonnes": [3.0, 9.0], "trailers": ["", "box"], "fragile": 1.0, "pay": 1.0},
	{"name": "Groceries", "tonnes": [3.5, 18.0], "trailers": ["", "box"], "fragile": 0.9, "pay": 1.05, "urgent": true},
	{"name": "Printer paper", "tonnes": [4.0, 22.0], "trailers": ["", "box"], "fragile": 0.5, "pay": 1.0},
	{"name": "Machine parts", "tonnes": [4.0, 20.0], "trailers": ["", "box", "flatbed"], "fragile": 0.7, "pay": 1.05},
	{"name": "Glass panes", "tonnes": [3.0, 14.0], "trailers": ["", "box"], "fragile": 2.4, "pay": 1.3, "kind": "fragile"},
	{"name": "Televisions", "tonnes": [2.5, 11.0], "trailers": ["", "box"], "fragile": 2.0, "pay": 1.22, "kind": "fragile"},
	{"name": "Fresh fish", "tonnes": [3.0, 16.0], "trailers": ["", "box"], "fragile": 0.9, "pay": 1.18, "urgent": true},
	{"name": "Timber", "tonnes": [16.0, 24.0], "trailers": ["flatbed"], "fragile": 0.4, "pay": 1.05},
	{"name": "Steel beams", "tonnes": [20.0, 25.0], "trailers": ["flatbed"], "fragile": 0.3, "pay": 1.14, "kind": "heavy"},
	{"name": "A digger", "tonnes": [19.0, 25.0], "trailers": ["flatbed"], "fragile": 0.6, "pay": 1.22, "kind": "heavy"},
	{"name": "Concrete pipes", "tonnes": [21.0, 25.0], "trailers": ["flatbed"], "fragile": 1.0, "pay": 1.16, "kind": "heavy"},
	{"name": "Hay bales", "tonnes": [8.0, 14.0], "trailers": ["flatbed"], "fragile": 0.3, "pay": 0.98},
	{"name": "Milk", "tonnes": [16.0, 24.0], "trailers": ["tanker"], "fragile": 1.0, "pay": 1.12, "urgent": true},
	{"name": "Heating oil", "tonnes": [17.0, 24.0], "trailers": ["tanker"], "fragile": 1.2, "pay": 1.18, "kind": "heavy"},
	{"name": "Orange juice", "tonnes": [15.0, 23.0], "trailers": ["tanker"], "fragile": 0.9, "pay": 1.1},
	{"name": "A container of toys", "tonnes": [9.0, 17.0], "trailers": ["container"], "fragile": 0.8, "pay": 1.06},
	{"name": "A container of tea", "tonnes": [12.0, 21.0], "trailers": ["container"], "fragile": 0.6, "pay": 1.06},
	{"name": "A container of motorcycles", "tonnes": [10.0, 18.0], "trailers": ["container"], "fragile": 1.6, "pay": 1.2, "kind": "fragile"},
]
const TRAILER_NAMES := {"": "Box truck", "box": "Box trailer", "flatbed": "Flatbed", "tanker": "Tanker", "container": "Container trailer"}
const FULL := 24.5 # tonnes in a full trailer


## A load that a truck (without a trailer) or a lorry (with one) can take.
static func pick(rng: RandomNumberGenerator, with_trailer: bool) -> Dictionary:
	var fits: Array = []
	for l: Dictionary in LOADS:
		var trailers: Array = l["trailers"]
		if (with_trailer and trailers != [""]) or (not with_trailer and trailers.has("")):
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
