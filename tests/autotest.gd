extends Node
## Plays full rounds through the real game with simulated viewers, checks the results and takes screenshots.
## -- --autotest --mode=0 --players=5000 --rule=top3 --speed=4 --shots=DIR [--theme=neon] [--marks=3,10,25] [--menu]
## --tour=40 takes each picture from every camera, 40 frames after cutting to it.
var game: Node
var a := {"mode": "0", "players": "500", "rule": "top3", "n": "3", "speed": "4", "shots": "", "theme": "studio", "marks": "4,12,25", "length": "short", "prize": "code", "name": "", "fill": "2"}
var fps_acc := PackedFloat32Array()
var worst := {}
var _last_us := 0
var _skip := 5
var _traced := 0
var _rec: AudioEffectRecord
var _snd_t := 0.0

func _ready() -> void:
	var menu := false
	for s in OS.get_cmdline_user_args():
		if s == "--menu": menu = true
		elif s.contains("="): a[s.get_slice("=", 0).trim_prefix("--")] = s.get_slice("=", 1)
	for kv: Array in [["mode", int(a.mode)], ["win_rule", a.rule], ["win_n", int(a.n)], ["theme", a.theme], ["length", a.length], ["countdown", 0], ["prize_type", a.prize], ["max_players", 200000], ["quality", a.get("quality", "high")], ["skip_past_winners", false], ["eligibility", "everyone"], ["codes", "AAAA-1111\nBBBB-2222"], ["seed", a.get("seed", "7")], ["twitch_channel", "yourchannel"], ["prize_title", "Gift sub"], ["music_on", a.get("music", "1") == "1"], ["vol_master", 0.8], ["vol_music", 0.55], ["vol_sfx", 0.8], ["vol_ambience", 0.6], ["vol_atmosphere", 0.6]]:
		Settings.put(kv[0], kv[1])
	if a.has("rec"):   # record what the speakers would get; run with --audio-driver Dummy to keep the room quiet
		_rec = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _rec)
		_rec.set_recording_active(true)
	else: AudioServer.set_bus_mute(0, true)
	if a.has("autoscale"): game.force_auto_scale = true; Engine.max_fps = 120
	game.apply_graphics()
	if a.has("clean"): get_window().get_child(-1).find_children("*", "CanvasLayer", true, false)[0].visible = false
	if a.has("icon"): _icon.call_deferred()
	elif a.has("flow"): _flow.call_deferred()
	elif a.has("startup"): _startup.call_deferred()
	elif a.has("soak"): _soak.call_deferred()
	elif menu: _menu_tour.call_deferred()
	else: _round.call_deferred()

func save_rec() -> void:
	if _rec == null: return
	_rec.set_recording_active(false)
	_rec.get_recording().save_to_wav(a.rec)

func shot(n: String) -> void:
	if a.shots == "": return
	_skip = 4
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s%s.png" % [a.shots, a.name, n])

func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _process(d: float) -> void:
	if a.has("sndlog"):   # what drives the mix, every few seconds: energy per second and resulting level per layer
		_snd_t += d
		if _snd_t > float(a.sndlog):
			_snd_t = 0.0
			var parts := PackedStringArray()
			for n: String in Sfx._state: if Sfx._loops[n].playing: parts.append("%s %.0f>%.0f" % [n, Sfx._state[n].e, Sfx._loops[n].volume_db])
			print("MUS %s %s heat=%.2f layers=%s muffle=%.1f" % [game.State.keys()[game.state], Music.now_playing(), Music._heat, Array(Music._decks[0].weight).map(func(w: float) -> float: return snappedf(w, 0.01)), Music._muffle])
			print("SND %s t=%.0f shot=%s singles=%d gate=%.1f rate=%.0f | %s" % [game.State.keys()[game.state], game.sim.time, game.cam.shot, Sfx.played, game.sim.ear_gate, Sfx._rate, ", ".join(parts)])
			Sfx.played = 0
	if game.state == game.State.LIVE: fps_acc.append(d * 1000.0)
	if a.has("taglog") and game.state in [game.State.LIVE, game.State.WRAP]: _watch_tags(d)
	# Worst hitch per phase, ignoring frames spent saving screenshots.
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0
	_last_us = now
	if _skip > 0: _skip -= 1; return
	var ph: String = game.State.keys()[game.state]
	if ms > worst.get(ph, 0.0): worst[ph] = snappedf(ms, 0.1)

