class_name ChatSource
extends RefCounted
## Base for a platform connection. Each source runs on its own thread so a busy chat or a slow network
## never costs the game a frame. Only messages that start with the join command leave the thread.

enum Status { OFF, CONNECTING, LIVE, RETRYING, FAILED }

const LOCAL_MOCK := "http://127.0.0.1:"
const USER_AGENT := "User-Agent: MegaBalls/1.0"

var platform := 0
var channel := ""                         ## as typed by the streamer; may list several separated by commas
var command := "!play"

var _thread: Thread
var _mutex := Mutex.new()
var _queue: Array[Dictionary] = []
var _status := Status.OFF
var _detail := ""
var _messages := 0
var _stop := false
var _joins_open := false

func start() -> void:
	_stop = false
	_set_status(Status.CONNECTING, "Connecting")
	_thread = Thread.new()
	_thread.start(_run)

func stop() -> void:
	_mutex.lock()
	_stop = true
	_mutex.unlock()
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_thread = null
	_set_status(Status.OFF, "")

func _run() -> void:   # override
	pass

func set_joins_open(open: bool) -> void:
	_mutex.lock()
	_joins_open = open
	if open:
		_queue.clear()
	_mutex.unlock()

func joins_open() -> bool:
	_mutex.lock()
	var o := _joins_open
	_mutex.unlock()
	return o

func stopping() -> bool:
	_mutex.lock()
	var s := _stop
	_mutex.unlock()
	return s

## Take up to `n` pending entries.
func drain(n: int) -> Array[Dictionary]:
	_mutex.lock()
	var out: Array[Dictionary]
	if _queue.size() <= n:
		out = _queue
		_queue = []
	else:
		out = _queue.slice(0, n)
		_queue = _queue.slice(n)
	_mutex.unlock()
	return out

func snapshot() -> Dictionary:
	_mutex.lock()
	var s := {"status": _status, "detail": _detail, "messages": _messages, "queued": _queue.size()}
	_mutex.unlock()
	return s

func _set_status(s: int, detail: String) -> void:
	_mutex.lock()
	_status = s as Status
	_detail = detail
	_mutex.unlock()

func _count_messages(n: int) -> void:
	_mutex.lock()
	_messages += n
	_mutex.unlock()

func _push(entry: Dictionary) -> void:
	_mutex.lock()
	if _joins_open:
		_queue.append(entry)
	_mutex.unlock()

## True when the first word of a chat message is the join command.
static func is_command(text: String, cmd: String) -> bool:
	var t := text.strip_edges()
	if not t.to_lower().begins_with(cmd):
		return false
	if cmd == "" or t.length() == cmd.length():
		return true
	var u := t.unicode_at(cmd.length())
	return u == 0x20 or u == 0x09 or u > 0x7F   # a space, or the invisible characters chat clients append

func channels() -> PackedStringArray:
	var out := PackedStringArray()
	for c in channel.split(",", false):
		var n := normalise(c)
		if n != "" and not out.has(n):
			out.append(n)
	return out

## Accepts "name", "@name" or a pasted channel URL.
static func normalise(raw: String) -> String:
	var c := raw.strip_edges()
	if c.contains("://") or c.contains(".tv/") or c.contains(".com/"):
		c = c.get_slice("?", 0).trim_suffix("/").get_file()
	return c.trim_prefix("@").trim_prefix("#").to_lower()

## Sleep in short slices so stop() is responsive. Returns false when stopping.
func _wait(seconds: float) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if stopping():
			return false
		OS.delay_msec(50)
	return not stopping()

## Blocking HTTPS request for use on the source's thread. Returns {code, text, json}.
func _request(method: int, url: String, body := "", headers := PackedStringArray()) -> Dictionary:
	var fail := {"code": 0, "text": "", "json": null, "server_time": 0.0}
	var local := url.begins_with(LOCAL_MOCK)       # plain HTTP is only ever used for the test server on this PC
	var rest := url.trim_prefix("https://").trim_prefix("http://")
	var host := rest.get_slice("/", 0)
	var path := rest.substr(host.length())
	var http := HTTPClient.new()
	if http.connect_to_host(host.get_slice(":", 0), int(host.get_slice(":", 1)) if local else 443, null if local else TLSOptions.client()) != OK:
		return fail
	var deadline := Time.get_ticks_msec() + 12000
	while http.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		http.poll()
		if stopping() or Time.get_ticks_msec() > deadline:
			return fail
		OS.delay_msec(5)
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		return fail
	var h := PackedStringArray([USER_AGENT, "Accept: application/json"])
	if body != "":
		h.append("Content-Type: application/json")
	h.append_array(headers)
	if http.request(method, path, h, body) != OK:
		return fail
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		http.poll()
		if stopping() or Time.get_ticks_msec() > deadline:
			return fail
		OS.delay_msec(5)
	var server_time := http_date(str(http.get_response_headers_as_dictionary().get("Date", "")))
	var bytes := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll()
		var chunk := http.read_response_body_chunk()
		if chunk.is_empty():
			OS.delay_msec(2)
		bytes.append_array(chunk)
		if stopping() or Time.get_ticks_msec() > deadline or bytes.size() > 16_000_000:
			return fail
	var text := bytes.get_string_from_utf8()
	return {"code": http.get_response_code(), "text": text, "json": parse_json(text), "server_time": server_time}

## Unix time from an HTTP Date header such as "Tue, 22 Dec 2026 10:00:00 GMT", or 0.
static func http_date(t: String) -> float:
	var p := t.split(" ", false)
	if p.size() < 5:
		return 0.0
	var m := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].find(p[2]) + 1
	if m < 1:
		return 0.0
	return Time.get_unix_time_from_datetime_string("%s-%02d-%sT%s" % [p[3], m, p[1].pad_zeros(2), p[4]])

## Null on anything malformed, without logging an engine error for every bad frame.
static func parse_json(text: String) -> Variant:
	var j := JSON.new()
	return j.data if text != "" and j.parse(text) == OK else null

## Open a WebSocket or return null.
func _open_socket(url: String) -> WebSocketPeer:
	var ws := WebSocketPeer.new()
	ws.inbound_buffer_size = 8 << 20      # raids and giveaways arrive in bursts
	ws.max_queued_packets = 1 << 16
	ws.handshake_headers = PackedStringArray([USER_AGENT])
	if ws.connect_to_url(url) != OK:
		return null
	var deadline := Time.get_ticks_msec() + 12000
	while ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		ws.poll()
		if stopping() or Time.get_ticks_msec() > deadline:
			return null
		OS.delay_msec(10)
	return ws if ws.get_ready_state() == WebSocketPeer.STATE_OPEN else null
