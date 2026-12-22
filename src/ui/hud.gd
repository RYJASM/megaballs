class_name Hud
extends Control
## Everything on screen during a round: the call to join, live standings, feeds and big moments.
## Host-only controls appear when the mouse moves and hide again, so the stream stays clean.

signal start_now
signal add_time
signal add_test(n: int)
signal back
signal end_round
signal pick_camera(i: int)
signal auto_camera
signal spotlight(slot: int)

var feed := Widgets.Feed.new()
var standings := Widgets.Standings.new()
var tags := Widgets.NameTags.new()
var progress := Widgets.Progress.new()

var _lobby: Control
var _join_line: HBoxContainer
var _cmd: Label
var _where: Label
var _count: Label
var _count_note: Label
var _timer: Label
var _timer_note: Label
var _host_lobby: Control
var _race: Control
var _mode: Label
var _rule: Label
var _stat: Label
var _stat_note: Label
var _host_race: Control
var _cams: HBoxContainer
var _auto_btn: Button
var _big: Label
var _sub: Label
var _start_btn: Button
var unit := "marble"
var _idle := 0.0
var _big_t := 99.0
var _big_hold := 1.0

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	tags.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	tags.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(tags)
	_build_lobby()
	_build_race()
	feed.mouse_filter = MOUSE_FILTER_IGNORE
	feed.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	feed.offset_left = 56; feed.offset_right = 760; feed.offset_top = -420; feed.offset_bottom = -52
	add_child(feed)
	var c := UiKit.vbox(0)
	c.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	c.offset_top = -120
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	c.mouse_filter = MOUSE_FILTER_IGNORE
	_big = UiKit.over_scene(UiKit.label("", 230, UiKit.TEXT, UiKit.heavy()))
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub = UiKit.over_scene(UiKit.label("", 52, UiKit.AMBER, UiKit.bold()))
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_child(_big)
	c.add_child(_sub)
	add_child(c)

func _build_lobby() -> void:
	_lobby = Control.new()
	_lobby.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_lobby.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_lobby)
	# Call to action: the one thing viewers must read.
	var cta := UiKit.panel(Vector2(44, 20), 0.92)
	cta.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	cta.grow_horizontal = GROW_DIRECTION_BOTH
	cta.offset_top = 48
	var v := UiKit.vbox(2)
	cta.add_child(v)
	_join_line = UiKit.hbox(20)
	_join_line.alignment = BoxContainer.ALIGNMENT_CENTER
	_join_line.add_child(UiKit.label("TYPE", 76, UiKit.TEXT, UiKit.heavy()))
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", UiKit.box(UiKit.AMBER, Vector2(24, 0)))
	_cmd = UiKit.label("!play", 76, UiKit.INK, UiKit.heavy())
	chip.add_child(_cmd)
	_join_line.add_child(chip)
	_join_line.add_child(UiKit.label("IN CHAT TO JOIN", 76, UiKit.TEXT, UiKit.heavy()))
	v.add_child(_join_line)
	_where = UiKit.label("", 26, UiKit.MUTED)
	_where.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_where)
	_lobby.add_child(cta)

	var cnt := UiKit.vbox(-22)
	cnt.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	cnt.position = Vector2(56, 24)
	_count = UiKit.over_scene(UiKit.label("0", 170, UiKit.TEXT, UiKit.heavy()))
	_count_note = UiKit.over_scene(UiKit.label("marbles in", 40, UiKit.TEXT, UiKit.bold()))
	cnt.add_child(_count)
	cnt.add_child(_count_note)
	_lobby.add_child(cnt)

	var tm := UiKit.vbox(-22)
	tm.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	tm.grow_horizontal = GROW_DIRECTION_BEGIN
	tm.offset_right = -56; tm.offset_top = 24
	_timer = UiKit.over_scene(UiKit.label("", 170, UiKit.AMBER, UiKit.heavy()))
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_timer_note = UiKit.over_scene(UiKit.label("until the start", 40, UiKit.TEXT, UiKit.bold()))
	_timer_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tm.add_child(_timer)
	tm.add_child(_timer_note)
	_lobby.add_child(tm)

	var host := UiKit.panel(Vector2(18, 14))
	host.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	host.grow_horizontal = GROW_DIRECTION_BEGIN
	host.grow_vertical = GROW_DIRECTION_BEGIN
	host.offset_right = -56; host.offset_bottom = -52
	var h := UiKit.hbox(10)
	host.add_child(h)
	h.add_child(UiKit.button("Back", func() -> void: back.emit()))
	var mb := MenuButton.new()
	mb.text = "Add test players"
	mb.flat = false
	for s: String in ["normal", "hover", "pressed", "focus"]:
		mb.add_theme_stylebox_override(s, UiKit.theme().get_stylebox(s, "Button"))
	mb.add_theme_font_override("font", UiKit.font("Barlow-SemiBold"))
	var sizes: Array[int] = [25, 100, 1000, 10000, 50000, 200000]
	for n in sizes:
		mb.get_popup().add_item("%s players" % ResultsStore.comma(n))
	mb.get_popup().index_pressed.connect(func(i: int) -> void: add_test.emit(sizes[i]))
	h.add_child(mb)
	h.add_child(UiKit.button("+30 s", func() -> void: add_time.emit()))
	_start_btn = UiKit.button("START", func() -> void: start_now.emit(), true, 34)
	h.add_child(_start_btn)
	_host_lobby = host
	_lobby.add_child(host)

