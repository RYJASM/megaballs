class_name KickSource
extends ChatSource
## Kick chat over the same anonymous realtime service kick.com uses (Centrifugo, since October 2026).
## It is not a documented API, so everything that might change is in this one file. Kick's documented
## alternative is webhooks, which need a public server and so cannot reach a desktop app directly.

const API := "https://web.kick.com/api/v1/realtime"

var _client_id := ""

func _init() -> void:
	platform = PlayerRegistry.KICK

func _run() -> void:
	var backoff := 2.0
	var rooms := {}                       # slug -> chatroom id
	while not stopping():
		var chans := channels()
		if chans.is_empty():
			_set_status(Status.FAILED, "Enter a channel name")
			return
		for slug in chans:
			if rooms.has(slug):
				continue
			var id := _lookup(slug)
			if id > 0:
				rooms[slug] = id
			elif id == 0:
				_set_status(Status.FAILED, "Channel not found: " + slug)
				return
		if rooms.size() == chans.size() and _session(rooms):
			backoff = 2.0
		if stopping():
			return
		var why: String = snapshot().detail
		_set_status(Status.RETRYING, "%sretrying in %d s" % [why + ", " if why.begins_with("Kick") else "", int(backoff)])
		if not _wait(backoff):
			return
		backoff = minf(backoff * 2.0, 45.0)

## Chatroom id, 0 if the channel does not exist, -1 on a temporary failure.
func _lookup(slug: String) -> int:
	if slug.is_valid_int():               # advanced: a chatroom id typed directly
		return slug.to_int()
	var r := _request(HTTPClient.METHOD_GET, "https://kick.com/api/v2/channels/" + slug.uri_encode())
	if r.code == 404:
		return 0
	if r.code == 200 and r.json is Dictionary and r.json.get("chatroom") is Dictionary:
		return int(r.json.chatroom.id)
	_set_status(Status.RETRYING, "Kick refused the lookup (%d)" % r.code)
	return -1

func _token() -> String:
	var r := _request(HTTPClient.METHOD_POST, API + "/auth/connection", JSON.stringify({"client_id": _client_id}))
	if r.code == 200 and r.json is Dictionary and r.json.get("data") is Dictionary:
		return str(r.json.data.get("token", ""))
	return ""

func _session(rooms: Dictionary) -> bool:
	_client_id = _uuid()
	var ask := {"client": {"id": _client_id, "type": "web"}, "capabilities": {"accepted_providers": [{"provider": "centrifugo"}]}}
	var r := _request(HTTPClient.METHOD_POST, API + "/connection", JSON.stringify(ask))
	var url := ""
	if r.code == 200 and r.json is Dictionary and r.json.get("data") is Dictionary:
		for c: Dictionary in r.json.data.get("connections", []):
			if c.get("provider") == "centrifugo":
				url = str(c.get("credentials", {}).get("url", ""))
	var token := _token() if url.begins_with("wss://") else ""
	if token == "":
		_set_status(Status.RETRYING, "Kick chat is unavailable")
		return false
	var ws := _open_socket(url)
	if ws == null:
		return false
	ws.send_text(JSON.stringify({"id": 1, "connect": {"token": token, "name": "megaballs"}}))
	var live := false
	var next_id := 2
	var last_rx := Time.get_ticks_msec()
	var refresh_at := last_rx + 2_400_000
	while not stopping():
		ws.poll()
		if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return live
		var got := 0
		while ws.get_available_packet_count() > 0:
			last_rx = Time.get_ticks_msec()
			for line in ws.get_packet().get_string_from_utf8().split("\n", false):
				if line == "{}":
					ws.send_text("{}")
					continue
				if line.contains("ChatMessageEvent"):
					got += 1
					# Reject ordinary chat before paying for two JSON parses.
					if command != "" and not line.to_lower().contains(command):
						continue
					var e := parse_push(parse_json(line), command)
					if not e.is_empty():
						_push(e)
					continue
				var m: Variant = parse_json(line)
				if not (m is Dictionary):
					continue
				if m.has("connect"):
					var ttl := int(m.connect.get("ttl", 2700))
					refresh_at = last_rx + maxi(ttl - 240, 60) * 1000
					for slug: String in rooms:
						ws.send_text(JSON.stringify({"id": next_id, "subscribe": {"channel": "chatrooms.%d.v2" % rooms[slug]}}))
						next_id += 1
				elif m.has("subscribe"):
					live = true
					_set_status(Status.LIVE, ", ".join(PackedStringArray(rooms.keys())))
				elif m.has("error"):
					_set_status(Status.RETRYING, "Kick: " + str(m.error.get("message", "error")))
					ws.close()
					return live
		if got > 0:
			_count_messages(got)
		var now := Time.get_ticks_msec()
		if now > refresh_at:
			var t := _token()
			refresh_at = now + (2_400_000 if t != "" else 30_000)
			if t != "":
				ws.send_text(JSON.stringify({"id": next_id, "refresh": {"token": t}}))
				next_id += 1
		if now - last_rx > 70000:         # the server pings every 25 s, so silence means a dead line
			ws.close()
			return live
		OS.delay_msec(10)
	ws.close()
	return live

static func parse_push(m: Variant, cmd: String) -> Dictionary:
	if not (m is Dictionary and m.get("push") is Dictionary):
		return {}
	var pub: Variant = m.push.get("pub")
	if not (pub is Dictionary and pub.get("data") is Dictionary):
		return {}
	var d: Variant = pub.data.get("data")
	if d is String:
		d = parse_json(d)
	if not (d is Dictionary and d.get("sender") is Dictionary) or not is_command(str(d.get("content", "")), cmd):
		return {}
	var s: Dictionary = d.sender
	var ident: Dictionary = s.get("identity") if s.get("identity") is Dictionary else {}
	var f := 0
	for b: Variant in ident.get("badges", []):
		if b is Dictionary:
			match str(b.get("type", "")):
				"subscriber", "founder", "og": f |= PlayerRegistry.FLAG_SUB
				"moderator", "broadcaster": f |= PlayerRegistry.FLAG_MOD
				"vip": f |= PlayerRegistry.FLAG_VIP
	var col: Variant = null
	var hex := str(ident.get("color", ""))
	if hex != "" and Color.html_is_valid(hex):
		col = Color.html(hex)
	var user := str(s.get("username", ""))
	if user == "" or not s.has("id"):
		return {}
	return {"platform": PlayerRegistry.KICK, "uid": str(int(s.id)), "login": str(s.get("slug", user)), "name": user, "color": col, "flags": f}

static func _uuid() -> String:
	var b := Crypto.new().generate_random_bytes(16)
	b[6] = (b[6] & 0x0F) | 0x40
	b[8] = (b[8] & 0x3F) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]
