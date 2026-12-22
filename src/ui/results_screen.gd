class_name ResultsScreen
extends Control
## Winners, and everything needed to hand them over. Codes are assigned but never drawn here.

signal play_again
signal main_menu
signal pass_winner(row: int)
signal send_discord

var rec := {}
var dir := ""
var _list: VBoxContainer
var _head: Label
var _sub: Label
var _saved: Label
var _private: Button
var _discord: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false
	var p := UiKit.panel(Vector2(36, 28), 0.95)
	p.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	p.offset_left = -860; p.offset_right = -56; p.offset_top = 48; p.offset_bottom = -48
	add_child(p)
	var v := UiKit.vbox(14)
	p.add_child(v)
	_head = UiKit.label("WINNERS", 84, UiKit.AMBER, UiKit.heavy())
	v.add_child(_head)
	_sub = UiKit.label("", 25, UiKit.MUTED)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sub)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = UiKit.vbox(8)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	sc.add_child(_list)
	v.add_child(sc)
	_saved = UiKit.label("", 19, UiKit.MUTED)
	_saved.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_saved.clip_text = true
	v.add_child(_saved)
	var share := UiKit.hbox(10)
	share.add_child(UiKit.button("Copy winners", func() -> void: _copy(false)))
	_private = UiKit.button("Copy with codes", func() -> void: _copy(true))
	_private.tooltip_text = "Private: includes prize codes. Paste it to a moderator, not into chat."
	share.add_child(_private)
	_discord = UiKit.button("Send to Discord", func() -> void: send_discord.emit())
	share.add_child(_discord)
	share.add_child(UiKit.button("Open folder", func() -> void: OS.shell_open(dir)))
	v.add_child(share)
	var nav := UiKit.hbox(12)
	var again := UiKit.button("PLAY AGAIN", func() -> void: play_again.emit(), true, 42)
	again.size_flags_horizontal = SIZE_EXPAND_FILL
	again.size_flags_stretch_ratio = 1.7
	nav.add_child(again)
	var menu := UiKit.button("Main menu", func() -> void: main_menu.emit(), false, 28)
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	nav.add_child(menu)
	v.add_child(nav)

func note(text: String, good := true) -> void:
	_saved.text = text
	_saved.add_theme_color_override("font_color", UiKit.GREEN if good else UiKit.RED)

func _copy(private: bool) -> void:
	DisplayServer.clipboard_set(ResultsStore.to_text(rec, private))
	note("Copied, with codes. Send it privately." if private else "Copied. Paste it to your moderators.")

func present(r: Dictionary, saved_dir: String) -> void:
	rec = r
	dir = saved_dir
	visible = true
	_head.text = "WINNER" if rec.winners.size() == 1 else "WINNERS"
	_sub.text = "%s, %s of %s players%s%s" % [rec.mode, (rec.rule as String).to_lower(), ResultsStore.comma(rec.players),
		"  |  Prize: " + rec.prize if rec.prize != "" else "", "  |  Test round" if rec.test else ""]
	_private.visible = rec.prize_type == "code"
	refresh()
	if dir != "":
		note("Saved. Documents is blocked by Windows, so use Open folder." if Settings.results_fallback else "Saved in Documents / Mega Balls Results")   # never the full path: it contains the Windows user name
	else:
		note("Could not save the results file. Copy the winners now.", false)

func refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var one: bool = rec.winners.size() <= 3
	for i in rec.winners.size():
		var w: Dictionary = rec.winners[i]
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UiKit.box(UiKit.PANEL_2, Vector2(18, 12 if one else 6)))
		var h := UiKit.hbox(16)
		row.add_child(h)
		var pl := UiKit.label(ResultsStore.ordinal(w.place), 46 if one else 32, UiKit.AMBER, UiKit.heavy())
		pl.custom_minimum_size.x = 96
		h.add_child(pl)
		var v := UiKit.vbox(0)
		v.size_flags_horizontal = SIZE_EXPAND_FILL
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var nm := UiKit.label(w.name, 46 if one else 30, UiKit.TEXT, UiKit.bold())
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nm.clip_text = true
		v.add_child(nm)
		if rec.prize_type == "code" and w.code == "" and not rec.test:
			v.add_child(UiKit.label("No code left for this winner", 19, UiKit.RED))
		h.add_child(v)
		h.add_child(UiKit.badge(PlayerRegistry.PLATFORM_NAMES.find(w.platform), 22))
		var ps := UiKit.button("Pass", func() -> void: pass_winner.emit(i), false, 18)
		ps.tooltip_text = "Not here or not eligible? Give this prize to the next player in line."
		ps.size_flags_vertical = SIZE_SHRINK_CENTER
		h.add_child(ps)
		_list.add_child(row)