func _build_race() -> void:
	_race = Control.new()
	_race.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_race.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_race)
	var tl := UiKit.vbox(-8)
	var slab := UiKit.panel(Vector2(24, 12), 0.62)
	slab.position = Vector2(56, 48)
	slab.mouse_filter = MOUSE_FILTER_IGNORE
	slab.add_child(tl)
	tags.keep_out = [slab, standings, progress, feed]
	_mode = UiKit.over_scene(UiKit.label("", 46, UiKit.TEXT, UiKit.heavy()))
	_rule = UiKit.over_scene(UiKit.label("", 28, UiKit.AMBER, UiKit.bold()))
	_stat = UiKit.over_scene(UiKit.label("", 104, UiKit.TEXT, UiKit.heavy()))
	_stat_note = UiKit.over_scene(UiKit.label("", 30, UiKit.TEXT, UiKit.bold()))
	for l: Label in [_mode, _rule, _stat, _stat_note]:
		tl.add_child(l)
	_race.add_child(slab)
	standings.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	standings.offset_left = -56 - 440; standings.offset_right = -56; standings.offset_top = 48; standings.offset_bottom = 48 + 46 * 11 + 10
	standings.picked.connect(func(s: int) -> void: spotlight.emit(s))
	_race.add_child(standings)
	progress.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	progress.offset_left = 540; progress.offset_right = -730; progress.offset_top = -120; progress.offset_bottom = -44
	progress.mouse_filter = MOUSE_FILTER_IGNORE
	_race.add_child(progress)
	var host := UiKit.panel(Vector2(14, 10))
	host.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	host.grow_horizontal = GROW_DIRECTION_BEGIN
	host.grow_vertical = GROW_DIRECTION_BEGIN
	host.offset_right = -56; host.offset_bottom = -44
	var h := UiKit.hbox(8)
	host.add_child(h)
	_cams = UiKit.hbox(8)
	h.add_child(_cams)
	h.add_child(UiKit.button("End now", func() -> void: end_round.emit()))
	_host_race = host
	_race.add_child(host)

func set_cameras(names: Array) -> void:
	for c in _cams.get_children():
		c.queue_free()
	_auto_btn = UiKit.button("Auto", func() -> void: auto_camera.emit())
	_auto_btn.tooltip_text = "Automatic camera (0)"
	_cams.add_child(_auto_btn)
	for i in names.size():
		var b := UiKit.button(str(i + 1), func() -> void: pick_camera.emit(i))
		b.tooltip_text = "%s camera (%d)" % [(names[i] as String).capitalize(), i + 1]
		_cams.add_child(b)

func show_lobby(cfg: Dictionary, where: String) -> void:
	visible = true
	_lobby.visible = true
	_race.visible = false
	tags.visible = false
	feed.clear()
	_cmd.text = ChatHub.command()
	_where.text = where
	set_count(0, 200000)
	_set_heading(cfg)

func _set_heading(cfg: Dictionary) -> void:
	_mode.text = (cfg.mode_title as String).to_upper()
	_rule.text = RoundRules.title(cfg.win_rule, cfg.win_n) + (" wins " + ResultsStore.prize_label(cfg) if ResultsStore.prize_label(cfg) != "" else "")

func show_race(cfg: Dictionary, world: WorldDef) -> void:
	_lobby.visible = false
	_race.visible = true
	tags.clear()
	tags.visible = Settings.value("show_tags")
	progress.world = world
	progress.visible = world.is_track()
	progress.lead = 0.0
	progress.tail = 0.0
	progress.gates_closed = 0
	standings.rows = []
	standings.spotlight = -1
	feed.clear()
	_set_heading(cfg)

func set_count(n: int, cap: int) -> void:
	_count.text = ResultsStore.comma(n)
	_count.add_theme_font_size_override("font_size", 170 if n < 10000 else 120)
	var what := "%s%s in" % [unit, "" if n == 1 else "s"]
	_count_note.text = what + ", lobby full" if n >= cap else what
	_start_btn.disabled = n < 1

func set_timer(t: float) -> void:
	_timer.visible = t > 0.0
	_timer_note.visible = t > 0.0
	_timer.text = UiKit.clock(t)
	_timer.add_theme_color_override("font_color", UiKit.RED if t <= 10.0 else UiKit.AMBER)

func set_stat(big: String, note: String) -> void:
	_stat.text = big
	_stat_note.text = note

func banner(text: String, sub := "", hold := 1.0, size := 230) -> void:
	_big.text = text
	_big.add_theme_font_size_override("font_size", size)
	_sub.text = sub
	_big_t = 0.0
	_big_hold = hold

func hide_banner() -> void:
	_big_t = 99.0

func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and (e as InputEventMouseMotion).relative.length() > 1.0:
		_idle = 0.0

func _process(d: float) -> void:
	if not visible:
		return
	_idle += d
	_host_race.modulate.a = move_toward(_host_race.modulate.a, 1.0 if _idle < 3.0 else 0.0, d * 5.0)
	_host_race.visible = _host_race.modulate.a > 0.01
	_big_t += d
	var a := clampf(minf(_big_t * 9.0, (_big_hold - _big_t) * 4.0), 0.0, 1.0)
	_big.modulate.a = a
	_sub.modulate.a = a
	tags.banner = Rect2()
	if a > 0.05:
		for l: Label in [_big, _sub]:
			if l.text != "":
				var w := l.get_theme_font("font").get_string_size(l.text, 0, -1, l.get_theme_font_size("font_size")).x
				var r := Rect2(l.global_position + Vector2((l.size.x - w) * 0.5, 0), Vector2(w, l.size.y))
				tags.banner = tags.banner.merge(r) if tags.banner.has_area() else r
	_big.pivot_offset = _big.size * 0.5
	_big.scale = Vector2.ONE * (1.0 + 0.35 * exp(-_big_t * 14.0))
