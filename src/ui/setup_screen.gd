class_name SetupScreen
extends Control
## The whole game is set up on this one screen: pick a mode, say who wins what, open the lobby.

signal open_lobby
signal preview_changed
signal show_channels
signal show_settings
signal show_history
signal show_codes

const MODES := [
	{"id": 0, "title": "Race", "line": "First marble home", "img": "race"},
	{"id": 3, "title": "Knockout race", "line": "Every gate cuts the field", "img": "knockout"},
	{"id": 1, "title": "Death match", "line": "Last marble rolling", "img": "deathmatch"},
	{"id": 2, "title": "Plinko", "line": "Biggest slot wins", "img": "plinko"},
	{"id": 4, "title": "Coin pusher", "line": "First coin over the edge", "img": "coins"},
]

var hub: ChatHub
var _cards := {}
var _chips: Array[Dictionary] = []
var _rule_n: LineEdit
var _prize_title: LineEdit
var _codes_btn: Button
var _length_field: Control
var _open_btn: Button
var _note: Label

static func mode_title(id: int) -> String:
	for m: Dictionary in MODES:
		if m.id == id:
			return m.title
	return "Race"

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var shade := TextureRect.new()       # keeps controls readable over any backdrop
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.16, 0.36, 0.62, 1.0])
	g.colors = PackedColorArray([Color(UiKit.INK, 0.82), Color(UiKit.INK, 0.25), Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.72), Color(UiKit.INK, 0.96)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0); gt.fill_to = Vector2(0, 1)
	shade.texture = gt
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for s: String in ["left", "right"]: m.add_theme_constant_override("margin_" + s, 56)
	m.add_theme_constant_override("margin_top", 36)
	m.add_theme_constant_override("margin_bottom", 44)
	add_child(m)
	var col := UiKit.vbox(22)
	m.add_child(col)
	col.add_child(_top_bar())
	col.add_child(UiKit.spacer())
	col.add_child(_mode_row())
	col.add_child(_options_row())
	refresh()

func _top_bar() -> Control:
	var h := UiKit.hbox(12)
	h.add_child(UiKit.over_scene(UiKit.label("MEGA BALLS", 76, UiKit.TEXT, UiKit.heavy())))
	h.add_child(UiKit.spacer())
	for p in 3:
		var b := Button.new()
		b.size_flags_vertical = SIZE_SHRINK_CENTER
		b.custom_minimum_size = Vector2(210, 56)
		b.pressed.connect(func() -> void: show_channels.emit())
		var row := UiKit.hbox(10)
		row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		row.offset_left = 14; row.offset_right = -14
		row.mouse_filter = MOUSE_FILTER_IGNORE
		var bd := UiKit.badge(p, 19)
		bd.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(bd)
		var l := UiKit.label("", 21)
		l.size_flags_horizontal = SIZE_EXPAND_FILL
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.clip_text = true
		row.add_child(l)
		b.add_child(row)
		h.add_child(b)
		_chips.append({"label": l, "button": b})
	for pair: Array in [["Winners", show_history], ["Settings", show_settings]]:
		var sig: Signal = pair[1]
		var b := UiKit.button(pair[0], func() -> void: sig.emit())
		b.size_flags_vertical = SIZE_SHRINK_CENTER
		b.custom_minimum_size.y = 56
		h.add_child(b)
	var q := UiKit.button("Quit", func() -> void: get_tree().quit())
	q.size_flags_vertical = SIZE_SHRINK_CENTER
	q.custom_minimum_size.y = 56
	h.add_child(q)
	return h

func _mode_row() -> Control:
	var h := UiKit.hbox(16)
	for md: Dictionary in MODES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 236)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.clip_contents = true
		b.toggle_mode = true
		for s: String in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(s, UiKit.box(UiKit.PANEL_2, Vector2.ZERO, 4))
		var path := "res://assets/ui/mode_%s.jpg" % md.img
		var tr := TextureRect.new()
		if ResourceLoader.exists(path):
			tr.texture = load(path)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		tr.mouse_filter = MOUSE_FILTER_IGNORE
		b.add_child(tr)
		var slab := PanelContainer.new()
		slab.add_theme_stylebox_override("panel", UiKit.box(Color(UiKit.INK, 0.86), Vector2(18, 8), 0))
		slab.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
		slab.grow_vertical = GROW_DIRECTION_BEGIN
		slab.mouse_filter = MOUSE_FILTER_IGNORE
		var v := UiKit.vbox(0)
		v.mouse_filter = MOUSE_FILTER_IGNORE
		var tl := UiKit.label(md.title, 38, UiKit.TEXT, UiKit.heavy())
		v.add_child(tl)
		v.add_child(UiKit.label(md.line, 21, UiKit.MUTED))
		slab.add_child(v)
		b.add_child(slab)
		var frame := Panel.new()
		frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		frame.mouse_filter = MOUSE_FILTER_IGNORE
		frame.add_theme_stylebox_override("panel", UiKit.box(Color.TRANSPARENT, Vector2.ZERO, 4, UiKit.AMBER, 5))
		b.add_child(frame)
		var id: int = md.id
		b.pressed.connect(func() -> void:
			Sfx.play("click", -6.0)
			var changed: bool = Settings.value("mode") != id
			Settings.put("mode", id)
			refresh()
			if changed: preview_changed.emit())
		_cards[id] = {"button": b, "frame": frame, "title": tl, "img": tr}
		h.add_child(b)
	return h

