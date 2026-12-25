class_name Updater
extends Node
## Keeps the game up to date. At every start it quietly asks the project's release page whether there is a newer
## version; everything slow is done on a thread of its own. UpdateWindow is what the player sees of it.
## It does nothing in the editor, in tests and automated runs (see UpdateRules.wanted_here), and it asks at most
## once for each start unless the player chooses "Check now".

signal changed # something to show is different
signal offer # there is something to tell the player, and this is a good moment

enum Is {OFF, IDLE, LOOKING, NEWEST, NO_ANSWER, FOUND, FETCHING, FETCHED, PREPARING, READY}

const WHILE_DRIVING := 2.0e6 # bytes a second while a drive is on, so nobody notices it
const IN_MENUS := 12.0e6 # and while the player is only looking at menus

static var me: Updater

var state := Is.IDLE
var release: Dictionary = {} # version, file, size, digest, news
var problem := "" # one sentence for the player, until it has been told
var at_quit := false # the player wants it put in when the game closes
var place: Dictionary = {}
var good_moment: Callable # whether the window may open now
var driving: Callable # whether a drive is on
var folder := "user://updates" # downloads, and what to remember between two starts
var base := "" # a stand-in release page, for tests
var version := String(ProjectSettings.get_setting("application/config/version"))

var _asked := false # the player asked, so the answer matters even if the version was skipped
var _to_tell := false
var _now := false # install as soon as it is there
var _thread: Thread
var _fetch: UpdateFetch
var _shown := -1
var _saved := ConfigFile.new()
var _tick := Timer.new()


func _enter_tree() -> void:
	me = self


func _exit_tree() -> void:
	if me == self:
		me = null
	_stop()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not OS.has_feature("editor") and not Settings.sandbox and DirAccess.dir_exists_absolute(folder):
		_mark_started() # even when it does not look for versions: the one before may be waiting to come back
	base = UpdateRules.test_base(OS.get_cmdline_user_args(), OS.is_debug_build())
	var on_ci := OS.has_environment("CI") or OS.has_environment("GITHUB_ACTIONS")
	if not OS.get_name() in ["macOS", "Windows"] or not UpdateRules.wanted_here(OS.has_feature("editor"), OS.is_debug_build(), DisplayServer.get_name() == "headless", Settings.sandbox, not OS.get_cmdline_user_args().is_empty(), on_ci, base):
		state = Is.OFF
		return
	begin()


## Starts work. Apart from _ready() so that tests can choose the place and the release page.
func begin() -> void:
	state = Is.IDLE
	if place.is_empty():
		place = find_place()
	DirAccess.make_dir_recursive_absolute(folder)
	_mark_started()
	_saved.load(folder.path_join("state.cfg"))
	_look_back()
	_tick.wait_time = 0.25
	_tick.timeout.connect(_on_tick)
	add_child(_tick)
	_tick.start()
	get_tree().create_timer(20.0).timeout.connect(_tidy)
	if bool(Settings.base("updates/check")):
		look(false)


## This version runs: UpdateMac.HELPER waits for the file.
func _mark_started() -> void:
	var f := FileAccess.open(folder.path_join("started"), FileAccess.WRITE)
	if f != null:
		f.store_string(version)
		f.close()


static func find_place() -> Dictionary:
	var program := OS.get_executable_path()
	if OS.get_name() == "Windows":
		return UpdateRules.windows_place(program, FileAccess.file_exists(program.get_base_dir().path_join("Uninstall.exe")))
	var p := UpdateRules.mac_place(program, true)
	return UpdateRules.mac_place(program, p["app"] != "" and AppSwap.may_replace(String(p["app"])))


# --- What was left from last time ---

func _look_back() -> void:
	var trying := String(_saved.get_value("update", "trying", ""))
	match UpdateRules.outcome(trying, version):
		"done":
			_saved.clear()
			_save()
		"failed":
			var why := String(_saved.get_value("update", "why", ""))
			_saved.clear()
			_save()
			_tell("Farther %s could not be put in place. %sYou still have %s, and nothing is lost." % [trying, why + " " if why != "" else "", version])


func _save() -> void:
	_saved.save(folder.path_join("state.cfg"))


## Once the game has been running for a while: the old version and finished downloads can go.
func _tidy() -> void:
	if state in [Is.FETCHING, Is.FETCHED, Is.PREPARING, Is.READY] or _thread != null:
		return
	_start(_do_tidy.bind(String(place["app"]) if place["how"] == UpdateRules.SWAP else "", version))


func _do_tidy(app: String, running: String) -> void:
	if app != "":
		UpdateMac.clear(app)
		UpdateMac.let_go(ProjectSettings.globalize_path(folder))
	for name in DirAccess.get_files_at(folder):
		var its := name.get_slice("-", 1)
		if name.begins_with("Farther-") and UpdateRules.compare(its, running) <= 0:
			DirAccess.remove_absolute(folder.path_join(name))
	_finish.call_deferred()


