extends SceneTree
## Replacing an app on a Mac, tried with small stand-in apps in a temporary folder: the swap itself, a new version
## that will not start, and disk images with the wrong, a damaged or a foreign app inside. On other systems it passes.
##   godot --headless --path . -s tests/update_mac_test.gd

var failures := 0
var work := OS.get_cache_dir().path_join("farther-update-mac-%d" % OS.get_process_id())
var app := work.path_join("a \"place\" of $HOME's `own` é/Farther.app") # any name must do
var started := work.path_join("started")


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--child="): # a game that closes with an update waiting
			var parts := a.trim_prefix("--child=").split("|")
			print("armed: ", UpdateMac.arm(parts[0], parts[1], parts[2] == "again"))
			quit()
			return
	if OS.get_name() == "macOS":
		_run()
	print("update mac test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func sh(script: String, args: PackedStringArray = []) -> String:
	var all := PackedStringArray(["-c", "(\n%s\n) 2>&1 || echo failed" % script, "sh"])
	all.append_array(args)
	return UpdateMac._words("/bin/sh", all).strip_edges()


## A small program that says it has started, as the game does, or stops at once when it is a broken one.
func make_app(path: String, version: String, id: String = "io.github.farther.stand-in", broken: bool = false) -> void:
	sh("""
mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
cat > "$1/Contents/Info.plist" <<END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$3</string><key>CFBundleExecutable</key><string>Farther</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$2</string><key>LSBackgroundOnly</key><true/></dict></plist>
END
echo "words of $2" > "$1/Contents/Resources/words.txt"
if [ "$4" = 1 ]; then body='return 1;'; else body='FILE *f = fopen(STARTED, "a"); fprintf(f, VERSION); fclose(f); sleep(1); return 0;'; fi
printf '#include <stdio.h>\\n#include <unistd.h>\\nint main() { %s }\\n' "$body" > "$1.c"
clang -DSTARTED="\\"$5\\"" -DVERSION="\\"$2\\"" -o "$1/Contents/MacOS/Farther" "$1.c" && rm "$1.c"
codesign -s - --force "$1" 2>&1
""", [path, version, id, "1" if broken else "0", started])


func make_image(name: String, version: String, id: String = "io.github.farther.stand-in", broken: bool = false, spoil: String = "") -> String:
	var folder := work.path_join(name)
	make_app(folder.path_join("Farther.app"), version, id, broken)
	if spoil != "":
		sh(spoil, [folder.path_join("Farther.app")])
	var image := work.path_join(name + ".dmg")
	sh("hdiutil create -quiet -fs HFS+ -format UDZO -volname Farther -srcfolder \"$1\" \"$2\"", [folder, image])
	return image


func version_of(path: String) -> String:
	return sh("plutil -extract CFBundleShortVersionString raw -o - \"$1/Contents/Info.plist\"", [path])


func fresh() -> void:
	UpdateMac.clear(app)
	sh("rm -rf \"$1\" \"$2\"", [app.get_base_dir(), started])
	make_app(app, "1.0.0")


## Another copy of the game that closes with the update waiting, as the real one does.
func close_with_update(again: bool) -> String:
	return UpdateMac._words(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "tests/update_mac_test.gd", "--", "--child=%s|%s|%s" % [app, started, "again" if again else "stay"]])


