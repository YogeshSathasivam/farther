class_name PlaceNames
extends RefCounted
## Names for settlements, made from the world number and where they are, so a
## place is called the same thing every time it is visited.

const STARTS := ["Ash", "Bar", "Bel", "Bren", "Cal", "Car", "Dun", "El", "Fen", "Gar", "Hal", "Har", "Kel", "Lan", "Mar", "Mor", "Nor", "Oak", "Pen", "Ran", "Ros", "Sal", "Stan", "Tor", "Wen", "Wil", "Ald", "Thorn", "Mel", "Ever", "Cor", "Lin", "Hol", "Wes", "Ful", "Red", "Whit", "Black", "Green", "Long"]
const MIDS := ["", "", "", "a", "e", "i", "en", "ing", "er", "ow", "ar", "an"]
const ENDS := ["ton", "ham", "ford", "by", "wick", "ley", "mere", "stead", "worth", "field", "bridge", "dale", "combe", "well", "wood", "moor", "port", "gate", "holt", "cross", "hurst", "den", "ness", "thorpe"]
const KINDS := ["junction", "village", "town", "city", "landmark"]


static func name_for(world_seed: int, cell: Vector2i) -> String:
	var h := hash(Vector3i(world_seed, cell.x * 7919 + 13, cell.y * 104729 + 71))
	var a: String = STARTS[posmod(h, STARTS.size())]
	var b: String = MIDS[posmod(h / 41, MIDS.size())]
	var c: String = ENDS[posmod(h / 1009, ENDS.size())]
	# Avoid doubled letters across the joins, like "Fenning" becoming "Fenningg".
	if b != "" and a.ends_with(b.substr(0, 1)) and b.length() > 1:
		b = b.substr(1)
	if c.begins_with((a + b).right(1)):
		c = c.substr(1)
	return a + b + c


## "Ashford Quarry". An airfield, a quarry or a circuit is known by the road it stands on.
static func landmark(world_seed: int, key: Vector3i, kind: int) -> String:
	var kinds := {1: "Airfield", 2: "Quarry", 3: "Circuit"}
	return "%s %s" % [name_for(world_seed + 977, Vector2i(key.x * 5 + key.z, key.y)), kinds.get(kind, "Landmark")]


## The name of a small place beside a road: "Ashford Light", "The Marwick Stones".
static func spot(world_seed: int, number: int, kind: int) -> String:
	var a := name_for(world_seed + 4099, Vector2i(number & 0x7fffffff, (number >> 31) & 0x7fffffff))
	var forms: Array = {10: ["%s View", "%s Lookout", "%s Heights"], 11: ["%s Light", "%s Point Lighthouse"], 12: ["%s Chapel", "Old %s Chapel"], 13: ["%s Castle", "Castle %s", "%s Keep"], 14: ["The %s Stones", "%s Ring"], 15: ["Cafe %s", "The %s Kettle", "%s Roadside Cafe"], 16: ["%s Wind Farm"], 17: ["%s Mast", "%s Hill Transmitter"]}.get(kind, ["%s"])
	return String(forms[posmod(number / 7, forms.size())]) % a


## "the village of Ashford".
static func full(world_seed: int, cell: Vector2i, type: int) -> String:
	return "the %s of %s" % [KINDS[clampi(type, 0, 4)], name_for(world_seed, cell)]