## --taglog=1: how long names stay on screen, how often they blink back, and how often two cover each other.
var _tag_on := {}
var _tag_off := {}
var _tag_lives := PackedFloat32Array()
var _tag_why := {}
var _view_n := 0
var _view_bad := 0
var _view_shots := {}
var _tag_cuts := 0
var _tag_n := [0, 0, 0, 0.0]          # names seen (frames), of which covered, names that came back within 0.5 s, seconds watched

func _watch_tags(d: float) -> void:
	var live: Dictionary = game.hud.tags._live
	_tag_n[3] += d
	var c: Director = game.cam
	if game.state == game.State.LIVE:     # what the shot is about, seen from where the camera really is
		_view_n += 1
		var first: Vector3 = c._subjects(c.shot, c._frame_shot(game.world))[0]
		if not c._roomy(c.global_position) or not c._line(c.global_position, first, 1): _view_bad += 1; _view_shots[c.shot] = _view_shots.get(c.shot, 0) + 1
	var cut: bool = game.hud.tags.cuts != _tag_cuts
	_tag_cuts = game.hud.tags.cuts
	var up: Array = live.keys().filter(func(s: int) -> bool: return live[s].a > 0.5)
	for s: int in live:
		if not up.has(s) and _tag_on.has(s) and _tag_n[3] - _tag_on[s] < 1.0: _tag_why[live[s].why] = _tag_why.get(live[s].why, 0) + 1
	for s: int in up:
		_tag_n[0] += 1
		if not _tag_on.has(s):
			_tag_on[s] = _tag_n[3]
			if _tag_n[3] - _tag_off.get(s, -9.0) < 0.5: _tag_n[2] += 1
		for o: int in up:
			if o != s and live[o].rect.intersection(live[s].rect).get_area() > live[s].rect.get_area() * 0.1:
				_tag_n[1] += 1
				break
	for s: int in _tag_on.keys():
		if not up.has(s):
			if not cut: _tag_lives.append(_tag_n[3] - _tag_on[s])
			_tag_on.erase(s)
			_tag_off[s] = _tag_n[3]

func tag_report() -> void:
	if not a.has("taglog") or _tag_lives.is_empty(): return
	print("RESULT camera: view blocked in %.2f%% of %d frames %s" % [100.0 * _view_bad / maxf(_view_n, 1.0), _view_n, _view_shots if _view_bad > 0 else ""])
	var l := Array(_tag_lives)
	l.sort()
	print("RESULT names: %.1f up at a time, median %.1f s, shortest tenth %.2f s, %.0f%% under 1 s, %d blinked back in %.0f s, %.1f%% covered by another" % [_tag_n[0] / maxf(fps_acc.size(), 1.0), l[l.size() / 2], l[l.size() / 10], 100.0 * l.filter(func(x: float) -> bool: return x < 1.0).size() / l.size(), _tag_n[2], _tag_n[3], 100.0 * _tag_n[1] / maxf(_tag_n[0], 1.0)], " | gone early: ", _tag_why)

## Source render for the application icon: one marble, square on, with a narrow lens so it is a true circle.
func _icon() -> void:
	await wait(1.0)
	game.fade.visible = false
	game.set_process(false)
	var stage: Stage = game.stage
	game.podium.build(stage, PackedInt32Array([Color(a.get("tint", "1450f0")).to_abgr32(), int(a.get("pattern", "1")), int(a.get("mseed", "9000")), 0]), game._marble_mat, false, 0.2)
	game.podium.visible = true
	var c: Vector3 = Podium.WHERE + game.podium._slots[0]
	var cam: Camera3D = game.cam
	cam.fov = 6.0
	cam.global_position = c + Vector3(0, 6.0, 30.0)
	cam.look_at(c)
	stage.set_focus(30.0, 0.0)
	await wait(1.5)
	await shot("icon")
	get_tree().quit()

