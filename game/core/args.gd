class_name Args
extends RefCounted
## Command line options after "--", for example:
##   godot --path . -- --scene=track --vehicle=coupe --shots=3,6 --quit=8

static var _parsed: Dictionary = {}
static var _done := false


static func _parse() -> void:
	_done = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var body := a.substr(2)
			var eq := body.find("=")
			if eq >= 0:
				_parsed[body.substr(0, eq)] = body.substr(eq + 1)
			else:
				_parsed[body] = "1"


static func has(key: String) -> bool:
	if not _done:
		_parse()
	return _parsed.has(key)


static func text(key: String, fallback: String = "") -> String:
	if not _done:
		_parse()
	return _parsed.get(key, fallback)


static func number(key: String, fallback: float = 0.0) -> float:
	if not _done:
		_parse()
	return float(_parsed[key]) if _parsed.has(key) else fallback
