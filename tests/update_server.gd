extends RefCounted
## A stand-in for the release page, on this computer only (127.0.0.1), for the updater's tests.
## answers[path] says what to send: code, body (bytes), headers, and to misbehave: cut (stop after so many bytes),
## slow (bytes a second), silent (never answer), once (the misbehaving happens only the first time).

var answers: Dictionary = {}
var asked: Array[String] = [] # every request as it came, its first line and headers
var port := 0
var secure: TLSOptions = null # speaks https with this certificate
var _server := TCPServer.new()
var _thread := Thread.new()
var _stop := false
var _lock := Mutex.new()
var _held: Array[StreamPeerTCP] = []


func start(at_port: int = 0) -> bool:
	if _server.listen(at_port, "127.0.0.1") != OK:
		return false
	port = _server.get_local_port()
	_thread.start(_serve)
	return true


func base() -> String:
	return "http://127.0.0.1:%d" % port


func stop() -> void:
	_stop = true
	_thread.wait_to_finish()
	_server.stop()


func requests() -> Array[String]:
	_lock.lock()
	var out := asked.duplicate()
	_lock.unlock()
	return out


func forget() -> void:
	_lock.lock()
	asked.clear()
	_lock.unlock()


func _serve() -> void:
	while not _stop:
		if _server.is_connection_available():
			_one(_server.take_connection())
		else:
			OS.delay_msec(3)


func _one(tcp: StreamPeerTCP) -> void:
	var peer: StreamPeer = tcp
	if secure != null:
		var tls := StreamPeerTLS.new()
		tls.accept_stream(tcp, secure)
		while tls.get_status() == StreamPeerTLS.STATUS_HANDSHAKING and not _stop:
			tcp.poll()
			tls.poll()
			OS.delay_msec(1)
		if tls.get_status() != StreamPeerTLS.STATUS_CONNECTED:
			return
		peer = tls
	var text := ""
	var until := Time.get_ticks_msec() + 3000
	while not text.contains("\r\n\r\n") and Time.get_ticks_msec() < until and not _stop:
		if peer is StreamPeerTLS:
			(peer as StreamPeerTLS).poll()
			if (peer as StreamPeerTLS).get_status() != StreamPeerTLS.STATUS_CONNECTED:
				return
		else:
			tcp.poll()
		var n := peer.get_available_bytes()
		if n > 0:
			text += peer.get_utf8_string(n)
		else:
			OS.delay_msec(2)
	if text == "":
		return
	_lock.lock()
	asked.append(text)
	_lock.unlock()
	var path := text.get_slice(" ", 1)
	var a: Dictionary = answers.get(path, {"code": 404})
	if a.get("silent", false):
		_held.append(tcp)
		return
	var body: PackedByteArray = a.get("body", PackedByteArray())
	var code: int = a.get("code", 200)
	var lines: PackedStringArray = a.get("headers", PackedStringArray()).duplicate()
	var from := 0
	var at := text.to_lower().find("\r\nrange: bytes=")
	if at >= 0 and code == 200 and not a.get("no_range", false):
		from = text.substr(at + 15).get_slice("-", 0).to_int()
		code = 206
		lines.append("Content-Range: bytes %d-%d/%d" % [from, body.size() - 1, body.size()])
	lines.append("Content-Length: %d" % (body.size() - from))
	peer.put_data(("HTTP/1.1 %d X\r\n%s\r\nConnection: close\r\n\r\n" % [code, "\r\n".join(lines)]).to_utf8_buffer())
	var end := body.size()
	if a.has("cut"):
		end = mini(end, from + int(a["cut"]))
	var slow := float(a.get("slow", 0.0))
	if a.get("once", false):
		for k: String in ["cut", "slow", "once"]:
			a.erase(k)
	while from < end and not _stop:
		var n := mini(65536 if slow <= 0.0 else 4096, end - from)
		if peer.put_data(body.slice(from, from + n)) != OK:
			break
		from += n
		if slow > 0.0:
			OS.delay_msec(int(n / slow * 1000.0))
	OS.delay_msec(20)
	tcp.disconnect_from_host()


# --- Releases to serve ---

## Publishes a version for every kind of computer; data is what the file for this kind holds.
func publish(version: String, file: String, data: PackedByteArray, notes: String = "## Changes\n- One thing\n", more: Dictionary = {}) -> void:
	var sum := _sum(data)
	var d := {"tag_name": "v" + version, "draft": false, "prerelease": false, "body": notes, "assets": [
		{"name": "something-else.txt", "size": 12, "state": "uploaded"},
		{"name": file, "size": data.size(), "state": "uploaded", "digest": "sha256:" + sum, "browser_download_url": "http://example.invalid/not-used"}]}
	d.merge(more, true)
	answers["/latest"] = {"body": JSON.stringify(d).to_utf8_buffer()}
	answers["/v%s/%s" % [version, file]] = {"body": data}
	answers["/v%s/SHA256SUMS-%s.txt" % [version, version]] = {"body": ("%s  other.zip\n%s  %s\n" % ["0".repeat(64), sum, file]).to_utf8_buffer()}


static func _sum(data: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(data)
	return h.finish().hex_encode()


static func noise(size: int) -> PackedByteArray:
	return Crypto.new().generate_random_bytes(size)