## Press a real button on screen with a real mouse event, so anything covering it makes the test fail.
func click(text: String) -> bool:
	for b: Button in get_window().find_children("*", "Button", true, false):
		var label := b.text
		for l: Label in b.find_children("*", "Label", true, false): label += "|" + l.text
		if not b.is_visible_in_tree() or b.disabled or not Array(label.split("|")).has(text): continue
		# Another window opening on top cancels a click half way, for a person too, so such a click is repeated.
		var lost := [false]
		var on_lost := func() -> void: lost[0] = true
		get_window().focus_exited.connect(on_lost)
		var hits := [0]
		var on_hit := func() -> void: hits[0] += 1
		if not b is MenuButton: b.pressed.connect(on_hit)
		var at := get_viewport().get_final_transform() * b.get_global_rect().get_center()
		for down: bool in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down; e.position = at; e.global_position = at
			Input.parse_input_event(e)
			await get_tree().process_frame
			await get_tree().process_frame
		get_window().focus_exited.disconnect(on_lost)
		if is_instance_valid(b) and b.pressed.is_connected(on_hit): b.pressed.disconnect(on_hit)
		if hits[0] == 0 and lost[0]:
			print("RESULT note  focus was taken by another window during the click on ", text)
			await wait(0.5)
			return await click(text)
		if hits[0] == 0: print("RESULT note  click on %s did not register, focus kept" % text)
		return hits[0] > 0
	return false

func until(st: int, limit: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while game.state != st or game._busy:
		if Time.get_ticks_msec() - t0 > limit * 1000.0: return false
		await get_tree().process_frame
	return true

## The streamer's whole evening by mouse: pick a mode, open, start, hand out codes, play again, back to the menu.
func _flow() -> void:
	var bad := PackedStringArray()
	var S: Dictionary = game.State
	var check := func(ok: bool, what: String) -> void:
		print("RESULT %s %s" % ["ok  " if ok else "FAIL", what])
		if not ok: bad.append(what)
	Settings.put("prize_type", "code"); Settings.put("skip_past_winners", true); Settings.put("win_rule", "top3")
	Settings.put("codes", "AAAA-1\nBBBB-2\nCCCC-3\nDDDD-4")
	game.setup.refresh()
	await wait(0.8)
	check.call(Music.kind_of(Music._decks[0].track) == "menu" and Music.now_playing() != "", "the menu has music")
	await click("Plinko")
	check.call(Settings.value("mode") == WorldDef.Mode.PLINKO, "clicking the Plinko card selects it")
	await wait(1.5)
	check.call(await click("OPEN LOBBY") and await until(S.LOBBY, 5), "OPEN LOBBY opens the lobby")
	check.call(Music.kind_of(Music._decks[0].track) == "lobby", "the lobby has its own music")
	var viewer := func(i: int, platform: int) -> Dictionary:
		return {"platform": platform, "uid": str(1000 + i), "login": "viewer%d" % i, "name": "Viewer%d" % i, "color": null, "flags": 0}
	for i in 30: game.hub.joined.emit(viewer.call(i, i % 3))
	for i in 30: game.hub.joined.emit(viewer.call(i, i % 3))     # everyone types !play twice
	game.hub.joined.emit({"platform": 0, "uid": "9", "login": "nightbot", "name": "Nightbot", "color": null, "flags": 0})
	check.call(game.reg.size() == 30, "30 viewers entered once each, bot kept out (%d)" % game.reg.size())
	await wait(1.0)
	check.call(await click("START") and await until(S.LIVE, 8), "START runs the countdown and the round")
	check.call(Music.kind_of(Music._decks[0].track) == "plinko" and Music._decks[0].gain == 1.0, "the round's music comes in on GO")
	game.hub.joined.emit(viewer.call(99, 0))
	check.call(game.reg.size() == 30, "late !play is ignored")
	game.sim_speed = 5.0; game.sim.max_steps = 60
	check.call(await until(S.RESULTS, 40), "round reaches the winners screen")
	check.call(Music.kind_of(Music._decks[0].track) == "win", "the winners get theirs")
	game.sim_speed = 1.0
	var rec: Dictionary = game.results.rec
	var first: Array = rec.winners.map(func(w: Dictionary) -> String: return w.key)
	check.call(not rec.test and rec.winners.map(func(w: Dictionary) -> String: return w.code) == ["AAAA-1", "BBBB-2", "CCCC-3"], "each winner got one code")
	check.call(Settings.value("codes") == "DDDD-4", "used codes are gone from the list")
	var on_screen := get_window().find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.is_visible_in_tree() and l.text.contains("AAAA"))
	check.call(not on_screen, "no code is drawn on screen")
	var saved := FileAccess.get_file_as_string(game.results.dir.path_join("winners.txt"))
	check.call(saved.contains("AAAA-1") and saved.contains(rec.winners[0].name), "winners.txt has names and codes for moderators")
	await wait(1.0)
	var passed: String = rec.winners[0].name
	check.call(await click("Pass") and rec.winners[0].name != passed and rec.winners[0].code == "AAAA-1", "Pass hands the code to the next player")
	saved = FileAccess.get_file_as_string(game.results.dir.path_join("winners.txt"))
	check.call(saved.contains(rec.winners[0].name) and not saved.contains(passed + "\n"), "the saved file follows")
	var now: Array = rec.winners.map(func(w: Dictionary) -> String: return w.key)
	check.call(await click("PLAY AGAIN") and await until(S.LOBBY, 5) and game.reg.size() == 0, "PLAY AGAIN opens an empty lobby")
	for i in 30: game.hub.joined.emit(viewer.call(i, i % 3))
	check.call(game.reg.size() == 27 and now.all(func(k: String) -> bool: return not game.reg._index.has(k)), "the 3 past winners sit this one out (%d entered)" % game.reg.size())
	check.call(first[0] not in now and game.reg._index.has(first[0]), "the player who was passed can play again")
	check.call(await click("Back") and await until(S.MENU, 5), "Back returns to the menu")
	check.call(Music.kind_of(Music._decks[0].track) == "menu", "and the menu music is back")
	await wait(0.6)
	for d: Array in [["Settings", "Settings"], ["Winners", "Past winners"]]:
		await click(d[0]); await wait(0.3)
		check.call(game.dialogs.visible, d[0] + " opens"); await shot(d[0]); await click("Done"); await wait(0.3)
		check.call(not game.dialogs.visible, d[0] + " closes")
	check.call(await click("OPEN LOBBY") and await until(S.LOBBY, 5), "a second lobby opens")
	print("RESULT flow %s" % ("OK" if bad.is_empty() else "BAD: %d failed" % bad.size()))
	get_tree().quit(0 if bad.is_empty() else 1)

