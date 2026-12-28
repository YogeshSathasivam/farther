class_name UpdateMac
extends RefCounted
## Puts a downloaded version in the place of this one on a Mac. The new app is copied out of its disk image into a
## hidden folder beside the present one, checked there, and changes places with it as the game's very last act
## (AppSwap), so there is a whole game at every moment. The old one waits in the hidden folder until the new one
## has started, and comes back by itself if that does not happen.
## prepare() takes some seconds and belongs on a thread.

const HOLD := ".Farther-update"

## After the game has closed: starts it again, and puts the old one back if the new one never gets as far as
## its first moments. Everything it needs comes as arguments, so no name can be mistaken for a command.
const HELPER := """
exec </dev/null >/dev/null 2>&1
pid=$1; app=$2; old=$3; note=$4; started=$5
n=0
while kill -0 "$pid" 2>/dev/null; do
	n=$((n+1)); [ "$n" -gt 600 ] && exit 1
	sleep 0.1
done
if [ "$(cat "$note" 2>/dev/null)" != 0 ]; then exec /usr/bin/open -n "$app"; fi
/usr/bin/open -n -W "$app" &
opened=$!
while kill -0 "$opened" 2>/dev/null; do
	if [ -e "$started" ]; then kill "$opened" 2>/dev/null; exit 0; fi
	sleep 0.3
done
[ -e "$started" ] && exit 0
if mv "$app" "$old.new"; then
	if mv "$old" "$app"; then /usr/bin/open -n "$app"; else mv "$old.new" "$app"; fi
fi
"""


static func hold_of(app: String) -> String:
	return app.get_base_dir().path_join(HOLD)


static func staged(app: String) -> String:
	return hold_of(app).path_join(app.get_file())


## Runs a program and waits: its exit code and what it wrote. Not with OS.execute(), which builds a line for a shell
## out of the arguments, so that a dollar sign or a quote in the name of a folder would do things.
static func _ask(program: String, args: PackedStringArray, from: String) -> Array:
	var p := OS.execute_with_pipe(program, args)
	if p.is_empty():
		return [-1, ""]
	var pipe: FileAccess = p[from]
	var all := PackedByteArray()
	while true:
		var piece := pipe.get_buffer(4096)
		if piece.is_empty():
			break
		all.append_array(piece)
	var pid: int = p["pid"]
	while OS.is_process_running(pid):
		OS.delay_msec(2)
	return [OS.get_process_exit_code(pid), all.get_string_from_utf8()]


static func _run(program: String, args: PackedStringArray) -> int:
	return int(_ask(program, args, "stdio")[0])


## What a program writes, or "" when it fails.
static func _words(program: String, args: PackedStringArray, from: String = "stdio") -> String:
	var said := _ask(program, args, from)
	return String(said[1]) if int(said[0]) == 0 else ""


## Takes the hidden folder away, with the old app or a half-made copy in it.
static func clear(app: String) -> void:
	var hold := hold_of(app)
	if app == "" or hold.get_file() != HOLD:
		return
	if DirAccess.dir_exists_absolute(hold) or FileAccess.file_exists(hold):
		_run("/bin/rm", ["-rf", hold])


## Makes everything ready beside the present app. Returns "" or what went wrong, for the player.
static func prepare(image: String, version: String, app: String, work: String) -> String:
	var disk := work.path_join("disk")
	clear(app)
	if DirAccess.make_dir_recursive_absolute(hold_of(app)) != OK or not AppSwap.possible_in(hold_of(app)):
		clear(app)
		return "Farther may not change the folder it is in."
	let_go(work)
	DirAccess.make_dir_recursive_absolute(disk)
	if _run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk, image]) != 0:
		clear(app)
		return "The downloaded disk image could not be opened."
	var problem := _copy(disk.path_join("Farther.app"), app)
	let_go(work)
	if problem == "":
		problem = check(staged(app), app, version)
	if problem == "" and not AppSwap.settle(staged(app)):
		problem = "The new version could not be written to the disk."
	if problem != "":
		clear(app)
	return problem


## Closes the disk image if it is open, also one from a time that broke off.
static func let_go(work: String) -> void:
	var disk := work.path_join("disk")
	if not DirAccess.dir_exists_absolute(disk): # it is there only while an image is open
		return
	if _run("/usr/bin/hdiutil", ["detach", disk]) != 0:
		_run("/usr/bin/hdiutil", ["detach", "-force", disk])
	DirAccess.remove_absolute(disk) # only when empty, so never the image's own files


static func _copy(from: String, app: String) -> String:
	var up := DirAccess.open(from.get_base_dir())
	if up == null or not up.dir_exists(from.get_file()) or up.is_link(from.get_file()):
		return "The downloaded disk image has no game in it."
	var needs := _words("/usr/bin/du", ["-sk", from]).get_slice("\t", 0).to_int() * 1024
	var there := DirAccess.open(hold_of(app))
	if there == null or there.get_space_left() < needs + 200_000_000:
		return "There is not enough room on the disk for the new version."
	# ditto keeps everything as it is, marks the system has put on the files included.
	if _run("/usr/bin/ditto", [from, staged(app)]) != 0:
		return "The new version could not be written to the disk."
	return ""


static func _info(app: String, key: String) -> String:
	return _words("/usr/bin/plutil", ["-extract", key, "raw", "-o", "-", app.path_join("Contents/Info.plist")]).strip_edges()


## The paid Apple team an app is signed by, or "" when it has none.
static func team(app: String) -> String:
	for line in _words("/usr/bin/codesign", ["-dv", app], "stderr").split("\n"):
		if line.begins_with("TeamIdentifier="):
			var t := line.get_slice("=", 1).strip_edges()
			return "" if t == "not set" else t
	return ""


## Whether an app is the version it should be, the same game as the present one, whole, and able to run here.
static func check(new_app: String, present: String, version: String) -> String:
	var id := _info(present, "CFBundleIdentifier")
	if id == "" or _info(new_app, "CFBundleIdentifier") != id or _info(new_app, "CFBundleShortVersionString") != version:
		return "The downloaded disk image has something else in it."
	var args := PackedStringArray(["--verify", "--deep", "--strict"])
	var from := team(present)
	if from != "": # once a game is signed by its maker, only the same maker can replace it
		args.append("-R=anchor apple generic and certificate leaf[subject.OU] = \"%s\"" % from)
	args.append(new_app)
	if _run("/usr/bin/codesign", args) != 0:
		return "The new version is damaged or was changed by somebody."
	var arch := "arm64" if OS.has_feature("arm64") else "x86_64"
	var least := _info(new_app, "LSMinimumSystemVersionByArchitecture." + arch)
	if least == "":
		least = _info(new_app, "LSMinimumSystemVersion")
	if least != "" and _system_older(OS.get_version(), least):
		return "The new version needs macOS %s or later." % least
	return ""


static func _system_older(have: String, need: String) -> bool:
	for i in 2:
		var a := have.get_slice(".", i).to_int() if have.get_slice_count(".") > i else 0
		var b := need.get_slice(".", i).to_int() if need.get_slice_count(".") > i else 0
		if a != b:
			return a < b
	return false


## The last step, just before the game closes. again starts the game when it is done.
static func arm(app: String, started: String, again: bool) -> bool:
	var note := hold_of(app).path_join("swapped")
	DirAccess.remove_absolute(started)
	if again and OS.create_process("/bin/sh", ["-c", HELPER, "farther-update", str(OS.get_process_id()), app, staged(app), note, started]) <= 0:
		return false
	AppSwap.swap_at_end(staged(app), app, note)
	return true
