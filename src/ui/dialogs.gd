class_name Dialogs
extends Control
## Modal panels: channels, settings, codes, past winners. Anything secret stays masked, because this window is on stream.

signal closed

var hub: ChatHub
var _body: VBoxContainer
var _title: Label
var _status := {}
var _codes_label: Label
var _http: HTTPRequest

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(UiKit.INK, 0.72)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed: close())
	add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	cc.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(cc)
	var p := UiKit.panel(Vector2(40, 32), 1.0)
	p.custom_minimum_size.x = 1080
	cc.add_child(p)
	var v := UiKit.vbox(22)
	p.add_child(v)
	var top := UiKit.hbox()
	_title = UiKit.label("", 48, UiKit.TEXT, UiKit.heavy())
	top.add_child(_title)
	top.add_child(UiKit.spacer())
	var x := UiKit.button("Done", close, true, 26)
	x.size_flags_vertical = SIZE_SHRINK_CENTER
	top.add_child(x)
	v.add_child(top)
	_body = UiKit.vbox(20)
	v.add_child(_body)
	_http = HTTPRequest.new()
	_http.timeout = 12.0
	add_child(_http)

func _open(title: String) -> void:
	_title.text = title
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_status.clear()
	visible = true

func close() -> void:
	if not visible:
		return
	visible = false
	Settings.save()
	closed.emit()

func _unhandled_key_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()

func _process(_d: float) -> void:
	if not visible or hub == null or Engine.get_process_frames() % 12 != 0:
		return
	for p: int in _status:
		var s := hub.status(p)
		var l: Label = _status[p]
		var names := {ChatSource.Status.OFF: "Not connected", ChatSource.Status.CONNECTING: "Connecting", ChatSource.Status.LIVE: "Live",
			ChatSource.Status.RETRYING: "Retrying", ChatSource.Status.FAILED: "Problem"}
		var cols := {ChatSource.Status.OFF: UiKit.MUTED, ChatSource.Status.CONNECTING: UiKit.AMBER, ChatSource.Status.LIVE: UiKit.GREEN,
			ChatSource.Status.RETRYING: UiKit.AMBER, ChatSource.Status.FAILED: UiKit.RED}
		l.text = names[s.status] + (": " + s.detail if s.detail != "" else "") + ("  |  %s messages seen" % ResultsStore.comma(s.messages) if s.messages > 0 else "")
		l.add_theme_color_override("font_color", cols[s.status])

func channels() -> void:
	_open("Channels")
	for p in 3:
		var key: String = ["twitch_channel", "kick_channel", "youtube_channel"][p]
		var v := UiKit.vbox(6)
		var h := UiKit.hbox(12)
		var bd := UiKit.badge(p, 24)
		bd.custom_minimum_size.x = 58
		h.add_child(bd)
		var e := UiKit.entry(key, ["Twitch channel name", "Kick channel name", "YouTube handle or stream link"][p])
		e.size_flags_horizontal = SIZE_EXPAND_FILL
		h.add_child(e)
		if p == PlayerRegistry.YOUTUBE:
			var k := UiKit.entry("youtube_key", "API key", true)
			k.custom_minimum_size.x = 260
			h.add_child(k)
		var go := func() -> void: hub.connect_platform(p)
		e.text_submitted.connect(func(_t: String) -> void: go.call())
		h.add_child(UiKit.button("Connect", go))
		h.add_child(UiKit.button("Disconnect", func() -> void: hub.disconnect_platform(p)))
		v.add_child(h)
		var l := UiKit.label("", 19, UiKit.MUTED)
		v.add_child(l)
		_status[p] = l
		_body.add_child(v)
	var yt := UiKit.hbox(12)
	var info := UiKit.label("Twitch and Kick need no login. YouTube only shares chat with an API key, which is free from Google.", 19, UiKit.MUTED)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	yt.add_child(info)
	yt.add_child(UiKit.button("Get a key", func() -> void: OS.shell_open("https://console.cloud.google.com/apis/library/youtube.googleapis.com")))
	_body.add_child(yt)
	_body.add_child(HSeparator.new())
	var r := UiKit.hbox(20)
	var cmd := UiKit.entry("command", "!play")
	cmd.custom_minimum_size.x = 170
	cmd.max_length = 20
	cmd.focus_exited.connect(func() -> void:
		cmd.text = ChatHub.command()
		for src: ChatSource in hub.sources.values(): src.command = ChatHub.command())
	r.add_child(UiKit.field("Join command", cmd))
	r.add_child(UiKit.field("Who can enter", UiKit.options("eligibility", [["everyone", "Everyone"], ["subs", "Subs, VIPs and mods"]])))
	r.add_child(UiKit.field("Most players", UiKit.number("max_players", 2, 200000)))
	var bl := UiKit.entry("blocklist", "names, separated, by commas")
	bl.size_flags_horizontal = SIZE_EXPAND_FILL
	var bf := UiKit.field("Never enter these accounts", bl)
	bf.size_flags_horizontal = SIZE_EXPAND_FILL
	r.add_child(bf)
	_body.add_child(r)
	_body.add_child(UiKit.toggle("skip_past_winners", "Skip anyone who already won since the game was opened"))

