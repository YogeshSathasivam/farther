class_name UpdateRules
extends RefCounted
## What the updater decides, apart from what it does: which version is newer, whether an answer makes sense, which
## file belongs to this computer, where files may come from, and how this copy of the game can be replaced.
## Nothing here touches the net or the disk, so tests/update_test.gd can go through all of it, Windows too.

const PROJECT := "YogeshSathasivam/farther"
const LATEST := "https://api.github.com/repos/" + PROJECT + "/releases/latest"
const FILES := "https://github.com/" + PROJECT + "/releases/download"
const PAGE := "https://github.com/" + PROJECT + "/releases/latest"

const MOST_ANSWER := 2 * 1024 * 1024 # bytes of the answer about the newest release
const MOST_SUMS := 64 * 1024
const LEAST_FILE := 64 * 1024 # bytes; nothing smaller can be the game
const MOST_FILE := 4 * 1024 * 1024 * 1024
const NEWS_LINES := 5
const NEWS_LONG := 110 # letters in one line of news

## How this copy can be replaced.
const SWAP := "swap" # Mac: the new app takes its place
const INSTALLER := "installer" # Windows: the installer does it
const HAND := "hand" # the player has to; "why" says for what reason


# --- Versions ---

## "v2.0.10" or "2.0.10" as three numbers; nothing at all when it is not a plain version.
static func numbers(text: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var parts := text.trim_prefix("v").split(".")
	if parts.size() != 3:
		return out
	for p in parts:
		if p.is_empty() or p.length() > 6:
			return PackedInt32Array()
		for c in p:
			if c < "0" or c > "9":
				return PackedInt32Array()
		out.append(p.to_int())
	return out


## 1 when a is newer than b, -1 when it is older, 0 when they are the same or either is not a version.
static func compare(a: String, b: String) -> int:
	var x := numbers(a)
	var y := numbers(b)
	if x.is_empty() or y.is_empty():
		return 0
	for i in 3:
		if x[i] != y[i]:
			return 1 if x[i] > y[i] else -1
	return 0


# --- The answer about the newest release ---

## The name of the file for this kind of copy: "dmg", "setup" or "zip".
static func file_name(version: String, kind: String) -> String:
	match kind:
		"dmg": return "Farther-%s-macos-universal.dmg" % version
		"setup": return "Farther-%s-windows-x64-setup.exe" % version
		"zip": return "Farther-%s-windows-x64.zip" % version
	return ""


## Reads GitHub's answer. "state" is "new" (then also version, file, size, digest and news), "none" when there is
## nothing newer for this computer, or "bad" when it makes no sense.
static func read_release(text: String, running: String, kind: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"state": "bad"}
	var d: Dictionary = json.data
	if not d.get("tag_name") is String:
		return {"state": "bad"}
	var tag: String = d["tag_name"]
	if numbers(tag).is_empty() or not tag.begins_with("v"):
		return {"state": "bad"}
	if d.get("draft", false) != false or d.get("prerelease", false) != false:
		return {"state": "none"}
	if compare(tag, running) <= 0:
		return {"state": "none"}
	var version := tag.trim_prefix("v")
	var want := file_name(version, kind)
	var files: Variant = d.get("assets")
	if want == "" or not files is Array:
		return {"state": "none"}
	for a: Variant in files:
		if not a is Dictionary:
			continue
		var it: Dictionary = a
		if not it.get("name") is String or String(it["name"]) != want or String(str(it.get("state", "uploaded"))) != "uploaded":
			continue
		var size: Variant = it.get("size")
		if not (size is float or size is int) or float(size) < LEAST_FILE or float(size) > MOST_FILE:
			return {"state": "bad"}
		var digest := ""
		if it.get("digest") is String and String(it["digest"]).begins_with("sha256:"):
			digest = String(it["digest"]).trim_prefix("sha256:").to_lower()
		return {"state": "new", "version": version, "file": want, "size": int(size), "digest": digest, "news": news(d["body"] if d.get("body") is String else "")}
	return {"state": "none"} # out, but not (yet) for this computer


## Where a file of a release is. Made here, never taken from the answer.
static func file_url(version: String, file: String, base: String = FILES) -> String:
	return "%s/v%s/%s" % [base, version, file]


static func sums_name(version: String) -> String:
	return "SHA256SUMS-%s.txt" % version


## The checksum of a file from the list that comes with a release, or "" when it is not there exactly once.
static func sum_for(list: String, file: String) -> String:
	var found := ""
	for line in list.split("\n"):
		var l := line.strip_edges()
		if l.length() < 67 or l.substr(66) != file or not l.substr(64, 2) in ["  ", " *"]:
			continue
		var sum := l.left(64).to_lower()
		if not sum.is_valid_hex_number() or found != "":
			return ""
		found = sum
	return found


# --- Where files may come from ---

## An address in parts: scheme, host, port, path. Empty when it is anything out of the ordinary.
static func split_url(url: String) -> Dictionary:
	var m := RegEx.create_from_string("^(https?)://([A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(/[!-\\[\\]-~]*)?$").search(url)
	if m == null:
		return {}
	var scheme := m.get_string(1)
	var port := m.get_string(3).to_int() if m.get_string(3) != "" else (443 if scheme == "https" else 80)
	return {"scheme": scheme, "host": m.get_string(2).to_lower(), "port": port, "path": m.get_string(4) if m.get_string(4) != "" else "/"}


## Only GitHub's own machines, only encrypted. test_base is a stand-in on this computer, for tests.
static func allowed(url: String, test_base: String = "") -> bool:
	var u := split_url(url)
	if u.is_empty():
		return false
	if test_base != "":
		var t := split_url(test_base)
		return u["scheme"] == t["scheme"] and u["host"] == t["host"] and u["port"] == t["port"]
	var host: String = u["host"]
	return u["scheme"] == "https" and u["port"] == 443 and (host in ["github.com", "api.github.com"] or host.ends_with(".githubusercontent.com"))


## The stand-in release page given with --update-from=, or "". Never in the game that players get.
static func test_base(args: PackedStringArray, debug: bool) -> String:
	if not debug:
		return ""
	for a in args:
		if a.begins_with("--update-from="):
			var url := a.trim_prefix("--update-from=")
			if String(split_url(url).get("host", "")) == "127.0.0.1":
				return url
	return ""


## Whether this run looks for updates at all: a finished game that a person has started, and nothing else.
static func wanted_here(editor: bool, debug: bool, headless: bool, automated: bool, options: bool, on_ci: bool, base: String) -> bool:
	if base != "":
		return not automated
	return not (editor or debug or headless or automated or options or on_ci)


# --- How this copy can be replaced ---

## For a Mac: the app this program runs from, and how it can be replaced.
static func mac_place(program: String, may_replace: bool) -> Dictionary:
	var cut := program.find(".app/Contents/MacOS/")
	if cut < 0:
		return {"app": "", "how": HAND, "why": "locked", "kind": "dmg"}
	var app := program.left(cut + 4)
	if app.contains("/AppTranslocation/"):
		return {"app": app, "how": HAND, "why": "moved", "kind": "dmg"}
	if may_replace:
		return {"app": app, "how": SWAP, "why": "", "kind": "dmg"}
	return {"app": app, "how": HAND, "why": "disk" if app.begins_with("/Volumes/") else "locked", "kind": "dmg"}


## For Windows: the installer leaves its Uninstall.exe beside the game; a copy from the .zip has none.
static func windows_place(program: String, uninstaller_there: bool) -> Dictionary:
	var folder := program.get_base_dir()
	if uninstaller_there:
		return {"app": folder, "how": INSTALLER, "why": "", "kind": "setup"}
	return {"app": folder, "how": HAND, "why": "zip", "kind": "zip"}


## What the player has to do when the game cannot replace itself.
static func hand_words(why: String) -> String:
	match why:
		"disk": return "This copy runs straight from its disk image. The new disk image will open for you: drag Farther to Applications."
		"moved": return "This copy was never moved to Applications, so it cannot replace itself. The new disk image will open for you: drag Farther to Applications."
		"zip": return "This copy came from the .zip file, so it cannot replace itself. The new .zip will be shown to you: unpack it over the folder of this one."
	return "This copy is in a folder that you may not change. The new disk image will open for you: drag Farther to Applications."


## What became of an update that was under way when the game last closed: "", "done" or "failed".
static func outcome(trying: String, running: String) -> String:
	if numbers(trying).is_empty():
		return ""
	return "done" if compare(running, trying) >= 0 else "failed"


# --- What is new ---

## A few plain lines out of the notes of a release: the points under the first heading about changes.
static func news(notes: String) -> PackedStringArray:
	var out := PackedStringArray()
	var points := PackedStringArray()
	var on := false
	for raw in notes.left(40000).split("\n"):
		var line := raw.left(600).replace("\r", "").replace("\t", "  ")
		var l := line.strip_edges()
		if l.begins_with("# ") or l.begins_with("## "):
			if not points.is_empty():
				break
			var h := l.to_lower()
			on = (h.contains("change") or h.contains("new") or h.contains("what is in it")) and not h.contains("contributor")
		elif not on or l == "" or l.begins_with("#"):
			continue
		elif l.begins_with("- ") or l.begins_with("* "):
			points.append(l.substr(2))
		elif line.begins_with(" ") and not points.is_empty():
			points[-1] += " " + l
	for p in points:
		var text := plain(p)
		if text != "" and out.size() < NEWS_LINES:
			out.append(text)
	return out


## Words only: no markup, no addresses, nothing that could change the direction or place of the text.
static func plain(text: String) -> String:
	var t := text.left(1200)
	for rule: Array in [["<[^>]*>", ""], ["!\\[[^\\]]*\\]\\([^)]*\\)", ""], ["\\[([^\\]]*)\\]\\([^)]*\\)", "$1"], [" by @\\S+ in https?://\\S+", ""], ["https?://\\S+", ""], ["[*`~|]+", ""], ["__+", ""]]:
		t = RegEx.create_from_string(rule[0]).sub(t, rule[1], true)
	var clean := ""
	for i in t.length():
		var c := t.unicode_at(i)
		if c < 32 or c == 0xA0:
			clean += " "
		elif (c >= 0x7F and c < 0xA0) or (c >= 0x200B and c <= 0x200F) or (c >= 0x2028 and c <= 0x202E) or (c >= 0x2060 and c <= 0x206F) or (c >= 0xE000 and c <= 0xF8FF) or c == 0xFEFF or c >= 0xE0000:
			continue
		else:
			clean += t[i]
	clean = " ".join(clean.split(" ", false))
	if clean.length() > NEWS_LONG:
		var cut := clean.left(NEWS_LONG)
		var gap := cut.rfind(" ")
		clean = cut.left(gap if gap > NEWS_LONG / 2 else NEWS_LONG).rstrip(" ,.;:") + "…"
	return clean


static func size_text(bytes: int) -> String:
	return "%d MB" % maxi(1, roundi(bytes / 1000000.0))
