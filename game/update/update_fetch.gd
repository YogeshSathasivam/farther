class_name UpdateFetch
extends RefCounted
## Gets something from the release page: a short text, or a big file that goes on where it was cut off.
## Runs on whatever thread calls it and waits there, so never call it on the main one. The others may set
## stop and limit, and read got. It sends the game's name and version and nothing else.

const DONE := 0
const NO_ANSWER := 1 # no connection, or it broke off
const REFUSED := 2 # an answer, but not what was asked for
const WRONG := 3 # the file is not the one that was published
const STOPPED := 4
const NO_ROOM := 5 # the file could not be written

const PATIENCE := 6.0 # seconds to wait for a connection or an answer
const SILENCE := 15.0 # seconds without a byte in the middle of a file
const CHUNK := 65536

var stop := false
var limit := 0.0 # bytes a second, 0 for as fast as it goes
var got := 0
var test_base := "" # see UpdateRules.allowed
var tls: TLSOptions = null # only for tests; null checks certificates as usual
var body := "" # what text() got
var _client: HTTPClient
var _length := -1


func _headers(extra: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray(["User-Agent: Farther/%s" % ProjectSettings.get_setting("application/config/version"), "Accept: application/vnd.github+json, */*"])
	out.append_array(extra)
	return out


## Asks for an address and follows it to where the thing really is. Returns DONE with _client ready to read.
func _open(url: String, extra: PackedStringArray, until: int) -> int:
	var at := url
	for hop in 6:
		if not UpdateRules.allowed(at, test_base):
			return REFUSED
		var u := UpdateRules.split_url(at)
		_client = HTTPClient.new()
		_client.read_chunk_size = CHUNK
		var secure: TLSOptions = null
		if u["scheme"] == "https":
			secure = tls if tls != null else TLSOptions.client()
		if _client.connect_to_host(String(u["host"]), int(u["port"]), secure) != OK:
			return NO_ANSWER
		while _client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
			if stop:
				return STOPPED
			if Time.get_ticks_msec() > until:
				return NO_ANSWER
			_client.poll()
			OS.delay_msec(10)
		if _client.get_status() != HTTPClient.STATUS_CONNECTED or _client.request(HTTPClient.METHOD_GET, String(u["path"]), _headers(extra)) != OK:
			return NO_ANSWER
		while _client.get_status() == HTTPClient.STATUS_REQUESTING:
			if stop:
				return STOPPED
			if Time.get_ticks_msec() > until:
				return NO_ANSWER
			_client.poll()
			OS.delay_msec(5)
		if not _client.has_response():
			return NO_ANSWER
		var code := _client.get_response_code()
		if not code in [301, 302, 303, 307, 308]:
			_length = _client.get_response_body_length()
			return DONE
		var next := _header("location")
		_client.close()
		if next.begins_with("/"):
			next = at.left(at.find("/", 8)) + next
		at = next
	return REFUSED


func _header(name: String) -> String:
	for h in _client.get_response_headers():
		if h.get_slice(":", 0).strip_edges().to_lower() == name:
			return h.substr(h.find(":") + 1).strip_edges()
	return ""


## A short text, into body. Gives up after PATIENCE seconds altogether.
func text(url: String, most: int) -> int:
	body = ""
	var until := Time.get_ticks_msec() + int(PATIENCE * 1000.0)
	var result := _open(url, PackedStringArray(), until)
	if result == DONE:
		if _client.get_response_code() != 200 or _length > most:
			result = REFUSED
		else:
			var all := PackedByteArray()
			while _client.get_status() == HTTPClient.STATUS_BODY:
				if stop:
					result = STOPPED
					break
				if Time.get_ticks_msec() > until:
					result = NO_ANSWER
					break
				_client.poll()
				if _client.get_status() != HTTPClient.STATUS_BODY:
					break
				var piece := _client.read_response_body_chunk()
				if piece.is_empty():
					OS.delay_msec(5)
					continue
				all.append_array(piece)
				if all.size() > most:
					result = REFUSED
					break
			if result == DONE:
				if _length >= 0 and all.size() != _length:
					result = NO_ANSWER
				else:
					body = all.get_string_from_utf8()
	if _client != null:
		_client.close()
	return result


## The whole file, checked, at path; until then it is called path.part. Goes on with what is there already.
func file(url: String, path: String, size: int, sum: String) -> int:
	var part := path + ".part"
	if FileAccess.file_exists(path):
		if sum_of(path, size) == sum:
			got = size
			return DONE
		if stop:
			return STOPPED
		DirAccess.remove_absolute(path)
	var tries := 0
	while true:
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		got = _take_up(part, size, hash)
		if stop:
			return STOPPED
		var before := got
		var result := DONE if got == size else _more(url, part, size, hash)
		if _client != null:
			_client.close()
		if result == DONE:
			if hash.finish().hex_encode() != sum:
				DirAccess.remove_absolute(part)
				got = 0
				return WRONG
			return DONE if DirAccess.rename_absolute(part, path) == OK else NO_ROOM
		if result != NO_ANSWER:
			if result == WRONG:
				DirAccess.remove_absolute(part)
			return result
		# Cut off. Again, with longer and longer pauses; from the start of the count when some of it came.
		tries = 1 if got > before else tries + 1
		if tries > 4:
			return NO_ANSWER
		if not _pause(1.0 * tries * tries):
			return STOPPED
	return NO_ANSWER


## Reads what an earlier download left, so that its checksum can go on from there.
func _take_up(part: String, size: int, hash: HashingContext) -> int:
	var f := FileAccess.open(part, FileAccess.READ)
	if f == null:
		return 0
	var there := f.get_length()
	if there > size:
		f.close()
		DirAccess.remove_absolute(part)
		return 0
	var read := 0
	while read < there and not stop:
		var piece := f.get_buffer(mini(1 << 20, there - read))
		if piece.is_empty():
			break
		hash.update(piece)
		read += piece.size()
	return read


func _more(url: String, part: String, size: int, hash: HashingContext) -> int:
	var extra := PackedStringArray()
	if got > 0:
		extra.append("Range: bytes=%d-" % got)
	var result := _open(url, extra, Time.get_ticks_msec() + int(PATIENCE * 2000.0))
	if result != DONE:
		return result
	var code := _client.get_response_code()
	if got > 0 and (code != 206 or not _header("content-range").begins_with("bytes %d-" % got)):
		# It will not go on from here: from the beginning, next time round.
		DirAccess.remove_absolute(part)
		return NO_ANSWER if code in [200, 206, 416] else REFUSED
	if got == 0 and code != 200:
		return NO_ANSWER if code >= 500 or code == 429 else REFUSED
	if _length >= 0 and _length != size - got:
		return WRONG
	var f := FileAccess.open(part, FileAccess.READ_WRITE if got > 0 else FileAccess.WRITE)
	if f == null:
		return NO_ROOM
	f.seek_end()
	var heard := Time.get_ticks_msec()
	var due := 0.0 # when the next piece may come, by the limit
	while got < size:
		if stop:
			return STOPPED
		if _client.get_status() != HTTPClient.STATUS_BODY:
			return NO_ANSWER
		_client.poll()
		if _client.get_status() != HTTPClient.STATUS_BODY:
			return NO_ANSWER # cut off
		var piece := _client.read_response_body_chunk()
		if piece.is_empty():
			if Time.get_ticks_msec() - heard > int(SILENCE * 1000.0):
				return NO_ANSWER
			OS.delay_msec(5)
			continue
		heard = Time.get_ticks_msec()
		if got + piece.size() > size:
			return WRONG
		if not f.store_buffer(piece):
			return NO_ROOM
		hash.update(piece)
		got += piece.size()
		if limit > 0.0:
			# By the clock and not piece by piece: every short sleep lasts a little too long, and that adds up.
			var now := Time.get_ticks_msec() / 1000.0
			due = maxf(due, now - 0.1) + piece.size() / limit
			if due - now > 0.02 and not _pause(due - now):
				return STOPPED
	f.flush()
	return DONE if f.get_error() == OK else NO_ROOM


## Waits, but not after stop. False when stopped.
func _pause(seconds: float) -> bool:
	var until := Time.get_ticks_msec() + int(ceilf(seconds * 1000.0))
	while Time.get_ticks_msec() < until:
		if stop:
			return false
		OS.delay_msec(mini(50, until - Time.get_ticks_msec()))
	return not stop


## The checksum of a file, or "" when it has another size or cannot be read.
func sum_of(path: String, size: int) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() != size:
		return ""
	f.close()
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	return hash.finish().hex_encode() if _take_up(path, size, hash) == size else ""