func settings(on_graphics: Callable) -> void:
	_open("Settings")
	var h := UiKit.hbox(48)
	_body.add_child(h)
	var a := UiKit.vbox(14)
	a.size_flags_horizontal = SIZE_EXPAND_FILL
	h.add_child(a)
	a.add_child(UiKit.field("Graphics", UiKit.options("quality", [["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"]], on_graphics)))
	a.add_child(UiKit.field("Frame rate limit", UiKit.options("fps_cap", [[60, "60 fps"], [120, "120 fps"], [144, "144 fps"], [240, "240 fps"], [0, "No limit"]], on_graphics)))
	a.add_child(UiKit.toggle("auto_scale", "Lower resolution to hold the frame rate", on_graphics))
	a.add_child(UiKit.toggle("fullscreen", "Full screen (F11)", on_graphics))
	a.add_child(UiKit.toggle("dof", "Depth of field", on_graphics))
	a.add_child(UiKit.toggle("camera_shake", "Camera movement", on_graphics))
	var b := UiKit.vbox(14)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	h.add_child(b)
	for row: Array in [["vol_master", "Volume"], ["vol_music", "Music"], ["vol_sfx", "Effects"], ["vol_ambience", "Marbles"], ["vol_atmosphere", "Atmosphere"]]:
		var s := HSlider.new()
		s.max_value = 1.0
		s.step = 0.01
		s.value = Settings.value(row[0])
		s.custom_minimum_size.y = 30
		var key: String = row[0]
		s.value_changed.connect(func(v: float) -> void: Settings.put(key, v))
		b.add_child(UiKit.field(row[1], s))
	b.add_child(UiKit.toggle("music_on", "Play music (M)"))
	b.add_child(UiKit.toggle("show_joins", "Show who joins"))
	b.add_child(UiKit.toggle("show_tags", "Show names over the leaders"))
	_body.add_child(HSeparator.new())
	var d := UiKit.hbox(12)
	var hook := UiKit.entry("discord_webhook", "Discord webhook URL for your mod channel", true)
	hook.size_flags_horizontal = SIZE_EXPAND_FILL
	d.add_child(hook)
	var note := UiKit.label("", 19, UiKit.MUTED)
	d.add_child(UiKit.button("Send a test", func() -> void:
		post_discord({"username": "Mega Balls", "allowed_mentions": {"parse": []}, "content": "Mega Balls is connected. Winners will be posted here."},
			func(ok: bool, msg: String) -> void:
				note.text = msg
				note.add_theme_color_override("font_color", UiKit.GREEN if ok else UiKit.RED))))
	var f := UiKit.field("Send winners to your moderators", d, "In Discord: channel settings, Integrations, Webhooks. Use a private channel, because prize codes are included.")
	f.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_child(f)
	_body.add_child(note)
	_body.add_child(UiKit.toggle("auto_discord", "Send automatically when a round ends"))

func post_discord(payload: Dictionary, done: Callable) -> void:
	var url := str(Settings.value("discord_webhook")).strip_edges()
	var mock: bool = Settings.read_only and url.begins_with(ChatSource.LOCAL_MOCK)
	if not (mock or url.begins_with("https://discord.com/api/webhooks/") or url.begins_with("https://discordapp.com/api/webhooks/")):
		done.call(false, "Paste a Discord webhook URL first (Settings).")
		return
	if _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_http.cancel_request()
	for c in _http.request_completed.get_connections():
		_http.request_completed.disconnect(c.callable)
	_http.request_completed.connect(func(res: int, code: int, _hd: PackedStringArray, _b: PackedByteArray) -> void:
		var ok := res == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
		done.call(ok, "Sent to Discord" if ok else "Discord refused it (%s)" % (str(code) if code > 0 else "no connection")), CONNECT_ONE_SHOT)
	if _http.request(url, PackedStringArray(["Content-Type: application/json", "User-Agent: MegaBalls/1.0"]), HTTPClient.METHOD_POST, JSON.stringify(payload)) != OK:
		done.call(false, "Could not reach Discord")