func _finish() -> void:
	_join()


# --- Threads: one at a time ---

func _start(work: Callable) -> void:
	_join()
	_thread = Thread.new()
	_thread.start(work, Thread.PRIORITY_LOW)


func _join() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


func _stop() -> void:
	if _fetch != null:
		_fetch.stop = true
	_join()
	_fetch = null


func _new_fetch() -> UpdateFetch:
	_stop()
	_fetch = UpdateFetch.new()
	_fetch.test_base = base
	return _fetch


# --- Looking ---

## Asks the release page. asked is true when the player did, who then gets an answer whatever it is.
func look(asked: bool) -> void:
	if not state in [Is.IDLE, Is.NEWEST, Is.NO_ANSWER, Is.FOUND]:
		_asked = asked
		if asked and state != Is.OFF:
			_to_tell = true
		changed.emit()
		return
	_asked = asked
	_go(Is.LOOKING)
	var url := base + "/latest" if base != "" else UpdateRules.LATEST
	_start(_do_look.bind(_new_fetch(), url, version, String(place["kind"])))


func _do_look(fetch: UpdateFetch, url: String, running: String, kind: String) -> void:
	var result := fetch.text(url, UpdateRules.MOST_ANSWER)
	var found: Dictionary = {"state": "none"}
	if result == UpdateFetch.DONE:
		found = UpdateRules.read_release(fetch.body, running, kind)
	else:
		found = {"state": "silent"}
	_looked.call_deferred(fetch, found)


func _looked(fetch: UpdateFetch, found: Dictionary) -> void:
	if fetch != _fetch or fetch.stop:
		return
	_join()
	match String(found["state"]):
		"new":
			release = found
			_go(Is.FOUND)
			if String(_saved.get_value("update", "wanted", "")) == release["version"] and not _asked:
				install_at_quit() # chosen on an earlier day, but the game closed before it was all there
			elif _asked or String(Settings.base("updates/skipped")) != release["version"]:
				_to_tell = true
		"none":
			_go(Is.NEWEST)
		_:
			_go(Is.NO_ANSWER)


# --- What the player chose ---

func install_now() -> void:
	_now = true
	at_quit = false
	_begin_fetch()


func install_at_quit() -> void:
	_now = false
	at_quit = true
	_saved.set_value("update", "wanted", release["version"])
	_save()
	_begin_fetch()
	get_tree().auto_accept_quit = false # closing the window has to go past closing()


func skip() -> void:
	Settings.put_base("updates/skipped", release["version"])
	Settings.save()
	forget()


## Stops a download, and goes back to where there was only something new. What has come stays for next time.
func forget() -> void:
	_stop()
	_now = false
	at_quit = false
	_saved.clear()
	_save()
	get_tree().auto_accept_quit = true
	_go(Is.FOUND)


# --- Getting it ---

func _begin_fetch() -> void:
	problem = ""
	if state == Is.FETCHED:
		_fetched()
		return
	if state == Is.FETCHING and _fetch != null:
		_on_tick()
		changed.emit()
		return
	var fetch := _new_fetch()
	_go(Is.FETCHING)
	_on_tick()
	_start(_do_fetch.bind(fetch, release, base if base != "" else UpdateRules.FILES))


func _do_fetch(fetch: UpdateFetch, r: Dictionary, from: String) -> void:
	var v: String = r["version"]
	var name: String = r["file"]
	var size: int = r["size"]
	var path := ProjectSettings.globalize_path(folder).path_join(name)
	var room := DirAccess.open(folder)
	var result := UpdateFetch.NO_ROOM
	var sum := ""
	for other in DirAccess.get_files_at(folder): # of a version that is no longer the newest
		if other.begins_with("Farther-") and other.trim_suffix(".part") != name:
			DirAccess.remove_absolute(folder.path_join(other))
	if room != null and room.get_space_left() > size + 200_000_000:
		result = fetch.text(UpdateRules.file_url(v, UpdateRules.sums_name(v), from), UpdateRules.MOST_SUMS)
		if result == UpdateFetch.DONE:
			sum = UpdateRules.sum_for(fetch.body, name)
			var digest: String = r["digest"]
			if sum == "" or (digest != "" and digest != sum):
				result = UpdateFetch.WRONG
			else:
				result = fetch.file(UpdateRules.file_url(v, name, from), path, size, sum)
	_got.call_deferred(fetch, result, sum)


func _got(fetch: UpdateFetch, result: int, sum: String) -> void:
	if fetch != _fetch or fetch.stop:
		return
	_join()
	if result == UpdateFetch.DONE:
		release["sum"] = sum
		_go(Is.FETCHED)
		_fetched()
		return
	var quiet := at_quit
	_go(Is.FOUND)
	match result:
		UpdateFetch.WRONG:
			_give_up("The download was damaged, so it has been thrown away. You still have %s." % version)
		UpdateFetch.NO_ROOM:
			_give_up("There is not enough room on the disk for Farther %s." % release["version"])
		_:
			if quiet: # goes on at the next start; no reason to disturb anyone
				at_quit = false
				get_tree().auto_accept_quit = true
				changed.emit()
			else:
				_give_up("The download broke off. What has come so far is kept, so it can go on from there.")


