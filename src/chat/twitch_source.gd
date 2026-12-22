class_name TwitchSource
extends ChatSource
## Twitch chat over the public IRC WebSocket. Read-only and anonymous: the streamer never logs in.

const URL := "wss://irc-ws.chat.twitch.tv:443"

func _init() -> void:
	platform = PlayerRegistry.TWITCH

func _run() -> void:
	var backoff := 1.0
	while not stopping():
		var chans := channels()
		if chans.is_empty():
			_set_status(Status.FAILED, "Enter a channel name")
			return
		var ws := _open_socket(URL)
		if ws != null:
			ws.send_text("CAP REQ :twitch.tv/tags twitch.tv/commands")
			ws.send_text("PASS SCHMOOPIIE")
			ws.send_text("NICK justinfan%d" % randi_range(10000, 99999))
			ws.send_text("JOIN " + ",".join(Array(chans).map(func(c: String) -> String: return "#" + c)))
			if _pump(ws, chans):
				backoff = 1.0
			ws.close()
		if stopping():
			return
		_set_status(Status.RETRYING, "Reconnecting in %d s" % int(backoff))
		if not _wait(backoff):
			return
		backoff = minf(backoff * 2.0, 30.0)

## Runs until the connection drops. Returns true if it was ever live.
func _pump(ws: WebSocketPeer, chans: PackedStringArray) -> bool:
	var joined := {}
	var opened := Time.get_ticks_msec()
	var last_rx := opened
	var pinged := false
	while not stopping():
		ws.poll()
		if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return joined.size() > 0
		var got := 0
		while ws.get_available_packet_count() > 0:
			var text := ws.get_packet().get_string_from_utf8()
			last_rx = Time.get_ticks_msec()
			pinged = false
			for line in text.split("\r\n", false):
				if line.contains(" PRIVMSG #"):
					got += 1
					var e := parse_privmsg(line, command)
					if not e.is_empty():
						_push(e)
				elif line.begins_with("PING"):
					ws.send_text("PONG" + line.substr(4))
				elif line.contains(" ROOMSTATE #"):
					joined[line.get_slice(" ROOMSTATE #", 1).strip_edges()] = true
					_set_status(Status.LIVE, "#" + ", #".join(PackedStringArray(joined.keys())))
				elif line.contains(" RECONNECT"):
					return true
		if got > 0:
			_count_messages(got)
		var now := Time.get_ticks_msec()
		if joined.size() < chans.size() and now - opened > 9000:
			var missing := Array(chans).filter(func(c: String) -> bool: return not joined.has(c))
			if joined.is_empty():
				_set_status(Status.FAILED, "Channel not found: " + ", ".join(PackedStringArray(missing)))
		if now - last_rx > 60000 and not pinged:   # quiet chat: prove the line is still alive
			ws.send_text("PING :megaballs")
			pinged = true
		if now - last_rx > 75000:
			return true
		OS.delay_msec(10)
	return true

## Returns a join entry, or {} if the line is not a join command. Cheap to reject: most chat is not "!play".
static func parse_privmsg(line: String, cmd: String) -> Dictionary:
	var at := line.find(" PRIVMSG #")
	var colon := line.find(" :", at + 10)
	if at < 0 or colon < 0:
		return {}
	var msg := line.substr(colon + 2)
	if msg.begins_with("\u0001ACTION "):
		msg = msg.substr(8)
	if not is_command(msg, cmd):
		return {}
	var tags := {}
	if line.begins_with("@"):
		for t in line.substr(1, line.find(" ") - 1).split(";"):
			var eq := t.find("=")
			tags[t.left(eq)] = t.substr(eq + 1)
	# Shared Chat mirrors messages from partner channels; those viewers did not enter here.
	if tags.has("source-room-id") and tags["source-room-id"] != tags.get("room-id", ""):
		return {}
	var pre := line.left(at)
	var login := pre.substr(pre.rfind(" :") + 2).get_slice("!", 0).trim_prefix(":")
	var uid: String = tags.get("user-id", login)
	if uid == "" or login == "":
		return {}
	var disp: String = (tags.get("display-name", "") as String).replace("\\s", " ").strip_edges()
	var badges: String = "," + str(tags.get("badges", ""))
	var f := 0
	if tags.get("subscriber", "0") == "1" or badges.contains(",founder/"): f |= PlayerRegistry.FLAG_SUB
	if tags.get("mod", "0") == "1" or badges.contains(",broadcaster/"): f |= PlayerRegistry.FLAG_MOD
	if badges.contains(",vip/"): f |= PlayerRegistry.FLAG_VIP
	var col: Variant = null
	if Color.html_is_valid(tags.get("color", "")) and tags.color != "":
		col = Color.html(tags.color)
	return {"platform": PlayerRegistry.TWITCH, "uid": uid, "login": login, "name": disp if disp != "" else login, "color": col, "flags": f}
