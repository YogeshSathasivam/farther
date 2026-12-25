extends Node
## Saves a career over and over, until tools/killed_save.sh ends it hard in the middle of that; then, with --look, says
## what is on file: never nothing, never less than what was last known to be saved, and every part of it as it must be
## after so many credits.
##   --saves=<folder> [--look --least=<credits>]


func _ready() -> void:
	if Args.text("saves") == "" or not Settings.sandbox:
		print("FAILED: it needs --saves=<folder> and --quit")
		get_tree().quit(1)
		return
	if Args.has("look"):
		_look()
		return
	var c := Career.me()
	if c.money == Economy.START_MONEY:
		c.licences.append("taxi")
	elif not c.licences.has("taxi"):
		_say_wrong("the licence is gone")
	# On the main thread and on the other one, as in a drive.
	while true:
		c.earn(1, "Another credit, and some words so that the file is as long as after many jobs")
		if c.money % 2 == 0:
			c.save()
			_say(c.money)
		else:
			c.save_soon()
			c.settle()
			_say(c.money)
		if c.money % 20 == 0:
			await get_tree().process_frame


## What is surely on file goes to a file of its own, at once.
func _say(money: int) -> void:
	var f := FileAccess.open(Args.text("saves").path_join("known-%d" % (money % 2)), FileAccess.WRITE)
	f.store_string("%d\n" % money)
	f.close()


func _say_wrong(what: String) -> void:
	var f := FileAccess.open(Args.text("saves").path_join("wrong"), FileAccess.WRITE)
	f.store_string(what + "\n")
	f.close()


func _look() -> void:
	var folder := Args.text("saves")
	var files: PackedStringArray = []
	for end: String in ["", ".new", ".bak", ".damaged"]:
		var p := folder.path_join("career.json" + end)
		if FileAccess.file_exists(p):
			files.append("%s %d bytes%s" % ["main" if end == "" else end, FileAccess.get_file_as_bytes(p).size(), "" if not Career._read(p).is_empty() else ", not whole"])
	var c := Career.me()
	var least := int(Args.number("least"))
	var n := c.money - Economy.START_MONEY
	var wrong: PackedStringArray = []
	var expect := func(what: String, got: Variant, want: Variant) -> void:
		if str(got) != str(want):
			wrong.append("%s is %s, not %s" % [what, str(got).left(120), str(want).left(120)])
	if c.money < least:
		wrong.append("only %d of %d credits" % [c.money, least])
	if FileAccess.file_exists(folder.path_join("wrong")):
		wrong.append(FileAccess.get_file_as_string(folder.path_join("wrong")).strip_edges())
	expect.call("trouble", c.trouble, "")
	if n == 0 and least == 0:
		expect.call("licences", c.licences, ["car"])
	else:
		var clean := Career.new()
		var made := c._give()
		var want := clean._give()
		for k: String in want:
			if not k in ["money", "licences", "days", "log", "stats", "fresh", "home_seed"]:
				expect.call(k, made[k], want[k])
		expect.call("licences", c.licences, ["car", "taxi"])
		expect.call("lines in the book", c.log.size(), mini(n, Career.LOG_KEPT))
		expect.call("days", c.days.size(), 1)
		expect.call("income of the day", int(c.days[0]["income"]) if c.days.size() > 0 else -1, n)
		expect.call("earned in all", int(c.stat("earned")), n)
	print("%s  %d on file, at least %d was saved; %s%s" % ["ok" if wrong.is_empty() else "FAIL", c.money, least, "; ".join(files), "" if wrong.is_empty() else "  WRONG: " + "; ".join(wrong)])
	get_tree().quit(0 if wrong.is_empty() else 1)
