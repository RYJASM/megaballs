extends Node3D
## Mega Balls: round lifecycle. Menu -> lobby (chat joins) -> countdown -> live round -> results.

enum State { MENU, LOBBY, COUNTDOWN, LIVE, WRAP, RESULTS }

const TIME_LIMIT := {WorldDef.Mode.RACE: 240.0, WorldDef.Mode.KNOCKOUT: 240.0, WorldDef.Mode.DEATHMATCH: 180.0, WorldDef.Mode.PLINKO: 110.0, WorldDef.Mode.COINS: 150.0}
const BRAWL_TIME := {"short": 40.0, "medium": 62.0, "long": 95.0}
const ROUND_MUSIC := {WorldDef.Mode.RACE: "race", WorldDef.Mode.KNOCKOUT: "knock", WorldDef.Mode.DEATHMATCH: "brawl", WorldDef.Mode.PLINKO: "plinko", WorldDef.Mode.COINS: "coins"}
const ATTRACT_MARBLES := 900

var state: int = State.MENU
var cfg := {}
var reg := PlayerRegistry.new()
var past_winners := {}
var hub := ChatHub.new()
var stage := Stage.new()
var sim := MarbleSim.new()
var cam := Director.new()
var podium := Podium.new()
var visual: WorldVisual
var world: WorldDef

var setup := SetupScreen.new()
var hud := Hud.new()
var results := ResultsScreen.new()
var dialogs := Dialogs.new()
var fade := Widgets.Fade.new()

var force_auto_scale := false             ## automated tests run at a fixed resolution unless they ask
var sim_speed := 1.0                      ## >1 only in automated tests
var _marble_mat := ShaderMaterial.new()
var _coin_mat := ShaderMaterial.new()
var _slot_player := PackedInt32Array()    ## body slot -> registry index, -1 for house coins
var _pending := PackedInt32Array()        ## looks waiting to be spawned
var _seed := 0
var _lobby_left := 0.0
var _count := 0.0
var _shuffle_task := -1
var _shuffled := {}
var _round_t := 0.0
var _wrap_t := 0.0
var _finishers: Array[Dictionary] = []    ## best-so-far finish list for display, capped
var _finish_n := 0
var _elim_n := 0
var _need := 0
var _first_shown := false
var _last_slot := -1                      ## most recent finisher, for the "last place" call
var _start_step := 0                      ## physics step of the gun, so finish times start from zero
var _gates_seen := 0
var _last_board := 0.0
var _last_ko := 0.0
var _join_rush := 0.0                    ## arrivals lately, so a flood of joins sounds softer, not busier
var _ranking := PackedInt32Array()        ## registry indices, best first
var _passed := {}                         ## places already offered to someone
var _scale := 1.0
var _scale_t := 0.0
var _preview_t := -1.0
var _busy := false
var _finalizing := false
var _bed_rain := false
var _board_finishers := 0

func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	add_child(stage)
	add_child(cam)
	cam.current = true
	add_child(sim)
	add_child(podium)
	podium.visible = false
	add_child(hub)
	cam.sim = sim
	cam.stage = stage
	cam.podium_center = Podium.WHERE
	_marble_mat.shader = load("res://src/render/marble.gdshader")
	_coin_mat.shader = load("res://src/render/coin.gdshader")
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	layer.add_child(root)
	setup.hub = hub
	dialogs.hub = hub
	for c: Control in [hud, results, setup, dialogs, fade]:
		root.add_child(c)
	hud.tags.cam = cam
	_wire()
	if sim.error_text != "":
		_fatal(sim.error_text)
		return
	apply_graphics()
	hub.joined.connect(_on_joined)
	sim.events_logged.connect(_on_events)
	var auto := _find_autotest()
	if auto == null:
		hub.connect_all()
		_fit_window()
	hud.visible = false
	_load_backdrop()
	_prewarm()
	Music.scene("menu", Settings.value("theme"), 3.0)
	if auto != null:
		add_child(auto)

## Open maximised when a 1080p window plus its title bar would not fit on this screen.
func _fit_window() -> void:
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	var room := DisplayServer.screen_get_usable_rect().size
	var need := DisplayServer.window_get_size_with_decorations()
	if need.x > room.x or need.y > room.y:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)

func _find_autotest() -> Node:
	if not OS.get_cmdline_user_args().has("--autotest") or not ResourceLoader.exists("res://tests/autotest.gd"):
		return null
	var n := Node.new()
	n.set_script(load("res://tests/autotest.gd"))
	n.set("game", self)
	return n

func _wire() -> void:
	setup.open_lobby.connect(open_lobby)
	setup.preview_changed.connect(func() -> void: _preview_t = 0.35)
	setup.show_channels.connect(dialogs.channels)
	setup.show_settings.connect(func() -> void: dialogs.settings(apply_graphics))
	setup.show_history.connect(dialogs.history)
	setup.show_codes.connect(dialogs.codes)
	dialogs.closed.connect(setup.refresh)
	hud.start_now.connect(start_round)
	hud.add_time.connect(func() -> void: _lobby_left = maxf(_lobby_left, 0.0) + 30.0)
	hud.add_test.connect(func(n: int) -> void: hub.add_test_players(n))
	hud.back.connect(to_menu)
	hud.end_round.connect(func() -> void: if state == State.LIVE: _begin_wrap())
	hud.pick_camera.connect(cam.choose)
	hud.auto_camera.connect(func() -> void:
		cam.auto = true
		cam.free_fly = false
		sim.focus_slot = -1)
	hud.spotlight.connect(func(slot: int) -> void: sim.focus_slot = -1 if sim.focus_slot == slot else slot)
	results.play_again.connect(func() -> void:
		_remember_winners()
		open_lobby())
	results.main_menu.connect(func() -> void:
		_remember_winners()
		to_menu())
	results.pass_winner.connect(_pass_winner)
	results.send_discord.connect(_send_discord)