func wait_for(what: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not what.call():
		if Time.get_ticks_msec() > end:
			return false
		OS.delay_msec(100)
	return true


func text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(work)
	fresh()
	check(version_of(app) == "1.0.0" and AppSwap.may_replace(app), "a stand-in app is in place")
	var good := make_image("good", "1.0.1")

	# The right one, closing without starting again.
	check(UpdateMac.prepare(good, "1.0.1", app, work) == "", "the new version is made ready beside it")
	check(version_of(app) == "1.0.0" and version_of(UpdateMac.staged(app)) == "1.0.1", "and the present one is not touched")
	check(not DirAccess.dir_exists_absolute(work.path_join("disk/Farther.app")), "the disk image is closed again")
	var said := close_with_update(false)
	check(said.contains("armed: true") and version_of(app) == "1.0.1" and version_of(UpdateMac.staged(app)) == "1.0.0", "they change places as the game closes, and the old one is kept")
	check(sh("codesign --verify --deep --strict \"$1\"", [app]) == "", "the new one is whole")
	check(not FileAccess.file_exists(started), "and is not started when the player only wanted to close the game")
	UpdateMac.clear(app)
	check(not DirAccess.dir_exists_absolute(UpdateMac.hold_of(app)) and version_of(app) == "1.0.1", "the old one is taken away later")

	# The right one, starting again.
	fresh()
	UpdateMac.prepare(good, "1.0.1", app, work)
	close_with_update(true)
	check(wait_for(func() -> bool: return text(started) == "1.0.1", 30.0), "or the new version starts by itself")
	OS.delay_msec(800)
	check(version_of(app) == "1.0.1", "and stays")

	# One that will not start.
	fresh()
	var broken := make_image("broken", "1.0.2", "io.github.farther.stand-in", true)
	check(UpdateMac.prepare(broken, "1.0.2", app, work) == "", "a new version that will not start is put in place")
	close_with_update(true)
	check(wait_for(func() -> bool: return version_of(app) == "1.0.0" and text(started) == "1.0.0", 40.0), "and the old one comes back by itself and starts")

	# A game that is killed before it has closed.
	fresh()
	UpdateMac.prepare(good, "1.0.1", app, work)
	AppSwap.swap_at_end(UpdateMac.staged(app), app, UpdateMac.hold_of(app).path_join("swapped"))
	AppSwap.swap_at_end("", "", "")
	check(version_of(app) == "1.0.0", "nothing changes before the very end")
	UpdateMac.clear(app)

	DirAccess.make_dir_recursive_absolute(work.path_join("disk"))
	sh("hdiutil attach -readonly -nobrowse -noautoopen -mountpoint \"$2\" \"$1\"", [good, work.path_join("disk")])
	var was_open := DirAccess.dir_exists_absolute(work.path_join("disk/Farther.app"))
	UpdateMac.let_go(work)
	check(was_open and not DirAccess.dir_exists_absolute(work.path_join("disk")), "a disk image it left open is closed at the next start")

	# What must not get in.
	check(UpdateMac.prepare(good, "1.0.7", app, work).contains("something else"), "another version than the one offered is refused")
	check(UpdateMac.prepare(make_image("foreign", "1.0.1", "com.example.other"), "1.0.1", app, work).contains("something else"), "another program is refused")
	check(UpdateMac.prepare(make_image("spoilt", "1.0.1", "io.github.farther.stand-in", false, "echo more >> \"$1/Contents/Resources/words.txt\""), "1.0.1", app, work).contains("damaged"), "one that was changed after it was signed is refused")
	check(UpdateMac.prepare(make_image("link", "1.0.1", "io.github.farther.stand-in", false, "mv \"$1\" \"$1.real\"; ln -s /System/Applications/Calculator.app \"$1\""), "1.0.1", app, work).contains("no game"), "a link in place of the app is refused")
	FileAccess.open(work.path_join("junk.dmg"), FileAccess.WRITE).store_string("junk")
	check(UpdateMac.prepare(work.path_join("junk.dmg"), "1.0.1", app, work).contains("could not be opened"), "a file that is no disk image is refused")
	check(version_of(app) == "1.0.0" and not DirAccess.dir_exists_absolute(UpdateMac.hold_of(app)), "and each time everything is as it was")
	sh("chmod 555 \"$1\"", [app.get_base_dir()])
	check(not AppSwap.may_replace(app) and UpdateMac.prepare(good, "1.0.1", app, work).contains("may not change"), "a folder that cannot be written to is left alone")
	sh("chmod 755 \"$1\"", [app.get_base_dir()])

	# A mark the system has put on the download stays on what comes out of it.
	sh("xattr -w com.apple.quarantine '0081;00000000;Test;' \"$1\"", [good])
	UpdateMac.prepare(good, "1.0.1", app, work)
	check(sh("xattr -p com.apple.quarantine \"$1\"", [UpdateMac.staged(app)]).begins_with("0"), "the system's quarantine mark is not taken off")
	sh("xattr -d com.apple.quarantine \"$1\"", [good])

	# Losing power at any moment: at no time is there no game, or half of one.
	fresh()
	UpdateMac.prepare(good, "1.0.1", app, work)
	var swapper := Thread.new()
	swapper.start(_swap_often.bind(UpdateMac.staged(app), app))
	var missing := 0
	var looks := 0
	while swapper.is_alive():
		looks += 1
		if not text(app.path_join("Contents/Info.plist")).contains("</plist>"):
			missing += 1
	var bad: int = swapper.wait_to_finish()
	check(missing == 0 and bad == 0 and looks > 200, "looked %d times during 300 swaps, and a whole app was there every time but %d" % [looks, missing])
	sh("rm -rf \"$1\"", [work])


func _swap_often(a: String, b: String) -> int:
	var bad := 0
	for i in 300:
		if AppSwap.swap(a, b) != 0:
			bad += 1
	return bad