## A plain launch, touching nothing: the menu must become visible by itself.
func _startup() -> void:
	await wait(3.0)
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	im.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var lit := 0
	for y in 36:
		for x in 64:
			if im.get_pixel(x, y).get_luminance() > 0.12: lit += 1
	await shot("startup")
	var ok: bool = game.fade.color.a < 0.01 and game.setup.is_visible_in_tree() and lit > 64 * 36 / 5
	print("RESULT startup %s: curtain %.2f, %d%% of the screen lit" % ["OK" if ok else "BAD", game.fade.color.a, lit * 100 / (64 * 36)])
	get_tree().quit(0 if ok else 1)

## Many rounds back to back in every mode and scene; memory must settle, not climb.
func _soak() -> void:
	var S: Dictionary = game.State
	var rows := []
	for i in int(a.soak):
		Settings.put("mode", [2, 1, 4, 0, 3][i % 5]); Settings.put("theme", ["studio", "neon", "sunset"][i % 3])
		if i == 0: game.open_lobby()
		else: game.results.play_again.emit()
		var ok := await until(S.LOBBY, 6.0)
		game.sim_speed = 6.0; game.sim.max_steps = 60
		game.hub.add_test_players(400, 0.3)
		while game.reg.size() < 400: await get_tree().process_frame
		game.start_round()
		ok = ok and await until(S.LIVE, 8.0)
		await wait(1.2)
		game._begin_wrap()                       # the round itself is covered elsewhere; this is about setup and teardown
		ok = ok and await until(S.RESULTS, 12.0) and game._ranking.size() == 400
		await wait(0.4)
		rows.append([OS.get_static_memory_usage() / 1048576.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
		if not ok: print("RESULT soak round %d BAD" % i)
	var line := func(r: Array) -> String: return "ram %.0f MB, video %.0f MB, nodes %d, orphans %d" % r
	var k: int = mini(15, rows.size() - 1)
	print("RESULT soak round 1: ", line.call(rows[0]), " | round %d: " % (k + 1), line.call(rows[k]), " | round %d: " % rows.size(), line.call(rows[-1]))
	get_tree().quit()

func _menu_tour() -> void:
	game.setup.refresh(); game._preview_t = 0.01
	await wait(6.0); await shot("menu")
	game.dialogs.channels(); await wait(0.6); await shot("channels")
	game.dialogs.settings(game.apply_graphics); await wait(0.4); await shot("settings")
	game.dialogs.codes(); await wait(0.4); await shot("codes")
	game.dialogs.history(); await wait(0.6); await shot("history")
	get_tree().quit()

## Cross-checks the live event stream against the final ranking, so a broken readback cannot pass as a good round.
func _audit(n: int, dur: float) -> PackedStringArray:
	var bad := PackedStringArray()
	var M := WorldDef.Mode
	var mode: int = game.world.mode
	var ev: PackedInt32Array = game.sim.event_ints
	var ids := {}
	var fins := 0
	@warning_ignore("integer_division")
	var rows := ev.size() / 8
	for e in rows:
		var kind := (ev[e * 8] >> 24) & 0xFF
		if kind != MarbleSim.EV_FINISH and kind != MarbleSim.EV_ELIM: bad.append("event %d has kind %d" % [e, kind]); break
		ids[ev[e * 8] & 0xFFFFFF] = true
		if kind == MarbleSim.EV_FINISH: fins += 1
	if game.sim.rescued > 0: bad.append("%d bodies had to be put back" % game.sim.rescued)
	if ids.size() != rows: bad.append("%d events for %d marbles" % [rows, ids.size()])
	if dur >= game.TIME_LIMIT[mode] and mode != M.COINS: bad.append("ran into the time limit")
	if a.has("debug"):
		var evf := ev.to_byte_array().to_float32_array()
		for e in mini(rows, 8): print("RESULT event %d kind=%d t=%.2f data=%.2f pos=(%.2f, %.2f, %.2f)" % [e, (ev[e * 8] >> 24) & 0xFF, (ev[e * 8 + 1] - game._start_step) / 240.0, evf[e * 8 + 3], evf[e * 8 + 4], evf[e * 8 + 5], evf[e * 8 + 6]])
	var need: int = mini(game._need, n)
	if mode == M.RACE and fins < need: bad.append("%d finishers, needed %d" % [fins, need])
	if mode == M.KNOCKOUT and fins < 1: bad.append("nobody reached the finish")
	if mode == M.PLINKO and fins < n: bad.append("%d of %d landed" % [fins, n])
	if mode == M.COINS and fins < mini(need, 3): bad.append("only %d coins dropped" % fins)
	if mode == M.DEATHMATCH and game._elim_n < n - 1: bad.append("%d of %d eliminated" % [game._elim_n, n - 1])
	if mode != M.DEATHMATCH and not game._finishers.is_empty():
		for i in mini(game._finishers.size(), 3 if n > 3 else 1):
			if game._finishers[i].player != game._ranking[i]: bad.append("live place %d differs from the final result" % (i + 1))
	return bad

## Where every marble is right now, for tools/crowding.py: radius, count, then x y z state per marble.
func _dump(path: String) -> void:
	var fin: Dictionary = game.sim.read_final_state()
	var n: int = game.sim.body_count
	var head := PackedFloat32Array([game.sim.radius, n])
	var st := PackedFloat32Array()
	st.resize(n)
	for i in n: st[i] = float(fin.state[i * 4] & 0xFF)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(head.to_byte_array()); f.store_buffer((fin.pos as PackedFloat32Array).to_byte_array()); f.store_buffer(st.to_byte_array())

func _round() -> void:
	var t0 := Time.get_ticks_msec()
	await wait(0.5)
	game.open_lobby()
	while game.state != game.State.LOBBY: await get_tree().process_frame
	game.sim_speed = minf(float(a.speed), 3.0)
	var n := int(a.players)
	game.hub.add_test_players(n, float(a.fill))
	while game.reg.size() < n: await get_tree().process_frame
	await wait(0.4); await shot("lobby"); await wait(1.6)
	game.sim_speed = float(a.speed)
	game.sim.max_steps = 60 if float(a.speed) > 1.0 else 8
	game.start_round()
	while game.state != game.State.LIVE: await get_tree().process_frame
	fps_acc.clear()
	var marks := Array((a.marks as String).split(",")).map(func(x: String) -> float: return float(x))
	while game.state == game.State.LIVE:
		if float(a.get("stop", "0")) > 0.0 and game._round_t > float(a.stop):   # frame-time probe only
			fps_acc.sort()
			print("RESULT PERF mode=%d players=%d theme=%s frame_ms median %.1f, 95%% %.1f, 99%% %.1f, worst %.1f; steps/frame %d; gpu %.1f ms; 3D scale %.2f" % [game.world.mode, n, a.theme, fps_acc[fps_acc.size() / 2],
				fps_acc[int(fps_acc.size() * 0.95)], fps_acc[int(fps_acc.size() * 0.99)], fps_acc[-1], game.sim.steps_last_frame, RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), get_viewport().scaling_3d_scale])
			save_rec()
			tag_report()
			get_tree().quit()
			return
		if a.has("trace") and game._round_t > float(a.trace) * (_traced + 1):   # where the leaders are, over time
			_traced += 1
			print("RESULT t=%d %s" % [game._round_t, game.sim.leaders.slice(0, 4).map(func(l: Dictionary) -> String: return "(%.1f, %.1f, %.1f)" % [l.pos.x, l.pos.y, l.pos.z])])
		if a.has("cam") and game.cam.shot != a.cam: game.cam.auto = false; game.cam.cut_to(a.cam)
		if not marks.is_empty() and game._round_t > marks[0]:
			var when := float(marks.pop_front())
			var at := int(when)
			if a.has("dump"): _dump("%s/%s%02d.bin" % [a.dump, a.name, at])
			if a.has("tour"):   # one picture from every camera, a moment after the cut
				for s: String in game.cam.shots() + (["launch"] if at < 3 and game.world.is_track() else []):
					game.cam.auto = false; game.cam.cut_to(s)
					for i in int(a.tour): await get_tree().process_frame
					await shot("t%02d_%s" % [at, s])
				game.cam.auto = true
			else: await shot("live_%02d" % at if at == when else "live_%05.2f" % when)
		await get_tree().process_frame
	var dur: float = game._round_t
	await wait(0.35); await shot("wrap")
	while game.state != game.State.RESULTS: await get_tree().process_frame
	await wait(2.6); await shot("results")
	save_rec()
	var r: Dictionary = game.results.rec
	var bad := PackedStringArray()
	var seen := {}
	for p: int in game._ranking: seen[p] = true
	if game._ranking.size() != n: bad.append("ranked %d of %d" % [game._ranking.size(), n])
	if seen.size() != n: bad.append("duplicate players in ranking")
	var want: int = RoundRules.winning_places(a.rule, int(a.n), n, game._seed).size()
	if r.winners.size() != want: bad.append("winners %d, wanted %d" % [r.winners.size(), want])
	if not FileAccess.file_exists(game.results.dir.path_join("winners.txt")): bad.append("not saved")
	bad.append_array(_audit(n, dur))
	var before: String = r.winners[0].name
	if n > want:
		game._pass_winner(0)
		if r.winners[0].name == before: bad.append("pass did nothing")
	fps_acc.sort()
	print("RESULT mode=%s players=%d rule=%s live=%.1fs finished=%d out=%d frame_ms(median/99%%)=%.1f/%.1f wall=%.0fs %s" % [r.mode, n, a.rule, dur, game._finish_n, game._elim_n,
		fps_acc[fps_acc.size() / 2], fps_acc[int(fps_acc.size() * 0.99)], (Time.get_ticks_msec() - t0) / 1000.0, str(worst) + " OK" if bad.is_empty() else "BAD: " + ", ".join(bad)])
	get_tree().quit(0 if bad.is_empty() else 1)
