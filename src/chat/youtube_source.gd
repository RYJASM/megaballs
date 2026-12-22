class_name YouTubeSource
extends ChatSource
## YouTube live chat through the official Data API. YouTube has no anonymous chat feed, so this needs the
## streamer's own free API key. Google meters usage, so chat is only polled while the lobby is open.

const API := "https://youtube.googleapis.com/youtube/v3"

var base := API
var api_key := ""
var _skew := 0.0                          ## YouTube's clock minus this PC's, so a wrong PC clock never drops entries
var _chat_id := ""

func _init() -> void:
	platform = PlayerRegistry.YOUTUBE

func _run() -> void:
	if api_key.strip_edges() == "":
		_set_status(Status.FAILED, "Needs an API key (see Channels)")
		return
	var backoff := 10.0
	while not stopping():
		if _chat_id == "":
			_set_status(Status.CONNECTING, "Looking for your live stream")
			var err := _find_chat()
			if err != "":
				_set_status(Status.RETRYING if err.begins_with("No live") else Status.FAILED, err)
				if not err.begins_with("No live") and not err.begins_with("YouTube did not"):
					return
				if not _wait(backoff):
					return
				backoff = minf(backoff * 1.5, 60.0)
				continue
			backoff = 10.0
		_set_status(Status.LIVE, "Ready, reads chat while a lobby is open")
		while not joins_open():
			if not _wait(0.25):
				return
		if not _poll_lobby():
			_chat_id = ""

func _api(path: String, params: Dictionary) -> Dictionary:
	var q := PackedStringArray()
	for k: String in params:
		q.append(k + "=" + str(params[k]).uri_encode())
	# The key travels in a header, not the URL, so it cannot leak into logs or proxies.
	var r := _request(HTTPClient.METHOD_GET, "%s/%s?%s" % [base, path, "&".join(q)], "", PackedStringArray(["X-Goog-Api-Key: " + api_key.strip_edges()]))
	if r.server_time > 0.0:
		_skew = r.server_time - Time.get_unix_time_from_system()
	return r

static func explain(r: Dictionary) -> String:
	if r.code == 0:
		return "YouTube did not respond"
	var reason := ""
	if r.json is Dictionary and r.json.get("error") is Dictionary:
		var errs: Variant = r.json.error.get("errors", [])
		if errs is Array and errs.size() > 0:
			reason = str(errs[0].get("reason", ""))
	match reason:
		"quotaExceeded": return "Daily API quota used up, resets at midnight Pacific"
		"keyInvalid", "badRequest": return "That API key is not valid"
		"accessNotConfigured": return "Enable the YouTube Data API v3 for this key"
		"liveChatEnded": return "No live chat: the stream has ended"
	return "YouTube error %d %s" % [r.code, reason]

## Video id from any watch, share, live or studio link, else "".
static func video_id(raw: String) -> String:
	var re := RegEx.create_from_string("(?:v=|youtu\\.be/|/live/|/video/|/shorts/)([A-Za-z0-9_-]{11})")
	var m := re.search(raw)
	return m.get_string(1) if m else ""

func _find_chat() -> String:
	var vid := video_id(channel)
	var ids := PackedStringArray()
	if vid != "":
		ids.append(vid)
	else:
		# Uploads playlist + videos.list costs 3 quota units; search.list would cost 100.
		var who := channel.strip_edges().trim_suffix("/").get_file().trim_prefix("@")
		if who == "":
			return "Enter a channel handle or stream link"
		var by := {"part": "contentDetails"}
		if who.begins_with("UC") and who.length() == 24:
			by["id"] = who
		else:
			by["forHandle"] = "@" + who
		var c := _api("channels", by)
		if c.code != 200:
			return explain(c)
		if not (c.json.get("items") is Array) or c.json.items.is_empty():
			return "Channel not found: @" + who
		var pl := str(c.json.items[0].contentDetails.relatedPlaylists.uploads)
		var p := _api("playlistItems", {"part": "contentDetails", "playlistId": pl, "maxResults": 20})
		if p.code != 200:
			return explain(p)
		for it: Dictionary in p.json.get("items", []):
			ids.append(str(it.contentDetails.videoId))
	if ids.is_empty():
		return "No live stream found yet"
	var v := _api("videos", {"part": "liveStreamingDetails", "id": ",".join(ids)})
	if v.code != 200:
		return explain(v)
	for it: Dictionary in v.json.get("items", []):
		var id := str(it.get("liveStreamingDetails", {}).get("activeLiveChatId", ""))
		if id != "":
			_chat_id = id
			return ""
	return "No live stream found yet"

## Poll until the lobby closes. Returns false if the chat ended or errored.
func _poll_lobby() -> bool:
	var opened := Time.get_unix_time_from_system() + _skew - 2.5
	var page := ""
	_set_status(Status.LIVE, "Reading chat")
	while joins_open() and not stopping():
		var q := {"liveChatId": _chat_id, "part": "snippet,authorDetails", "maxResults": 2000}
		if page != "":
			q["pageToken"] = page
		var r := _api("liveChat/messages", q)
		if r.code != 200 or not (r.json is Dictionary):
			var why := explain(r)
			_set_status(Status.RETRYING, why)
			if not _wait(5.0):
				return true
			if why.begins_with("YouTube did not"):
				continue
			return false
		page = str(r.json.get("nextPageToken", ""))
		var items: Array = r.json.get("items", [])
		_count_messages(items.size())
		for it: Dictionary in items:
			var e := parse_item(it, command, opened)
			if not e.is_empty():
				_push(e)
		if r.json.has("offlineAt"):
			_set_status(Status.RETRYING, "No live chat: the stream has ended")
			return false
		var pause := clampf(float(r.json.get("pollingIntervalMillis", 3000)) / 1000.0, 1.5, 10.0)
		var until := Time.get_ticks_msec() + int(pause * 1000.0)
		while Time.get_ticks_msec() < until and joins_open():
			if not _wait(0.1):
				return true
	return true

static func parse_item(it: Dictionary, cmd: String, since := 0.0) -> Dictionary:
	var sn: Variant = it.get("snippet")
	var au: Variant = it.get("authorDetails")
	if not (sn is Dictionary and au is Dictionary) or not is_command(str(sn.get("displayMessage", "")), cmd):
		return {}
	# The first page replays older chat; only messages sent after the lobby opened count.
	if since > 0.0 and Time.get_unix_time_from_datetime_string(str(sn.get("publishedAt", "")).left(19)) < since:
		return {}
	var uid := str(au.get("channelId", ""))
	if uid == "":
		return {}
	var f := 0
	if au.get("isChatSponsor", false): f |= PlayerRegistry.FLAG_SUB
	if au.get("isChatModerator", false) or au.get("isChatOwner", false): f |= PlayerRegistry.FLAG_MOD
	var n := str(au.get("displayName", "viewer"))
	return {"platform": PlayerRegistry.YOUTUBE, "uid": uid, "login": n.trim_prefix("@"), "name": n.trim_prefix("@"), "color": null, "flags": f}