func codes() -> void:
	_open("Game codes")
	var info := UiKit.label("One code per line. Each winner gets the next unused code. Codes are never shown on screen: moderators get them from the saved file, the private copy button or Discord.", 21, UiKit.MUTED)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(info)
	_codes_label = UiKit.label("", 64, UiKit.AMBER, UiKit.heavy())
	_body.add_child(_codes_label)
	var h := UiKit.hbox(12)
	h.add_child(UiKit.button("Add from clipboard", func() -> void: _add_codes(DisplayServer.clipboard_get())))
	h.add_child(UiKit.button("Add from a text file", func() -> void:
		DisplayServer.file_dialog_show("Choose a list of codes", "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, PackedStringArray(["*.txt,*.csv;Text files"]),
			func(ok: bool, paths: PackedStringArray, _i: int) -> void:
				if ok and paths.size() > 0: _add_codes(FileAccess.get_file_as_string(paths[0])))))
	h.add_child(UiKit.spacer())
	h.add_child(UiKit.button("Remove all", func() -> void:
		Settings.put("codes", "")
		_add_codes("")))
	_body.add_child(h)
	_add_codes("")

func _add_codes(text: String) -> void:
	var all := ResultsStore.parse_codes(str(Settings.value("codes")) + "\n" + text)
	Settings.put("codes", "\n".join(all))
	_codes_label.text = "%s code%s ready" % [ResultsStore.comma(all.size()), "" if all.size() == 1 else "s"]

func history() -> void:
	_open("Past winners")
	var rounds := ResultsStore.load_history()
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 600
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := UiKit.vbox(8)
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	sc.add_child(v)
	_body.add_child(sc)
	if rounds.is_empty():
		v.add_child(UiKit.label("No rounds yet. Winners are saved here after every round.", 22, UiKit.MUTED))
	for rec in rounds:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiKit.box(UiKit.PANEL_2, Vector2(20, 14)))
		var h := UiKit.hbox(16)
		p.add_child(h)
		var t := UiKit.vbox(2)
		t.size_flags_horizontal = SIZE_EXPAND_FILL
		var names := PackedStringArray()
		for w: Dictionary in (rec.winners as Array).slice(0, 5):
			names.append(str(w.name))
		var more: int = rec.winners.size() - names.size()
		var nl := UiKit.label(", ".join(names) + (" and %d more" % more if more > 0 else ""), 27, UiKit.TEXT, UiKit.bold())
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.clip_text = true
		t.add_child(nl)
		t.add_child(UiKit.label("%s  |  %s, %s  |  %s players%s%s" % [rec.time, rec.mode, rec.rule, ResultsStore.comma(int(rec.players)),
			"  |  " + str(rec.prize) if rec.prize != "" else "", "  |  TEST" if rec.get("test", false) else ""], 19, UiKit.MUTED))
		h.add_child(t)
		var r := rec
		var cp := UiKit.button("Copy", func() -> void: DisplayServer.clipboard_set(ResultsStore.to_text(_ints(r))))
		cp.size_flags_vertical = SIZE_SHRINK_CENTER
		h.add_child(cp)
		var op := UiKit.button("Open folder", func() -> void: OS.shell_open(r.dir))
		op.size_flags_vertical = SIZE_SHRINK_CENTER
		h.add_child(op)
		v.add_child(p)
	var f := UiKit.hbox()
	f.add_child(UiKit.button("Open results folder", func() -> void:
		DirAccess.make_dir_recursive_absolute(Settings.results_dir())
		OS.shell_open(Settings.results_dir())))
	_body.add_child(f)

## JSON turns every number into a float; places must print as whole numbers.
func _ints(rec: Dictionary) -> Dictionary:
	var r := rec.duplicate(true)
	r.players = int(r.players)
	for w: Dictionary in r.winners:
		w.place = int(w.place)
	return r