func _options_row() -> Control:
	var p := UiKit.panel(Vector2(26, 20))
	var h := UiKit.hbox(26)
	p.add_child(h)
	var rules := []
	for r: Dictionary in RoundRules.RULES:
		rules.append([r.id, r.title])
	var wr := UiKit.hbox(8)
	wr.add_child(UiKit.options("win_rule", rules, refresh))
	_rule_n = UiKit.number("win_n", 1, 1000)
	wr.add_child(_rule_n)
	h.add_child(UiKit.field("Who wins", wr))
	var prizes := []
	for z: Dictionary in ResultsStore.PRIZES:
		prizes.append([z.id, z.title])
	var pr := UiKit.hbox(8)
	pr.add_child(UiKit.options("prize_type", prizes, refresh))
	_prize_title = UiKit.entry("prize_title", "Prize name (optional)")
	_prize_title.custom_minimum_size.x = 250
	_prize_title.max_length = 60
	pr.add_child(_prize_title)
	_codes_btn = UiKit.button("Codes", func() -> void: show_codes.emit())
	pr.add_child(_codes_btn)
	h.add_child(UiKit.field("Prize", pr))
	h.add_child(UiKit.field("Scene", UiKit.options("theme", [["studio", "Atelier"], ["neon", "Neon Harbour"], ["sunset", "Skyline"]], func() -> void: preview_changed.emit())))
	_length_field = UiKit.field("Length", UiKit.options("length", [["short", "Short"], ["medium", "Medium"], ["long", "Long"]]))
	h.add_child(_length_field)
	h.add_child(UiKit.field("Lobby closes", UiKit.options("countdown", [[0, "When I press start"], [30, "After 30 s"], [60, "After 1 min"], [90, "After 1½ min"], [120, "After 2 min"], [300, "After 5 min"]])))
	h.add_child(UiKit.spacer())
	var v := UiKit.vbox(4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_open_btn = UiKit.button("OPEN LOBBY", func() -> void: open_lobby.emit(), true, 44)
	v.add_child(_open_btn)
	_note = UiKit.label("", 18, UiKit.MUTED)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_note)
	h.add_child(v)
	return p

func refresh() -> void:
	var mode: int = Settings.value("mode")
	for id: int in _cards:
		var on := id == mode
		_cards[id].button.set_pressed_no_signal(on)
		_cards[id].frame.visible = on
		_cards[id].title.add_theme_color_override("font_color", UiKit.AMBER if on else UiKit.TEXT)
		_cards[id].img.modulate = Color.WHITE if on else Color(0.72, 0.72, 0.74)
	_rule_n.visible = Settings.value("win_rule") in ["topn", "lastn", "place", "random"]
	var pt: String = Settings.value("prize_type")
	_prize_title.visible = pt != "none"
	_codes_btn.visible = pt == "code"
	_codes_btn.text = "Codes (%d)" % ResultsStore.parse_codes(Settings.value("codes")).size()
	_length_field.visible = mode in [WorldDef.Mode.RACE, WorldDef.Mode.KNOCKOUT, WorldDef.Mode.DEATHMATCH, WorldDef.Mode.COINS]

func _process(_d: float) -> void:
	if not is_visible_in_tree() or hub == null or Engine.get_process_frames() % 15 != 0:
		return
	var live := 0
	for p in 3:
		var s := hub.status(p)
		var l: Label = _chips[p].label
		var chan := str(Settings.value(["twitch_channel", "kick_channel", "youtube_channel"][p])).strip_edges()
		match s.status:
			ChatSource.Status.OFF:
				l.text = "Connect"
				l.add_theme_color_override("font_color", UiKit.MUTED)
			ChatSource.Status.LIVE:
				live += 1
				l.text = chan
				l.add_theme_color_override("font_color", UiKit.GREEN)
			ChatSource.Status.CONNECTING:
				l.text = "Connecting"
				l.add_theme_color_override("font_color", UiKit.AMBER)
			_:
				l.text = "Needs attention"
				l.add_theme_color_override("font_color", UiKit.RED)
		_chips[p].button.tooltip_text = s.detail
	_note.text = "%d chat%s connected" % [live, "" if live == 1 else "s"] if live > 0 else "No chat connected yet, test players only"