func _fatal(msg: String) -> void:
	setup.visible = false
	var l := UiKit.label(msg, 34)
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dialogs.get_parent().add_child(l)
	fade.color.a = 0.0
	set_process(false)

func apply_graphics() -> void:
	var q := Settings.quality()
	var vp := get_viewport()
	vp.msaa_3d = q.msaa
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q.msaa == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	stage.apply_quality(q)
	RenderingServer.directional_shadow_atlas_set_size(q.shadow_size, true)
	sim.shadow_range = q.marble_shadow
	sim.lod_bias = q.lod
	cam.dof_enabled = Settings.value("dof")
	cam.shake_enabled = Settings.value("camera_shake")
	if not Settings.read_only:
		Engine.max_fps = Settings.value("fps_cap")
		# Many cards have no mailbox mode and fall back to plain v-sync, which would hold a 60 Hz monitor at 60 fps.
		var hz := DisplayServer.screen_get_refresh_rate()
		var slow_screen := hz > 0.0 and (Engine.max_fps == 0 or hz < Engine.max_fps - 5)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED if slow_screen else DisplayServer.VSYNC_ENABLED)
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if Settings.value("fullscreen") else DisplayServer.WINDOW_MODE_MAXIMIZED
		if Settings.value("fullscreen") != (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN):
			DisplayServer.window_set_mode(want)
	if not Settings.value("auto_scale"):
		_scale = 1.0
		vp.scaling_3d_scale = 1.0

# --- levels ------------------------------------------------------------------------------------------

func _new_seed() -> int:
	var typed := str(Settings.value("seed")).strip_edges()
	if typed != "":
		return typed.to_int() if typed.is_valid_int() else absi(typed.hash())
	return Crypto.new().generate_random_bytes(4).decode_u32(0) & 0x7FFFFFFF

func _load_level(mode: int, seed_value: int, length: String) -> void:
	if stage.theme_id != Settings.value("theme"):
		stage.apply(Settings.value("theme"))
	if visual != null:
		visual.queue_free()
	world = LevelBuilder.build(mode, seed_value, length)
	visual = WorldVisual.new()
	visual.build(world, stage)
	add_child(visual)
	var coins := mode == WorldDef.Mode.COINS
	for m: ShaderMaterial in [_marble_mat]:
		m.set_shader_parameter("env_map", stage.sky_texture)
		m.set_shader_parameter("env_energy", stage.theme.sky_energy)
	sim.load_world(world, MeshKit.coin_lods(world.coin_aspect) if coins else MeshKit.marble_lods(), _coin_mat if coins else _marble_mat)
	sim.time_scale = 1.0
	sim.paused = false
	_slot_player.clear()
	_pending.clear()
	if world.house_coins > 0:
		var hl := PackedInt32Array()
		for i in world.house_coins:
			hl.append_array([-1, 9, i & 0xFFFF, 0])
			_slot_player.append(-1)
		sim.spawn(hl, MarbleSim.ST_HOUSE)

## The menu backdrop is a real round of whichever mode is selected.
func _load_backdrop() -> void:
	_load_level(Settings.value("mode"), randi() & 0xFFFFFF, "medium")
	var look := PackedInt32Array()
	for i in ATTRACT_MARBLES:
		var c := Color.from_hsv(randf(), randf_range(0.5, 0.9), randf_range(0.7, 1.0))
		look.append_array([c.r8 | (c.g8 << 8) | (c.b8 << 16) | (255 << 24), [0, 1, 2, 3, 4, 5][randi() % 6], randi() & 0xFFFF, 0])
		_slot_player.append(-1)
	_pending = look
	cam.auto = true
	cam.begin(Director.Phase.LOBBY)
	_round_t = -3.0

## Build the winner stage once at launch, far out of shot, so its shaders compile now and not at the big reveal.
func _prewarm() -> void:
	var looks := PackedInt32Array()
	for i in 3:
		looks.append_array([-1, i, 0, 0])
	podium.build(stage, looks, _marble_mat, false, 0.2)
	podium.visible = true
	for i in 12:
		await get_tree().process_frame
	if state == State.MENU:
		podium.visible = false
	# The curtain starts closed over the loading hitch, and this is the only thing that opens it at launch.
	if not _busy:
		create_tween().tween_property(fade, "color:a", 0.0, 0.5)

func _curtain(work: Callable) -> void:
	if _busy:
		return
	_busy = true
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, 0.16)
	await tw.finished
	await get_tree().process_frame
	work.call()
	for i in 3:
		await get_tree().process_frame
	create_tween().tween_property(fade, "color:a", 0.0, 0.35)
	_busy = false

# --- lobby -------------------------------------------------------------------------------------------

