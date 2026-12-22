extends Control
## YouTube and Discord end to end against tests/mock_server.py:  -- --port=8765
var port := "8765"
var fails := 0

func check(ok: bool, what: String) -> void:
	print("RESULT %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok: fails += 1

func source(chan: String, key: String) -> YouTubeSource:
	var y := YouTubeSource.new()
	y.base = "http://127.0.0.1:" + port
	y.channel = chan; y.api_key = key; y.command = "!play"
	y.start()
	return y

func until(f: Callable, s: float) -> bool:
	var t := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - t > s * 1000.0: return false
		await get_tree().process_frame
	return true

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="): port = a.get_slice("=", 1)
	var y := source("https://www.youtube.com/@streamer", "good")
	check(await until(func() -> bool: return y.snapshot().status == ChatSource.Status.LIVE, 5.0), "finds the live stream from a channel link")
	y.set_joins_open(true)
	var reg := PlayerRegistry.new()
	reg.configure(200000, "everyone", "", {})
	check(await until(func() -> bool:
		for e in y.drain(10000): reg.join(e)
		return reg.size() >= 1002, 9.0), "reads three pages of chat")
	check(reg.size() == 1002, "1,002 entrants: old, repeated and near-miss messages left out (%d)" % reg.size())
	check(reg.index_of(PlayerRegistry.YOUTUBE, "UCviewer%016d" % 1) == -1, "a !play from before the lobby opened does not count")
	var member := reg.index_of(PlayerRegistry.YOUTUBE, "UCviewer%016d" % 4)
	check(member >= 0 and reg.flags[member] == PlayerRegistry.FLAG_SUB and reg.names[member] == "Viewer4", "channel members are recognised")
	y.set_joins_open(false); y.stop()
	var q := source("@streamer", "no-quota")
	await until(func() -> bool: return q.snapshot().status == ChatSource.Status.FAILED, 4.0)
	check("quota" in q.snapshot().detail, "quota error is explained: " + q.snapshot().detail)
	q.stop()
	var d := Dialogs.new()
	add_child(d)
	var rec := {"id": "t", "mode": "Race", "rule": "Top 3", "players": 1002, "prize": "Game code", "test": false,
		"winners": [{"place": 1, "name": "@everyone *hi*", "platform": "YouTube", "url": "", "code": "AAAA-1"}]}
	for path: String in ["/hook", "/gone"]:
		Settings.put("discord_webhook", "http://127.0.0.1:" + port + path)
		var got := []
		d.post_discord(ResultsStore.discord_payload(rec), func(ok: bool, m: String) -> void: got.append_array([ok, m]))
		await until(func() -> bool: return got.size() > 0, 5.0)
		check(got.size() > 0 and got[0] == (path == "/hook"), "Discord %s: %s" % [path, got[1] if got.size() > 1 else "no answer"])
	var h := HTTPRequest.new()
	add_child(h)
	h.request("http://127.0.0.1:" + port + "/hook/last")
	var r: Array = await h.request_completed
	var p: Dictionary = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8())
	check(p.allowed_mentions.parse.is_empty() and "||AAAA-1||" in p.embeds[0].description, "Discord got the winner, the code behind a spoiler, and no pings")
	print("RESULT mock APIs ", "OK" if fails == 0 else "BAD %d" % fails)
	get_tree().quit(fails)
