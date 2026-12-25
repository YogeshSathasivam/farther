class_name VehicleOptions
extends RefCounted
## Everything a player can change on a vehicle, kept separately for each one.
## Menus build themselves from groups_for(); the model reads the values through get_value().

## Each option: settings key, label, kind ("colour", "choice", "range", "text") and what it offers. "only" or
## "without" name the vehicles it is for or not for.
const GROUPS: Array = [
	{"id": "paint", "name": "Paint", "options": [
		{"key": "drive/paint", "label": "Colour", "kind": "colour", "values": "PAINTS"},
		{"key": "drive/finish", "label": "Finish", "kind": "choice", "values": ["Metallic", "Gloss", "Pearl", "Satin", "Matte", "Chrome"]},
		{"key": "drive/two_tone", "label": "Roof", "kind": "choice", "values": ["Body colour", "Black", "White", "Carbon"], "without": ["camper", "bus", "lorry"]},
		{"key": "drive/stripe", "label": "Second colour", "kind": "colour", "values": "PAINTS", "only": ["camper", "taxi", "bus", "lorry"]},
	]},
	{"id": "wheels", "name": "Wheels", "options": [
		{"key": "drive/rim_style", "label": "Design", "kind": "choice", "values": ["Factory", "Split five", "Mesh", "Turbine", "Deep dish", "Classic"], "without": ["truck", "bus", "lorry"]},
		{"key": "drive/rim_colour", "label": "Rim colour", "kind": "colour", "values": "RIM_COLOURS"},
		{"key": "drive/caliper", "label": "Calipers", "kind": "colour", "values": "CALIPERS", "without": ["classic", "camper", "truck", "bus", "lorry"]},
	]},
	{"id": "body", "name": "Body", "options": [
		{"key": "drive/spoiler", "label": "Rear wing", "kind": "choice", "values": ["Factory", "None", "Lip", "Wing"], "without": ["camper", "truck", "bus", "lorry"]},
		{"key": "drive/tint", "label": "Window tint", "kind": "choice", "values": ["Clear", "Light", "Dark", "Limo"]},
		{"key": "drive/ride_height", "label": "Ride height", "kind": "range", "min": -1.0, "max": 1.0, "step": 0.25, "without": ["bus", "lorry"]},
		{"key": "drive/plate", "label": "Number plate", "kind": "text", "max_length": 8},
	]},
	{"id": "interior", "name": "Interior", "options": [
		{"key": "drive/trim", "label": "Trim", "kind": "colour", "values": "TRIMS"},
	]},
]

const DEFAULTS := {
	"drive/paint": -1, "drive/finish": -1, "drive/two_tone": -1, "drive/stripe": -1, "drive/rim_style": 0, "drive/rim_colour": -1, "drive/caliper": -1,
	"drive/spoiler": 0, "drive/tint": 1, "drive/ride_height": 0.0, "drive/plate": "", "drive/trim": -1,
}

## -1 always means "as it left the factory".
const PAINTS: Array = [
	["Alpine White", Color(0.86, 0.86, 0.84)], ["Silver", Color(0.55, 0.57, 0.6)], ["Graphite", Color(0.12, 0.13, 0.14)], ["Jet Black", Color(0.012, 0.012, 0.015)],
	["Racing Red", Color(0.62, 0.02, 0.02)], ["Ember Orange", Color(0.92, 0.3, 0.01)], ["Signal Yellow", Color(0.92, 0.66, 0.02)], ["Forest Green", Color(0.03, 0.17, 0.07)],
	["Deep Teal", Color(0.01, 0.24, 0.27)], ["Midnight Blue", Color(0.012, 0.05, 0.22)], ["Riviera Blue", Color(0.02, 0.26, 0.62)], ["Plum", Color(0.2, 0.02, 0.15)],
	["Champagne", Color(0.55, 0.46, 0.33)], ["Lime", Color(0.38, 0.72, 0.04)], ["Nardo Grey", Color(0.36, 0.38, 0.39)], ["Copper", Color(0.5, 0.19, 0.07)],
]
const RIM_COLOURS: Array = [["Silver", Color(0.72, 0.73, 0.75)], ["Gunmetal", Color(0.16, 0.165, 0.18)], ["Gloss Black", Color(0.02, 0.02, 0.022)], ["White", Color(0.85, 0.85, 0.84)], ["Bronze", Color(0.4, 0.24, 0.1)], ["Gold", Color(0.72, 0.5, 0.16)], ["Red", Color(0.6, 0.03, 0.03)]]
const CALIPERS: Array = [["Red", Color(0.68, 0.02, 0.015)], ["Yellow", Color(0.9, 0.62, 0.02)], ["Blue", Color(0.03, 0.16, 0.6)], ["Black", Color(0.03, 0.03, 0.032)], ["Silver", Color(0.6, 0.61, 0.63)], ["Orange", Color(0.9, 0.28, 0.01)], ["Green", Color(0.2, 0.62, 0.05)]]
const TRIMS: Array = [["Black", Color(0.022, 0.022, 0.024)], ["Tan", Color(0.36, 0.19, 0.09)], ["Red", Color(0.34, 0.02, 0.02)], ["Cream", Color(0.62, 0.55, 0.44)], ["Grey", Color(0.2, 0.205, 0.215)], ["Blue", Color(0.03, 0.07, 0.2)]]


## The options that mean something for one vehicle, group by group.
static func groups_for(id: String) -> Array:
	var out: Array = []
	for g: Dictionary in GROUPS:
		var kept := g.duplicate()
		kept["options"] = (g["options"] as Array).filter(func(o: Dictionary) -> bool:
			return (not o.has("only") or (o["only"] as Array).has(id)) and not (o.get("without", []) as Array).has(id))
		out.append(kept)
	return out


static func _settings() -> Node:
	# Looked up by name so this file still loads in tools that run without the game's settings.
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Settings")


## The player's choice for one vehicle, or the default.
static func get_value(id: String, key: String) -> Variant:
	var s := _settings()
	return s.call("for_vehicle", id, key) if s != null else DEFAULTS[key]


## The list behind a "colour" option: [[name, Color], ...].
static func colours(list_name: String) -> Array:
	match list_name:
		"PAINTS": return PAINTS
		"RIM_COLOURS": return RIM_COLOURS
		"CALIPERS": return CALIPERS
		"TRIMS": return TRIMS
	return []


## The colour chosen from a list, or the fallback when it is left as the factory made it.
static func colour(id: String, key: String, list: Array, fallback: Color) -> Color:
	var i := int(get_value(id, key))
	return list[i][1] if i >= 0 and i < list.size() else fallback