func to_menu() -> void:
	hub.set_joins_open(false)
	_curtain(func() -> void:
		state = State.MENU
		podium.visible = false
		results.visible = false
		hud.visible = false
		reg.clear()
		setup.visible = true
		setup.refresh()
		_load_backdrop()
		Music.scene("menu", stage.theme_id))

func open_lobby() -> void:
	_curtain(func() -> void:
		cfg = {"mode": Settings.value("mode"), "mode_title": SetupScreen.mode_title(Settings.value("mode")), "win_rule": Settings.value("win_rule"),
			"win_n": Settings.value("win_n"), "prize_type": Settings.value("prize_type"), "prize_title": Settings.value("prize_title"),
			"length": Settings.value("length"), "countdown": Settings.value("countdown")}
		_seed = _new_seed()
		reg.clear()
		reg.configure(Settings.value("max_players"), Settings.value("eligibility"), Settings.value("blocklist"),
			past_winners if Settings.value("skip_past_winners") else {})
		_load_level(cfg.mode, _seed, cfg.length)
		_lobby_left = float(cfg.countdown)
		state = State.LOBBY
		podium.visible = false
		results.visible = false
		setup.visible = false
		hud.unit = "coin" if world.mode == WorldDef.Mode.COINS else "marble"
		hud.show_lobby(cfg, _where_text())
		hud.set_cameras(cam.shots())
		cam.auto = true
		cam.chase_last = cfg.win_rule in ["last", "lastn"] and world.mode == WorldDef.Mode.RACE
		cam.begin(Director.Phase.LOBBY)
		Music.scene("lobby", stage.theme_id, 2.5)
		Music.prepare(ROUND_MUSIC[world.mode], stage.theme_id)     # loads now, so it can come in on the start itself
		hub.set_joins_open(true))

func _where_text() -> String:
	var parts := PackedStringArray()
	for p in 3:
		if hub.status(p).status == ChatSource.Status.LIVE:
			parts.append(PlayerRegistry.PLATFORM_NAMES[p])
	if parts.is_empty():
		return "No chat connected. Add test players, or connect a channel from the main menu."
	return "Open now on " + " and ".join(parts) if parts.size() < 3 else "Open now on Twitch, Kick and YouTube"

func _on_joined(e: Dictionary) -> void:
	if state != State.LOBBY:
		return
	if reg.join(e) != PlayerRegistry.Join.OK:
		return
	var i := reg.size() - 1
	_slot_player.append(i)
	_pending.append_array(reg.look_of(i))
	if Settings.value("show_joins"):
		hud.feed.push("%s joined" % reg.names[i], UiKit.TEXT, reg.platforms[i])
	# One soft pop per arrival; when chat floods in they thin out instead of rattling.
	_join_rush = minf(_join_rush + 1.0, 60.0)
	Sfx.play("join", -13.0 - minf(_join_rush * 0.2, 6.0), randf_range(0.86, 1.16), 0.12 + _join_rush * 0.012)

# --- start -------------------------------------------------------------------------------------------

func start_round() -> void:
	if state != State.LOBBY or reg.size() < 1:
		return
	hub.set_joins_open(false)
	_flush_spawns()
	state = State.COUNTDOWN
	_count = 3.99
	# Joining early must not mean a better grid slot: everyone's marble is swapped to a random position.
	var players := PackedInt32Array()
	for s in _slot_player.size():
		if _slot_player[s] >= 0:
			players.append(s)
	_shuffled = {}
	_shuffle_task = WorkerThreadPool.add_task(_shuffle.bind(players, reg.size(), _seed))
	Music.hush(1.3)
	hud.show_race(cfg, world)
	hud.set_stat(ResultsStore.comma(reg.size()), "players")

