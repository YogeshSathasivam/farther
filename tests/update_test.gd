extends Node
## The updater against a stand-in release page on this computer: which versions it offers, what it refuses, downloads
## that break off, are slow or damaged, and the window from the title to a file that is ready. Installs nothing.
##   godot --headless --fixed-fps 60 --path . res://tests/update_test.tscn

const Pace := preload("res://tests/pace.gd")
const Server := preload("res://tests/update_server.gd")
const FILE := "Farther-9.0.1-macos-universal.dmg"

var failures := 0
var server := Server.new()
var folder := OS.get_cache_dir().path_join("farther-update-test-%d" % OS.get_process_id())
var main: Node


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func wait(frames: int = 20) -> void:
	for i in frames:
		await get_tree().process_frame


## Until something is so, in real time.
func until(what: Callable, seconds: float = 10.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not what.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
		OS.delay_msec(2)
	return true


func press(action: String) -> void:
	UiNav.press(action)
	await wait(12)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	check(server.start(), "the stand-in release page is up")
	_versions()
	_answers()
	_notes()
	_addresses()
	_places()
	_fetching()
	_certificates()
	await _window()
	server.stop()
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))
	DirAccess.remove_absolute(folder)
	print("update test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _versions() -> void:
	var right := true
	for t: Array in [["2.0.0", "1.9.9", 1], ["2.0.10", "2.0.9", 1], ["v2.1.0", "2.0.99", 1], ["1.0.0", "2.0.0", -1], ["2.0.0", "v2.0.0", 0], ["10.0.0", "9.9.9", 1], ["2.0", "1.0.0", 0], ["2.0.0-beta", "1.0.0", 0], ["", "1.0.0", 0], ["2.0.-1", "1.0.0", 0], ["2.0.99999999999", "1.0.0", 0]]:
		right = right and UpdateRules.compare(t[0], t[1]) == t[2]
	check(right, "versions are compared as numbers, and odd ones count for nothing")


func _release(more: Dictionary = {}) -> String:
	server.publish("9.0.1", FILE, "x".repeat(70000).to_utf8_buffer(), "## Changes\n- One thing\n", more)
	return (server.answers["/latest"]["body"] as PackedByteArray).get_string_from_utf8()


func _answers() -> void:
	var good := UpdateRules.read_release(_release(), "2.0.0", "dmg")
	check(good["state"] == "new" and good["version"] == "9.0.1" and good["file"] == FILE and good["size"] == 70000 and good["news"] == PackedStringArray(["One thing"]), "a newer release is read")
	var none := [_release({"tag_name": "v2.0.0"}), _release({"tag_name": "v1.9.0"}), _release({"draft": true}), _release({"prerelease": true}), _release({"assets": []}), _release({"assets": "none"})]
	var all_none := true
	for t: String in none:
		all_none = all_none and UpdateRules.read_release(t, "2.0.0", "dmg")["state"] == "none"
	check(all_none, "the same, an older, a draft, a trial version or one without a file for this computer is no update")
	check(UpdateRules.read_release(_release(), "2.0.0", "setup")["state"] == "none", "and neither is a file for another system")
	var bad := ["", "nonsense", "[]", "null", "12", "{\"tag_name\": 3}", "{}", _release({"tag_name": "../../v9.0.1"}), _release({"tag_name": "9.0.1"}), _release({"assets": [{"name": FILE, "size": -5}]}), _release({"assets": [{"name": FILE, "size": "big"}]}), _release({"assets": [{"name": FILE, "size": 9e15}]})]
	var all_bad := true
	for t: String in bad:
		all_bad = all_bad and UpdateRules.read_release(t, "2.0.0", "dmg")["state"] == "bad"
	check(all_bad, "nonsense is known for what it is")
	var a := "a".repeat(64)
	check(UpdateRules.sum_for("%s  other\n%s  %s\n" % ["b".repeat(64), a, FILE], FILE) == a and UpdateRules.sum_for("%s *%s\r\n" % [a, FILE], FILE) == a, "the checksum list is read")
	check(UpdateRules.sum_for("%s  x%s\n" % [a, FILE], FILE) == "" and UpdateRules.sum_for("%s  %s\n%s  %s\n" % [a, FILE, "b".repeat(64), FILE], FILE) == "" and UpdateRules.sum_for("%s  %s" % ["z".repeat(64), FILE], FILE) == "", "and one that is missing, double or broken is not taken")
	check(UpdateRules.outcome("9.0.1", "2.0.0") == "failed" and UpdateRules.outcome("9.0.1", "9.0.1") == "done" and UpdateRules.outcome("9.0.1", "9.0.2") == "done" and UpdateRules.outcome("", "2.0.0") == "", "it knows afterwards whether an update went in")


func _notes() -> void:
	var real := "Words.\n\n| | Download |\n|---|---|\n\n## Changes\n\n#### Added\n\n- A **garage** with [paint](https://x.example) and\n  more on the next line.\n- See https://evil.example now\n\n## What's Changed\n* Fix it by @someone in https://github.com/a/b/pull/1\n"
	check(UpdateRules.news(real) == PackedStringArray(["A garage with paint and more on the next line.", "See now"]), "news is the points under the changes, in plain words")
	check(UpdateRules.news("## What's Changed\n* Fix it by @someone in https://github.com/a/b/pull/1\n\n## New Contributors\n* @x made their first") == PackedStringArray(["Fix it"]), "GitHub's own list of changes will do too")
	var nasty := UpdateRules.news("## Changes\n- <img src=x onerror=1>[url=file:///etc]go[/url] \u202Etxt.exe\u0007 `rm`\n- " + "word ".repeat(200000))
	check(nasty.size() == 2 and nasty[0] == "[url=file:///etc]go[/url] txt.exe rm" and nasty[1].length() <= UpdateRules.NEWS_LONG + 1 and nasty[1].ends_with("…"), "tags, hidden letters and endless lines are taken out or cut")
	var began := Time.get_ticks_msec()
	var many := UpdateRules.news("## Changes\n" + "- point\n".repeat(200000))
	check(many.size() == UpdateRules.NEWS_LINES and Time.get_ticks_msec() - began < 500 * Pace.of_machine(), "a huge text gives a few lines, soon (%d ms)" % (Time.get_ticks_msec() - began))
	check(UpdateRules.news("").is_empty() and UpdateRules.news("Only words").is_empty(), "and no list is fine")


func _addresses() -> void:
	var yes := [UpdateRules.LATEST, UpdateRules.file_url("9.0.1", FILE), "https://release-assets.githubusercontent.com/a?b=c&d=%2F", "https://objects.githubusercontent.com/x"]
	var no := ["http://github.com/x", "https://github.com.evil.example/x", "https://evilgithub.com/x", "https://github.com@evil.example/x", "https://evil.example/github.com", "https://github.com:8443/x", "ftp://github.com/x", "file:///etc/passwd", "https://xgithubusercontent.com/x", "https://github.com\\@evil.example/", "", "https://github.com/a b"]
	var right := true
	for u: String in yes:
		right = right and UpdateRules.allowed(u)
	for u: String in no:
		if UpdateRules.allowed(u):
			print("     let through: ", u)
			right = false
	check(right, "only GitHub's own machines, only encrypted")
	var given := PackedStringArray(["--update-from=http://127.0.0.1:99"])
	check(UpdateRules.test_base(given, true) == "http://127.0.0.1:99" and UpdateRules.test_base(given, false) == "", "the game that players get knows no other release page")
	check(UpdateRules.test_base(["--update-from=http://192.168.0.1"], true) == "" and UpdateRules.test_base(["--update-from=http://127.0.0.1@evil.example"], true) == "", "and trial copies only one on this computer")
	var run := func(editor: bool, debug: bool, headless: bool, automated: bool, options: bool, ci: bool) -> bool: return UpdateRules.wanted_here(editor, debug, headless, automated, options, ci, "")
	check(run.call(false, false, false, false, false, false) and not run.call(true, false, false, false, false, false) and not run.call(false, true, false, false, false, false) and not run.call(false, false, true, false, false, false) and not run.call(false, false, false, true, false, false) and not run.call(false, false, false, false, true, false) and not run.call(false, false, false, false, false, true), "nothing in the editor, trial copies, tests, automated runs or on CI")


func _places() -> void:
	var m := func(p: String, may: bool) -> Array:
		var d := UpdateRules.mac_place(p, may)
		return [d["how"], d["why"], d["app"]]
	check(m.call("/Applications/Farther.app/Contents/MacOS/Farther", true) == ["swap", "", "/Applications/Farther.app"], "a Mac app in Applications replaces itself")
	check(m.call("/Volumes/Farther/Farther.app/Contents/MacOS/Farther", false).slice(0, 2) == ["hand", "disk"], "from its disk image it does not")
	check(m.call("/private/var/folders/zz/T/AppTranslocation/1234/d/Farther.app/Contents/MacOS/Farther", true).slice(0, 2) == ["hand", "moved"], "nor when the Mac runs it from a hidden place")
	check(m.call("/Applications/Farther.app/Contents/MacOS/Farther", false).slice(0, 2) == ["hand", "locked"] and m.call("/usr/local/bin/godot", true)[0] == "hand", "nor where the player may not write")
	var w := UpdateRules.windows_place("C:/Users/Jo Ann/AppData/Local/Programs/Farther/Farther.exe", true)
	check(w["how"] == "installer" and w["kind"] == "setup" and w["app"] == "C:/Users/Jo Ann/AppData/Local/Programs/Farther", "on Windows an installed copy uses the installer")
	var z := UpdateRules.windows_place("D:/Games/Farther/Farther.exe", false)
	check(z["how"] == "hand" and z["kind"] == "zip" and z["why"] == "zip", "and one from the .zip does not")
	check(UpdateWindows.arguments(true) == PackedStringArray(["/S", "/RESTART"]) and UpdateWindows.arguments(false) == PackedStringArray(["/S"]), "the installer gets the right words")
	var installer := FileAccess.get_file_as_string("res://tools/packaging/installer.nsi")
	check(installer.contains("\"/RESTART\"") and installer.contains("\"FARTHER_FOLDER\"") and installer.contains("Uninstall.exe"), "and knows them")


func _fetch() -> UpdateFetch:
	var f := UpdateFetch.new()
	f.test_base = server.base()
	return f


func _fetching() -> void:
	var data := Server.noise(3_000_000)
	var sum := Server._sum(data)
	server.publish("9.0.1", FILE, data)
	var url := UpdateRules.file_url("9.0.1", FILE, server.base())
	var way := "/v9.0.1/" + FILE
	var path := folder.path_join(FILE)
	var f := _fetch()
	check(f.text(server.base() + "/latest", 1 << 20) == UpdateFetch.DONE and f.body.contains("9.0.1"), "asks for the newest release")
	var sent := server.requests()[-1].to_lower()
	check(sent.contains("user-agent: farther/%s\r\n" % ProjectSettings.get_setting("application/config/version")) and not sent.contains("cookie") and not sent.contains("macos") and not sent.contains("windows"), "saying only its own name and version")
	check(f.file(url, path, data.size(), sum) == UpdateFetch.DONE and FileAccess.get_sha256(path) == sum, "a whole file arrives")
	server.forget()
	check(_fetch().file(url, path, data.size(), sum) == UpdateFetch.DONE and server.requests().is_empty(), "and is not fetched twice")
	DirAccess.remove_absolute(path)
	server.answers[way].merge({"cut": 1_200_000, "once": true})
	server.forget()
	var how := _fetch().file(url, path, data.size(), sum)
	var ranges := server.requests().map(func(r: String) -> int: return r.get_slice("Range: bytes=", 1).get_slice("-", 0).to_int() if r.contains("Range: bytes=") else 0)
	check(how == UpdateFetch.DONE and FileAccess.get_sha256(path) == sum and ranges.size() == 2 and ranges[1] > 0 and ranges[1] <= 1_200_000, "one that is cut off goes on from there %s" % [ranges])
	DirAccess.remove_absolute(path)
	var part := FileAccess.open(path + ".part", FileAccess.WRITE)
	part.store_buffer(data.slice(0, 500_000))
	part.close()
	server.answers[way]["no_range"] = true
	check(_fetch().file(url, path, data.size(), sum) == UpdateFetch.DONE and FileAccess.get_sha256(path) == sum, "or starts again where that is not possible")
	server.answers[way].erase("no_range")
	DirAccess.remove_absolute(path)
	check(_fetch().file(url, path, data.size(), "0".repeat(64)) == UpdateFetch.WRONG and not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".part"), "one with a wrong checksum is thrown away")
	check(_fetch().file(url, path, data.size() - 7, sum) == UpdateFetch.WRONG and not FileAccess.file_exists(path + ".part"), "and one with a wrong size")
	server.answers[way] = {"code": 302, "headers": PackedStringArray(["Location: http://localhost:%d%s" % [server.port, way]])}
	check(_fetch().file(url, path, data.size(), sum) == UpdateFetch.REFUSED, "being sent to another machine is refused")
	server.answers["/there"] = {"body": data}
	server.answers[way] = {"code": 302, "headers": PackedStringArray(["Location: /there"])}
	check(_fetch().file(url, path, data.size(), sum) == UpdateFetch.DONE, "being sent on within the same one is fine")
	DirAccess.remove_absolute(path)
	server.answers["/round"] = {"code": 302, "headers": PackedStringArray(["Location: /round"])}
	check(_fetch().text(server.base() + "/round", 100) == UpdateFetch.REFUSED, "and going round in circles ends")
	server.answers["/huge"] = {"body": Server.noise(200_000)}
	check(_fetch().text(server.base() + "/huge", 100_000) == UpdateFetch.REFUSED, "an answer that is far too long is not read")
	server.answers["/silent"] = {"silent": true}
	var began := Time.get_ticks_msec()
	check(_fetch().text(server.base() + "/silent", 100) == UpdateFetch.NO_ANSWER and Time.get_ticks_msec() - began < 7500 * Pace.of_machine(), "no answer: gives up after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	server.answers[way] = {"body": data}
	f = _fetch()
	f.limit = 2_000_000.0
	began = Time.get_ticks_msec()
	check(f.file(url, path, data.size(), sum) == UpdateFetch.DONE and Time.get_ticks_msec() - began > 1300, "holds back when it should: 3 MB in %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	DirAccess.remove_absolute(path)
	f = _fetch()
	f.limit = 500_000.0
	var t := Thread.new()
	t.start(f.file.bind(url, path, data.size(), sum))
	OS.delay_msec(400)
	began = Time.get_ticks_msec()
	f.stop = true
	check(t.wait_to_finish() == UpdateFetch.STOPPED and Time.get_ticks_msec() - began < 200 * Pace.of_machine() and FileAccess.file_exists(path + ".part"), "stops within %d ms, and keeps what it has" % (Time.get_ticks_msec() - began))
	DirAccess.remove_absolute(path + ".part")


## A page with a certificate that nobody vouches for is not believed.
func _certificates() -> void:
	var crypto := Crypto.new()
	var key := crypto.generate_rsa(2048)
	var cert := crypto.generate_self_signed_certificate(key, "CN=localhost,O=Nobody,C=AA")
	var liar := Server.new()
	liar.secure = TLSOptions.server(key, cert)
	liar.start()
	liar.answers["/latest"] = {"body": "hello".to_utf8_buffer()}
	var url := "https://127.0.0.1:%d" % liar.port
	var f := UpdateFetch.new()
	f.test_base = url
	check(f.text(url + "/latest", 100) == UpdateFetch.NO_ANSWER and liar.requests().is_empty(), "a page with a home-made certificate is asked nothing")
	f.tls = TLSOptions.client(cert, "localhost")
	check(f.text(url + "/latest", 100) == UpdateFetch.DONE and f.body == "hello", "though it does answer those who trust it")
	liar.stop()


func _window() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await wait(30)
	var up: Updater = main.updater
	check(up.state == Updater.Is.OFF and up._thread == null, "in a test the game itself does not look")
	server.forget()
	var data := Server.noise(2_000_000)
	server.publish("9.0.1", FILE, data, "## Changes\n- One thing\n- Another\n")
	server.answers["/v9.0.1/" + FILE]["slow"] = 1_500_000.0
	up.folder = folder
	up.base = server.base()
	up.place = {"app": "/nowhere/Farther.app", "how": UpdateRules.HAND, "why": "disk", "kind": "dmg"}
	up.begin()
	check(await until(func() -> bool: return main.overlay is UpdateWindow), "the window opens over the title")
	var w: UpdateWindow = main.overlay
	check(server.requests().size() == 1, "after a single request")
	await wait(4)
	await press("ui_accept")
	check(main.overlay == w and up.state == Updater.Is.FOUND and main.menu.at_title, "a button meant for the title does nothing in the first moment")
	OS.delay_msec(UpdateWindow.DEAF)
	var focus := func() -> String: return (get_viewport().gui_get_focus_owner() as UiButton).text
	var seen: Array = [focus.call()]
	for i in 3:
		await press("ui_right")
		seen.append(focus.call())
	check(seen == ["Install now", "Install on quit", "Skip", "Install now"], "its three buttons, round and round: %s" % [seen])
	await press("ui_down")
	check(focus.call() == "Install now", "and no way out to the menu underneath")
	await press("ui_accept")
	check(w.showing == "fetching" and up.state == Updater.Is.FETCHING, "install now downloads")
	check(await until(func() -> bool: return up.share() > 0.2), "with a bar that moves (%d%%)" % int(up.share() * 100.0))
	await press("ui_cancel")
	check(w.showing == "offer" and up.state == Updater.Is.FOUND and FileAccess.file_exists(folder.path_join(FILE + ".part")), "cancel goes back, and keeps what has come")
	await press("ui_accept")
	check(await until(func() -> bool: return w.showing == "hand"), "it goes on, and as this copy cannot replace itself, the player is told what to do")
	await press("ui_cancel")
	await wait(30)
	check(main.overlay == null and main.menu.at_title and up.state == Updater.Is.FETCHED, "back closes the window and leaves the title as it was")

	up.look(true)
	check(await until(func() -> bool: return main.overlay is UpdateWindow), "asking again opens it again")
	OS.delay_msec(UpdateWindow.DEAF)
	await press("ui_left")
	await press("ui_accept")
	await wait(30)
	check(main.overlay == null and Settings.base("updates/skipped") == "9.0.1", "skip is remembered")
	up.look(false)
	await until(func() -> bool: return up.state == Updater.Is.FOUND)
	await _seconds(0.8)
	check(main.overlay == null, "and that version is not offered again")
	server.publish("9.0.2", FILE.replace("9.0.1", "9.0.2"), data)
	up.look(false)
	check(await until(func() -> bool: return main.overlay is UpdateWindow) and up.release["version"] == "9.0.2", "but the next one is")
	OS.delay_msec(UpdateWindow.DEAF)
	await press("ui_right")
	await press("ui_accept")
	await wait(20)
	check(main.overlay == null and up.at_quit and not get_tree().auto_accept_quit, "install on quit closes the window")
	check(await until(func() -> bool: return up.state == Updater.Is.FETCHED), "and downloads by itself")
	check(FileAccess.file_exists(folder.path_join("Farther-9.0.2-macos-universal.dmg")) and not FileAccess.file_exists(folder.path_join(FILE)), "leaving nothing of the version before")
	up.forget()

	# A download that was damaged on the way, during a drive.
	server.publish("9.0.3", FILE.replace("9.0.1", "9.0.3"), data)
	server.answers["/v9.0.3/" + FILE.replace("9.0.1", "9.0.3")]["body"] = Server.noise(data.size())
	up.look(false)
	await until(func() -> bool: return main.overlay is UpdateWindow)
	main.overlay.close()
	await wait(20)
	Settings.put_base("world/start", 0)
	main.start_drive({"scene": "track", "vehicle": "coupe"})
	up.install_at_quit()
	await until(func() -> bool: return up.problem != "")
	await _seconds(0.8)
	check(up.problem.contains("damaged") and main.overlay == null and DirAccess.get_files_at(folder).size() <= 2, "a damaged file is thrown away, and nothing opens over a drive")
	main.show_menu()
	check(await until(func() -> bool: return main.overlay is UpdateWindow and main.overlay.showing == "problem"), "back in the menu it is said in one sentence")
	OS.delay_msec(UpdateWindow.DEAF)
	await press("ui_cancel")
	await wait(30)
	check(main.overlay == null and get_viewport().gui_get_focus_owner() is UiTile, "and the menu works as before")

	# From the settings: nothing new, then no connection.
	main.open_settings()
	await wait(30)
	var s: SettingsMenu = main.overlay
	s.show_page(SettingsMenu.PAGES.find("Interface"))
	await wait(10)
	var row: UiRow = null
	for c in s._list.get_children():
		if c is UiRow and (c as UiRow).action_text == "Check now":
			row = c
	check(row != null and row.title.contains(up.version), "the settings say which version runs")
	server.publish(up.version, FILE, data)
	row._press()
	check(await until(func() -> bool: return s._said.contains("newest")), "and answer when there is nothing new")
	server.answers["/latest"] = {"code": 503}
	row._press()
	check(await until(func() -> bool: return s._said.contains("does not answer")), "or no answer")
	server.publish("9.0.4", FILE.replace("9.0.1", "9.0.4"), data)
	row._press()
	check(await until(func() -> bool: return main.overlay is UpdateWindow), "or bring the window when there is")
	main.overlay.close()

	# What an earlier start left.
	up._saved.set_value("update", "trying", "9.0.4")
	up._look_back()
	check(up.problem.contains("could not be put in place") and up.problem.contains(up.version), "an update that did not go in is told once")
	up._look_back()
	check(up._saved.get_value("update", "trying", "") == "", "and forgotten")
	get_tree().auto_accept_quit = true
	main.queue_free()
	await wait(5)


func _seconds(s: float) -> void:
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	await until(func() -> bool: return Time.get_ticks_msec() > end, s + 1.0)
