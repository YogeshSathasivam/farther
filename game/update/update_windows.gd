class_name UpdateWindows
extends RefCounted
## Starts the downloaded installer and leaves the rest to it (tools/packaging/installer.nsi): without a window (/S)
## it waits until the game has closed, unpacks beside the old version, swaps the two folders, and with /RESTART
## starts the game. The folder goes through the environment, where spaces and accents need no quoting.


static func start(setup: String, folder: String, again: bool) -> bool:
	OS.set_environment("FARTHER_FOLDER", folder.replace("/", "\\"))
	return OS.create_process(setup.replace("/", "\\"), arguments(again)) > 0


static func arguments(again: bool) -> PackedStringArray:
	return PackedStringArray(["/S", "/RESTART"]) if again else PackedStringArray(["/S"])
