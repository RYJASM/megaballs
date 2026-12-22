extends Node
## Connects to real public channels and reports health. No viewer names are printed.
## godot --headless --path . res://tests/chat_live.tscn -- --twitch=a,b --kick=c --seconds=15
var srcs: Array[ChatSource] = []
var secs := 15.0
var joins := 0
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--twitch="): _add(TwitchSource.new(), v)
		if a.begins_with("--kick="): _add(KickSource.new(), v)
		if a.begins_with("--youtube="):
			var y := YouTubeSource.new(); y.api_key = "invalid-key-for-error-path"; _add(y, v)
		if a.begins_with("--seconds="): secs = float(v)
	await get_tree().create_timer(secs).timeout
	for s in srcs:
		var e := s.drain(100000)
		joins += e.size()
		var valid := e.all(func(x: Dictionary) -> bool: return x.uid != "" and x.name != "")
		print(s.channel, "  ", ChatSource.Status.keys()[s.snapshot().status], "  ", s.snapshot().detail, "  messages=", s.snapshot().messages, "  matched=", e.size(), "  valid=", valid)
	var t := Time.get_ticks_msec()
	for s in srcs: s.stop()
	print("clean stop in ", Time.get_ticks_msec() - t, " ms")
	get_tree().quit()
func _add(s: ChatSource, chan: String) -> void:
	s.channel = chan; s.command = ""   # empty prefix: every message counts as a match, which exercises the full parser
	s.set_joins_open(true); s.start(); srcs.append(s)