func _shuffle(slots: PackedInt32Array, n: int, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var order := PackedInt32Array()
	order.resize(n)
	for i in n:
		order[i] = i
	for i in range(n - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := order[i]
		order[i] = order[j]
		order[j] = t
	var look := PackedInt32Array()
	look.resize(n * 4)
	for i in n:
		var p := order[i]
		var o := i * 4
		look[o] = reg.colors[p]
		look[o + 1] = reg.patterns[p]
		look[o + 2] = reg.key_at(p).hash() & 0xFFFF
	_save_entrants()
	_shuffled = {"order": order, "look": look, "slots": slots}

## A safety copy of who entered, written before the start in case of a power cut mid-round.
func _save_entrants() -> void:
	var dir := Settings.results_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("entrants (latest round).csv"), FileAccess.WRITE)
	if f == null:
		return
	var buf := PackedStringArray(["name,platform,account_id"])
	for i in reg.size():
		buf.append("%s,%s,%s" % [ResultsStore.csv(reg.names[i]), PlayerRegistry.PLATFORM_NAMES[reg.platforms[i]], ResultsStore.csv(reg.user_ids[i])])
	f.store_string("\n".join(buf) + "\n")

func _apply_shuffle() -> void:
	WorkerThreadPool.wait_for_task_completion(_shuffle_task)
	_shuffle_task = -1
	var slots: PackedInt32Array = _shuffled.slots
	for i in slots.size():
		_slot_player[slots[i]] = _shuffled.order[i]
	sim.write_look(slots[0], _shuffled.look)   # player slots are contiguous: house coins always spawn first
	if world.mode == WorldDef.Mode.COINS:
		_top_up_bed()
	sim.shuffle_flash = 0.8
	Sfx.play("shuffle", -8.0)

func _top_up_bed() -> void:
	var n := LevelBuilder.bed_top_up(world, sim.target_radius)
	var hl := PackedInt32Array()
	for i in n:
		hl.append_array([-1, 9, i & 0xFFFF, 0])
		_slot_player.append(-1)
	if n > 0:
		LevelBuilder.cover_bed(world)
		sim.spawn(hl, MarbleSim.ST_HOUSE)
		_bed_rain = true

func _go() -> void:
	state = State.LIVE
	_round_t = 0.0
	_finishers.clear()
	_finish_n = 0
	_elim_n = 0
	_gates_seen = 0
	var n := reg.size()
	_need = RoundRules.finishers_needed(cfg.win_rule, cfg.win_n, n, _seed)
	_first_shown = false
	if world.mode == WorldDef.Mode.KNOCKOUT:
		_set_quotas(n)
	if world.mode == WorldDef.Mode.COINS:
		LevelBuilder.pace_pusher(world, n, cfg.length)
		sim.update_prims()
	sim.time = 0.0
	sim.running = true
	_start_step = sim.step_index
	cam.begin(Director.Phase.PLAY)
	cam.punch(0.5)
	Sfx.play("go", -9.0, 1.0, 0.03, 0.4)
	Music.enter(ROUND_MUSIC[world.mode], stage.theme_id, 0.28, 0.70)      # everything at once, then room to build
	hud.banner("GO!", "", 0.9)

## Each gate lets a shrinking share through, so the final has a couple of dozen marbles at most.
func _set_quotas(n: int) -> void:
	var finalists := clampi(maxi(_need if _need < n else 0, clampi(roundi(sqrt(n)), 3, 24)), 1, n)
	var g := world.gates.size()
	for i in 8:
		sim.gate_quotas[i] = 0.0
	for i in g:
		sim.gate_quotas[i] = maxf(ceilf(n * pow(float(finalists) / n, float(i + 1) / g)), 1.0)
		visual.set_gate_state(i, "FIRST %s" % ResultsStore.comma(int(sim.gate_quotas[i])), false)

# --- live --------------------------------------------------------------------------------------------

func _on_events(from: int, to: int) -> void:
	if state != State.LIVE and state != State.WRAP:
		return
	var ev := sim.event_ints
	var evf := ev.slice(from * 8, to * 8).to_byte_array().to_float32_array()
	var shown := 0
	var plinko := world.mode == WorldDef.Mode.PLINKO
	for e in range(from, to):
		var o := e * 8
		var slot := ev[o] & 0xFFFFFF
		var kind := (ev[o] >> 24) & 0xFF
		if slot >= _slot_player.size() or _slot_player[slot] < 0:
			continue
		var p := _slot_player[slot]
		if kind == MarbleSim.EV_FINISH:
			_finish_n += 1
			_last_slot = slot
			var fo := (e - from) * 8
			var score := world.slot_scores[clampi(int(evf[fo + 3]), 0, world.slot_scores.size() - 1)] if plinko else 0
			if _finishers.size() < 64 or plinko:
				var row := {"slot": slot, "player": p, "score": score, "t": ev[o + 1] + evf[fo + 2],
					"key": RoundRules.finish_key(world.mode, ev[o + 1], evf[fo + 2], score, slot)}
				if _finishers.size() < 64 or _before(row, _finishers[-1]):
					var at := _finishers.size()
					while at > 0 and _before(row, _finishers[at - 1]):
						at -= 1
					_finishers.insert(at, row)
					if _finishers.size() > 64:
						_finishers.resize(64)
			if world.mode != WorldDef.Mode.PLINKO and _finish_n <= 3:
				Sfx.play("finish", -7.0, [1.0, 1.122, 1.26][clampi(_finish_n - 1, 0, 2)], 0.35, 0.8)
			if (world.mode == WorldDef.Mode.COINS or (plinko and score >= 300)) and shown < 6:
				shown += 1
				hud.feed.push("%s  %s" % [reg.names[p], "+%d" % score if plinko else "dropped"], UiKit.AMBER if score >= 1000 else UiKit.TEXT, reg.platforms[p])
				if score >= 1000:
					Sfx.play("finish", -11.0, 1.2, 0.6)
		else:
			_elim_n += 1
			if world.mode == WorldDef.Mode.DEATHMATCH and shown < 6:
				shown += 1
				var killer := int(evf[(e - from) * 8 + 7]) - 1
				if killer >= 0 and killer < _slot_player.size() and _slot_player[killer] >= 0 and killer != slot:
					hud.feed.push(reg.names[_slot_player[killer]], UiKit.TEXT, reg.platforms[_slot_player[killer]], reg.names[p])
				else:
					hud.feed.push("%s is out" % reg.names[p], UiKit.TEXT, reg.platforms[p])
	if to > from and world.mode in [WorldDef.Mode.DEATHMATCH, WorldDef.Mode.KNOCKOUT] and _round_t - _last_ko > 0.07 and _elim_n > 0:
		_last_ko = _round_t
		# Heard from where it happened: the closest one in this batch.
		var near := INF
		var at := Vector3.ZERO
		for e in mini(to - from, 200):
			var pos := Vector3(evf[e * 8 + 4], evf[e * 8 + 5], evf[e * 8 + 6])
			if pos.distance_squared_to(cam.global_position) < near:
				near = pos.distance_squared_to(cam.global_position)
				at = pos
		Sfx.play_at("ko", at, clampf(-9.0 + (to - from) * 0.4, -9.0, -2.0), randf_range(0.82, 1.12), randf_range(0.16, 0.5))

func _before(a: Dictionary, b: Dictionary) -> bool:
	return a.key < b.key

func _live() -> void:
	var delta := maxf(sim.time - _round_t, 0.0)
	_round_t = sim.time                   # rules follow the physics clock, so a slow PC never cuts a round short
	var n := reg.size()
	var over := false
	match world.mode:
		WorldDef.Mode.RACE:
			over = _finish_n >= _need
			hud.set_stat(ResultsStore.comma(_finish_n) if _finish_n > 0 else ResultsStore.comma(n), "home of %s" % ResultsStore.comma(n) if _finish_n > 0 else "racing")
		WorldDef.Mode.KNOCKOUT:
			over = _finish_n + _elim_n >= n or (_need < n and _finish_n >= _need)
			hud.set_stat(ResultsStore.comma(maxi(n - _elim_n, 0)), "still in of %s" % ResultsStore.comma(n))
			_watch_gates(n)
		WorldDef.Mode.DEATHMATCH:
			over = _elim_n >= n - 1
			hud.set_stat(ResultsStore.comma(maxi(n - _elim_n, 1)), "still rolling of %s" % ResultsStore.comma(n))
			_pace_brawl(n, delta)
		WorldDef.Mode.PLINKO:
			over = _finish_n >= n
			hud.set_stat("%s" % ResultsStore.comma(_finish_n), "landed of %s" % ResultsStore.comma(n))
		WorldDef.Mode.COINS:
			over = _finish_n >= mini(_need, n)
			hud.set_stat(UiKit.clock(TIME_LIMIT[world.mode] - _round_t), "%s dropped of %s" % [ResultsStore.comma(_finish_n), ResultsStore.comma(n)])
	if over or _round_t > TIME_LIMIT[world.mode]:
		_begin_wrap()
	elif not _first_shown and not _finishers.is_empty() and world.mode != WorldDef.Mode.PLINKO:
		_first_shown = true
		hud.banner(reg.names[_finishers[0].player], "drops first" if world.mode == WorldDef.Mode.COINS else "crosses the line first", 2.6, 130)
		cam.punch(0.4)

func _watch_gates(_n: int) -> void:
	if sim.gate_closed.size() < 8:
		return
	for g in world.gates.size():
		if g >= _gates_seen and sim.gate_closed[g] != 0:
			_gates_seen = g + 1
			visual.set_gate_state(g, "CLOSED", true)
			hud.banner("GATE %d CLOSED" % (g + 1), "%s go through" % ResultsStore.comma(int(sim.gate_quotas[g])), 2.2, 130)
			Sfx.play("gate_shut", -5.0, 1.0, 0.03, 1.4)
			Music.bump(0.3)
			cam.punch(0.8)
		elif g == _gates_seen and sim.gate_counts[g] > 0:
			visual.set_gate_state(g, "%s LEFT" % ResultsStore.comma(maxi(int(sim.gate_quotas[g]) - sim.gate_counts[g], 0)), false)
	hud.progress.gates_closed = _gates_seen

## Steer damage so a brawl lasts about as long as chosen whether 10 or 200,000 marbles are fighting.
func _pace_brawl(n: int, delta: float) -> void:
	var length: float = BRAWL_TIME.get(cfg.length, 62.0)
	var left := maxf(n - _elim_n, 1.0)
	var target := maxf(pow(float(n), 1.0 - clampf(_round_t / length, 0.0, 1.0)), 1.0)
	sim.damage_mult = clampf(sim.damage_mult * exp(delta * 0.55 * log(left / target)), 0.08, 60.0)
	var closing := clampf((_round_t - length * 0.25) / (length * 1.05), 0.0, 1.0)
	sim.storm_radius = lerpf(46.0, 3.0, closing) if closing > 0.0 else 1.0e6
	if closing >= 1.0:
		sim.storm_radius = maxf(3.0 - (_round_t - length * 1.3) * 0.5, 0.0)
	visual.set_storm(sim.storm_radius)

func _begin_wrap() -> void:
	state = State.WRAP
	_wrap_t = 0.0
	sim.time_scale = 0.3                  # let the winning moment land
	cam.phase = Director.Phase.FINISH
	if world.mode == WorldDef.Mode.COINS and cam.auto:
		cam.cut_to("edge")
	Music.hush(1.5, true)
	# The winning moment is in the key of the winners' music that follows it.
	Sfx.play("win_a" if Music.prepare("win", stage.theme_id) == "win_top_step" else "win_b", -6.0, 1.0, 0.03, 3.4)
	Sfx.play("crowd", -13.0)
	var who := ""
	var what := "takes first place"
	if cfg.win_rule in ["last", "lastn"]:
		if world.mode in [WorldDef.Mode.RACE, WorldDef.Mode.KNOCKOUT] and _finish_n >= reg.size():
			who = _name_of(_last_slot)
			what = "comes home last, and wins"
	elif cfg.win_rule in ["place", "random"]:
		pass
	elif world.mode == WorldDef.Mode.DEATHMATCH:
		if not sim.leaders.is_empty():
			who = _name_of(sim.leaders[0].slot)
			what = "is the last one rolling"
	elif not _finishers.is_empty() and not _first_shown:
		who = reg.names[_finishers[0].player]
	if who == "" and _first_shown and cfg.win_rule in ["top3", "top5", "top10", "topn"]:
		hud.banner("%s DECIDED" % RoundRules.title(cfg.win_rule, cfg.win_n).to_upper(), ", ".join(_finishers.slice(1, 3).map(func(f: Dictionary) -> String: return reg.names[f.player])) + " right behind", 3.0, 130)
	else:
		hud.banner(who if who != "" else "ROUND OVER", what if who != "" else "", 3.0, 150)

func _name_of(slot: int) -> String:
	if slot < 0 or slot >= _slot_player.size() or _slot_player[slot] < 0:
		return ""
	return reg.names[_slot_player[slot]]

# --- results -----------------------------------------------------------------------------------------

## Ranking and saving 200,000 rows takes around half a second, so it happens off the main thread while the wrap shot plays.
func finalize() -> void:
	if _finalizing:
		return
	_finalizing = true
	var fin := sim.read_final_state()
	var out := {}
	var task := WorkerThreadPool.add_task(_rank_round.bind(fin, sim.body_count, out))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	_finalizing = false
	_ranking = out.ranking
	var rec: Dictionary = out.rec
	_passed.clear()
	for w: Dictionary in rec.winners:
		_passed[w.place] = true
	if cfg.prize_type == "code" and not rec.test:   # rehearsals never use up real codes
		var left := ResultsStore.assign_codes(rec, ResultsStore.parse_codes(Settings.value("codes")))
		Settings.put("codes", "\n".join(left))
		Settings.save()
		if out.dir != "" and not ResultsStore.write_winners(rec, out.dir):
			out.dir = ""
	state = State.RESULTS
	sim.paused = true
	sim.set_marbles_visible(false)
	hud.visible = false
	_show_podium(rec)
	Music.scene("win", stage.theme_id, 1.8)
	results.present(rec, out.dir)
	if Settings.value("auto_discord") and not rec.test and str(Settings.value("discord_webhook")) != "":
		_send_discord()

func _rank_round(fin: Dictionary, count: int, out: Dictionary) -> void:
	var is_player := PackedByteArray()
	is_player.resize(count)
	for s in mini(count, _slot_player.size()):
		is_player[s] = 1 if _slot_player[s] >= 0 else 0
	var slots := RoundRules.rank_slots(world.mode, fin, count, world.slot_scores, is_player)
	var ranking := PackedInt32Array()
	ranking.resize(slots.size())
	for i in slots.size():
		ranking[i] = _slot_player[slots[i]]
	var places := RoundRules.winning_places(cfg.win_rule, cfg.win_n, ranking.size(), _seed)
	out.rec = ResultsStore.build(cfg, reg, ranking, places, _seed, _round_t)
	out.ranking = ranking
	out.dir = ResultsStore.save(out.rec, reg, ranking)

func _show_podium(rec: Dictionary) -> void:
	var looks := PackedInt32Array()
	for w: Dictionary in (rec.winners as Array).slice(0, 3):
		looks.append_array(reg.look_of(w.index))
	var coins := world.mode == WorldDef.Mode.COINS
	podium.build(stage, looks, _coin_mat if coins else _marble_mat, coins, world.coin_aspect)
	podium.visible = true
	podium.reveal()
	cam.podium_count = podium._slots.size()
	cam.begin(Director.Phase.PODIUM)

## Hand a prize to the next player in line and keep every copy of the result in step.
func _pass_winner(row: int) -> void:
	var rec := results.rec
	var old: Dictionary = rec.winners[row]
	var dir := -1 if cfg.win_rule in ["last", "lastn"] or (cfg.win_rule == "firstlast" and row == 1) else 1
	var p: int = old.place
	while _passed.has(p):
		p += dir
	if p < 1 or p > _ranking.size():
		results.note("There is nobody left in line for this prize.", false)
		return
	_passed[p] = true
	var w := ResultsStore.winner_entry(reg, _ranking[p - 1], p)
	w.code = old.code
	rec.winners[row] = w
	results.refresh()
	_show_podium(rec)
	var ok := results.dir != "" and ResultsStore.write_winners(rec, results.dir)
	results.note("%s passed. %s is next in line, and the saved file is updated." % [old.name, w.name] if ok else "Could not update the saved file.", ok)

func _send_discord() -> void:
	results.note("Sending to Discord")
	dialogs.post_discord(ResultsStore.discord_payload(results.rec), func(ok: bool, msg: String) -> void: results.note(msg, ok))

func _remember_winners() -> void:
	for w: Dictionary in results.rec.get("winners", []):
		past_winners[w.key] = true

# --- frame -------------------------------------------------------------------------------------------

func _flush_spawns() -> void:
	if world.mode == WorldDef.Mode.COINS and not world.coins_split:
		if sim.step_index < 3:
			return                            # the house coins cover the bed first
		LevelBuilder.begin_coin_rain(world)   # players start at the back and have to be pushed all the way
	if not _pending.is_empty():
		sim.spawn(_pending)
		_pending = PackedInt32Array()

func _process(real_delta: float) -> void:
	if world == null:
		return
	var delta := real_delta * sim_speed
	match state:
		State.MENU: _tick_menu(delta)
		State.LOBBY:
			_flush_spawns()
			hud.set_count(reg.size(), reg.max_players)
			hud._where.text = _where_text() if Engine.get_process_frames() % 60 == 0 else hud._where.text
			if cfg.countdown > 0 or _lobby_left > 0.0:
				# The clock waits for the first player instead of starting an empty round.
				if reg.size() > 0:
					var before := _lobby_left
					_lobby_left -= delta
					if _lobby_left <= 10.0 and ceilf(before) != ceilf(_lobby_left) and _lobby_left > 0.0:
						Sfx.play("tick", -13.0)
					if _lobby_left <= 0.0:
						start_round()
				if state == State.LOBBY:
					hud.set_timer(maxf(_lobby_left, 0.01))
			else:
				hud.set_timer(0.0)
		State.COUNTDOWN:
			var before := ceili(_count)
			_count -= delta
			if _shuffle_task >= 0 and _count < 3.4 and WorkerThreadPool.is_task_completed(_shuffle_task):
				_apply_shuffle()
			if _count <= 0.0:
				if _shuffle_task >= 0:
					_apply_shuffle()
				_go()
			elif ceili(_count) != before and ceili(_count) <= 3:
				hud.banner(str(ceili(_count)), "Positions shuffled" if ceili(_count) == 3 else "", 0.95)
				Sfx.play("tick_last" if ceili(_count) == 1 else "tick", -9.0, 1.0, 0.03, 0.5)
				if ceili(_count) == 3:
					Sfx.play("roll", -8.0)                    # three seconds long, rising into GO
		State.LIVE: _live()
		State.WRAP:
			_wrap_t += real_delta * maxf(sim_speed * 0.5, 1.0)
			sim.time_scale = lerpf(0.3, 1.0, clampf((_wrap_t - 1.4) / 0.8, 0.0, 1.0))
			if _wrap_t > 3.4:
				finalize()
	if visual != null and state != State.RESULTS:
		visual.pose(sim.time)
	cam.tick(real_delta if state in [State.RESULTS] else delta)
	sim.advance(delta, cam, get_viewport().get_visible_rect().size.y * _pixel_ratio())
	if _bed_rain:
		_bed_rain = false
		LevelBuilder.begin_coin_rain(world)
	_update_board(real_delta)
	_join_rush = maxf(_join_rush - real_delta * 6.0, 0.0)
	Music.heat = _heat()
	Sfx.atmosphere(stage.theme_id)
	Sfx.marbles(sim, {State.MENU: -7.0, State.LOBBY: -4.0}.get(state, 0.0), real_delta)
	_auto_scale(real_delta)

## How tense things are, 0 to 1. The music fills out with it: a filling lobby, leaders nearing the line, few left standing.
func _heat() -> float:
	var n := float(reg.size())
	match state:
		State.LOBBY:
			var close := 1.0 - clampf(_lobby_left / 20.0, 0.0, 1.0) if n > 0.0 and _lobby_left > 0.0 else 0.0
			return maxf(0.9 * log(1.0 + n) / log(1500.0), close)
		State.LIVE:
			var done := 0.0
			match world.mode:
				WorldDef.Mode.RACE, WorldDef.Mode.KNOCKOUT:
					if _finish_n > 0:                    # waiting for the last one home is a long wait: settle, then build again
						done = 1.0 if _need < 12 else lerpf(0.55, 1.0, float(_finish_n) / _need)
					elif not sim.leaders.is_empty():
						done = sim.leaders[0].key / maxf(world.finish_s, 1.0)
				WorldDef.Mode.DEATHMATCH:
					done = 1.0 - log(maxf(n - _elim_n, 1.0)) / log(maxf(n, 2.0))
				WorldDef.Mode.PLINKO:
					done = _finish_n / maxf(n, 1.0) + 0.15
				WorldDef.Mode.COINS:
					done = maxf(float(_finish_n) / maxf(_need, 1.0), _round_t / TIME_LIMIT[world.mode])
			return 0.28 + 0.72 * pow(clampf(done, 0.0, 1.0), 1.1)
	return 0.0

func _pixel_ratio() -> float:
	return get_window().size.y / maxf(get_viewport().get_visible_rect().size.y, 1.0) * _scale

func _tick_menu(delta: float) -> void:
	_flush_spawns()
	_round_t += delta
	if _round_t > 0.0 and not sim.running:
		if world.mode == WorldDef.Mode.KNOCKOUT:
			cfg = {"length": "medium"}
			_need = 3
			_set_quotas(ATTRACT_MARBLES)
		sim.time = 0.0
		sim.running = true
		cam.begin(Director.Phase.ATTRACT)
	if sim.running and world.mode == WorldDef.Mode.DEATHMATCH:
		sim.damage_mult = 0.5
		sim.storm_radius = maxf(46.0 - _round_t * 0.55, 6.0)
		visual.set_storm(sim.storm_radius)
	var spent := _round_t > 75.0 or (_round_t > 12.0 and sim.alive < 25)
	if _preview_t > 0.0:
		_preview_t -= delta
		if _preview_t <= 0.0:
			spent = true
	if spent and not _busy:
		_round_t = 0.0
		_curtain(_load_backdrop)

func _update_board(delta: float) -> void:
	hud.tags.radius = sim.radius
	hud.tags.age = sim.picks_age
	if state != State.LIVE and state != State.WRAP:
		return
	_last_board += delta
	if world.is_track() and not sim.leaders.is_empty():
		hud.progress.lead = sim.leaders[0].key
		hud.progress.tail = sim.trailers[0].key if not sim.trailers.is_empty() else 0.0
	var tags: Array[Dictionary] = []
	var src := sim.trailers if cam.chase_last and sim.time > 12.0 else sim.leaders
	var base := _finish_n if world.is_track() else 0
	if world.mode == WorldDef.Mode.PLINKO and _finish_n > 0:
		src = []                          # by now the lowest one is just the next to land, a different marble every moment
	for i in mini(src.size(), 3):
		var nm := _name_of(src[i].slot)
		if nm != "" and src[i].slot != sim.focus_slot:
			tags.append({"slot": src[i].slot, "pos": src[i].pos, "vel": src[i].vel, "name": nm, "place": base + i + 1 if not cam.chase_last else 0, "spot": false})
	if sim.focus_valid:
		tags.push_front({"slot": sim.focus_slot, "pos": sim.focus_pos, "vel": sim.focus_vel, "name": _name_of(sim.focus_slot), "place": 0, "spot": true})
	for q in sim.nearby:   # everyone close to the camera gets a name, not just the leaders
		var nm := _name_of(q.slot)
		if nm != "" and q.slot != sim.focus_slot:
			tags.append({"slot": q.slot, "pos": q.pos, "vel": q.vel, "name": nm, "place": 0, "spot": false, "minor": true})
	hud.tags.tags = tags
	hud.tags.watched = sim.watched
	sim.watch = hud.tags.on_screen()
	# The order at the front changes many times a second; a list that does the same cannot be read.
	if _last_board < (1.1 if _finishers.size() == _board_finishers else 0.4):
		return
	_last_board = 0.0
	_board_finishers = _finishers.size()
	hud.standings.spotlight = sim.focus_slot
	hud.standings.title = {WorldDef.Mode.DEATHMATCH: "MOST KNOCKOUTS", WorldDef.Mode.PLINKO: "TOP SCORES" if _finish_n > 0 else "LOWEST ON THE BOARD", WorldDef.Mode.COINS: "DROPPED FIRST" if _finish_n > 0 else "NEAREST THE EDGE"}.get(world.mode, "LEADERS")
	hud.standings.set_rows(_standings_rows())

func _standings_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for f in _finishers.slice(0, 10):
		var v: String = "%d" % f.score if world.mode == WorldDef.Mode.PLINKO else UiKit.clock_ms((f.t - _start_step) * MarbleSim.DT)
		rows.append(_row(f.slot, rows.size() + 1, v, true))
	if world.mode in [WorldDef.Mode.PLINKO, WorldDef.Mode.COINS] and not rows.is_empty():
		return rows
	var lead: float = sim.leaders[0].key if not sim.leaders.is_empty() else 0.0
	for l in sim.leaders:
		if rows.size() >= 10:
			break
		if _name_of(l.slot) == "":
			continue
		var v := ""
		match world.mode:
			WorldDef.Mode.DEATHMATCH: v = "%d KO" % int(l.key)
			WorldDef.Mode.COINS: v = "%.1f m" % maxf(world.bed_front - l.key, 0.0)
			WorldDef.Mode.PLINKO: v = ""
			_: v = "" if rows.is_empty() else "-%.1f m" % (lead - l.key)
		rows.append(_row(l.slot, rows.size() + 1, v, false))
	return rows

func _row(slot: int, place: int, v: String, done: bool) -> Dictionary:
	var p := _slot_player[slot]
	return {"slot": slot, "place": place, "name": reg.names[p], "platform": reg.platforms[p], "color": reg.display_color(p), "value": v, "done": done}

## Hold the frame-rate target by trimming 3D resolution first; the interface always stays full resolution.
func _auto_scale(delta: float) -> void:
	if not Settings.value("auto_scale") or (Settings.read_only and not force_auto_scale):
		return
	_scale_t += delta
	if _scale_t < 0.5:
		return
	_scale_t = 0.0
	var target: int = Settings.value("fps_cap")
	if target == 0:
		target = 120
	var fps := Engine.get_frames_per_second()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	var budget := 1000.0 / target
	var next := _scale
	if fps < target * 0.93 and gpu > budget * 0.55:
		next = maxf(_scale - 0.06, 0.5)
	elif gpu < budget * 0.7 and fps > target * 0.97:
		next = minf(_scale + 0.02, 1.0)
	if not is_equal_approx(next, _scale):
		_scale = next
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if _scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
		get_viewport().scaling_3d_scale = _scale

func _unhandled_key_input(e: InputEvent) -> void:
	if not e.is_pressed() or e.is_echo() or dialogs.visible:
		return
	var k := (e as InputEventKey).keycode
	if k == KEY_F11:
		Settings.put("fullscreen", not Settings.value("fullscreen"))
		apply_graphics()
	elif k == KEY_M:
		Settings.put("music_on", not Settings.value("music_on"))
	elif k == KEY_N:
		Music.skip()
	elif state in [State.LIVE, State.WRAP]:
		if k >= KEY_1 and k <= KEY_9: cam.choose(k - KEY_1)
		elif k == KEY_0: hud.auto_camera.emit()
		elif k == KEY_F: cam.toggle_fly()
	elif state == State.LOBBY and k == KEY_ENTER:
		start_round()