func _give_up(words: String) -> void:
	_now = false
	at_quit = false
	_saved.clear()
	_save()
	get_tree().auto_accept_quit = true
	_tell(words)


func _tell(words: String) -> void:
	problem = words
	_to_tell = true
	changed.emit()


func _fetched() -> void:
	changed.emit()
	if _now and place["how"] != UpdateRules.HAND:
		prepare()


func share() -> float:
	return clampf(float(_fetch.got) / float(release["size"]), 0.0, 1.0) if state == Is.FETCHING and _fetch != null else 0.0


func _on_tick() -> void:
	if state == Is.FETCHING and _fetch != null:
		_fetch.limit = 0.0 if _now else (WHILE_DRIVING if driving.is_valid() and driving.call() else IN_MENUS)
		var percent := int(share() * 100.0)
		if percent != _shown:
			_shown = percent
			changed.emit()
	if _to_tell and good_moment.is_valid() and good_moment.call():
		_to_tell = false
		offer.emit()


func _go(s: Is) -> void:
	state = s
	_shown = -1
	changed.emit()


# --- Putting it in ---

## Gets everything ready for the swap; then the game closes. On Windows the installer does it all afterwards.
func prepare() -> void:
	if state != Is.FETCHED:
		return
	_go(Is.PREPARING)
	_start(_do_prepare.bind(release, place, ProjectSettings.globalize_path(folder)))


func _do_prepare(r: Dictionary, p: Dictionary, work: String) -> void:
	var path := work.path_join(String(r["file"]))
	var words := ""
	# Once more: it may have lain there since yesterday.
	if UpdateFetch.new().sum_of(path, int(r["size"])) != String(r["sum"]):
		DirAccess.remove_absolute(path)
		words = "The download was damaged, so it has been thrown away."
	elif p["how"] == UpdateRules.SWAP:
		words = UpdateMac.prepare(path, String(r["version"]), String(p["app"]), work)
	_prepared.call_deferred(words)


func _prepared(words: String) -> void:
	if state != Is.PREPARING:
		return
	_join()
	var closing := at_quit
	if words == "":
		var again := not at_quit
		_saved.clear()
		_saved.set_value("update", "trying", release["version"])
		_save()
		var file := ProjectSettings.globalize_path(folder).path_join(String(release["file"]))
		var ok := UpdateWindows.start(file, String(place["app"]), again) if place["how"] == UpdateRules.INSTALLER else UpdateMac.arm(String(place["app"]), ProjectSettings.globalize_path(folder.path_join("started")), again)
		if ok:
			_go(Is.READY)
			_leave()
			return
		words = "The installer could not be started."
	if closing: # the player is on the way out: told at the next start
		_saved.clear()
		_saved.set_value("update", "trying", release["version"])
		_saved.set_value("update", "why", words)
		_save()
		_leave()
		return
	_go(Is.FOUND)
	_give_up("%s You still have %s." % [words, version])


func _leave() -> void:
	Settings.save()
	get_tree().quit()


## For a copy that cannot replace itself: shows the player the new file.
func open_by_hand() -> void:
	var path := ProjectSettings.globalize_path(folder).path_join(String(release["file"]))
	_saved.clear()
	_save()
	if place["kind"] == "zip":
		OS.shell_show_in_file_manager(path)
	else:
		OS.shell_open(path)


## Called when the game is about to close. True when the updater closes it instead, a few seconds later.
func closing() -> bool:
	if state in [Is.PREPARING, Is.READY]:
		return false # asked twice: then without it, and the present version stays
	if not at_quit or state != Is.FETCHED:
		return false
	if place["how"] == UpdateRules.HAND:
		open_by_hand()
		return false
	prepare()
	return true


# --- For the settings ---

func can_install() -> bool:
	return state in [Is.FOUND, Is.FETCHING, Is.FETCHED]


## One line on how things stand.
func words() -> String:
	match state:
		Is.OFF: return "This copy does not look for new versions. Only the finished game does."
		Is.LOOKING: return "Looking…"
		Is.NEWEST: return "You have the newest version."
		Is.NO_ANSWER: return "The release page does not answer. Check the internet connection and try again."
		Is.FOUND: return "Farther %s is out." % release["version"]
		Is.FETCHING: return "Farther %s is on its way: %d%%." % [release["version"], int(share() * 100.0)]
		Is.FETCHED: return "Farther %s goes in when you close the game." % release["version"]
		Is.PREPARING, Is.READY: return "Farther %s is being put in place." % release["version"]
	return ""
