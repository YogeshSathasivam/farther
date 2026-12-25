extends Node
## Saves a career over and over, until tools/killed_save.sh ends it hard in the middle of that; then, with --look, says
## what is on file: never nothing, never less than what was last known to be saved.
##   --saves=<folder> [--look --least=<credits>]


func _ready() -> void:
	if Args.text("saves") == "" or not Settings.sandbox:
		print("FAILED: it needs --saves=<folder> and --quit")
		get_tree().quit(1)
		return
	var c := Career.me()
	if Args.has("look"):
		var least := int(Args.number("least"))
		var good := c.money >= least and c.licences.has("taxi") and c.log.size() > 0 and c.trouble == ""
		print("%s  %d on file, at least %d was saved, licences %s, %d lines in the book; %s" % ["ok" if good else "FAIL", c.money, least, ", ".join(c.licences), c.log.size(), "the last kept one was in use" if not FileAccess.file_exists(c.path) else c.trouble])
		get_tree().quit(0 if good else 1)
		return
	if not c.licences.has("taxi"):
		c.licences.append("taxi")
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
