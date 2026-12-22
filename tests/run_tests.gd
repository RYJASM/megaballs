extends Node
## Headless unit tests: godot --headless --path . res://tests/run_tests.tscn
var fails := 0
var checks := 0
var finished := ""

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL  ", what)

func eq(a: Variant, b: Variant, what: String) -> void:
	ok(a == b, "%s: got %s, wanted %s" % [what, a, b])

func _ready() -> void:
	# A section that hits a script error stops early without failing a check, so each must report that it finished.
	for section: String in ["_twitch", "_kick", "_youtube", "_commands", "_registry", "_rules", "_ranking", "_results", "_levels", "_music", "_names"]:
		finished = ""
		call(section)
		ok(finished == section, section + " crashed before finishing")
	print("%d checks, %d failed" % [checks, fails])
	get_tree().quit(1 if fails else 0)

func _twitch() -> void:
	var base := "@badge-info=subscriber/18;badges=subscriber/18;color=#F10B7E;display-name=Alyy;mod=0;room-id=1;subscriber=1;user-id=77;user-type= :alyy!alyy@alyy.tmi.twitch.tv PRIVMSG #chan :"
	var e := TwitchSource.parse_privmsg(base + "!play", "!play")
	eq(e.get("uid"), "77", "twitch uid"); eq(e.get("login"), "alyy", "twitch login"); eq(e.get("name"), "Alyy", "twitch name")
	eq(e.get("flags"), PlayerRegistry.FLAG_SUB, "twitch sub flag"); eq(e.get("color"), Color.html("#F10B7E"), "twitch color")
	eq(TwitchSource.parse_privmsg(base + "hello !play", "!play"), {}, "command must come first")
	eq(TwitchSource.parse_privmsg(base + "!player one", "!play"), {}, "longer word is not the command")
	ok(not TwitchSource.parse_privmsg(base + "!PLAY please", "!play").is_empty(), "case and trailing words")
	ok(not TwitchSource.parse_privmsg(base + "!play \U000E0000", "!play").is_empty(), "invisible suffix from chat clients")
	eq(TwitchSource.parse_privmsg(base.replace("room-id=1;", "room-id=1;source-room-id=2;") + "!play", "!play"), {}, "shared chat from another channel")
	var evil := TwitchSource.parse_privmsg("@display-name=;user-id=5 :bob!bob@x PRIVMSG #c :!play :) PRIVMSG #x :hi", "!play")
	eq(evil.get("login"), "bob", "message text cannot spoof the sender")
	finished = "_twitch"

func _kick() -> void:
	var inner := {"id": "a", "chatroom_id": 1, "content": "!play", "sender": {"id": 8481487, "username": "Kicker", "slug": "kicker", "identity": {"color": "#E9113C", "badges": [{"type": "subscriber", "count": 3}]}}}
	var m := {"push": {"channel": "chatrooms.1.v2", "pub": {"data": {"event": "App\\Events\\ChatMessageEvent", "data": JSON.stringify(inner)}}}}
	var e := KickSource.parse_push(JSON.parse_string(JSON.stringify(m)), "!play")
	eq(e.get("uid"), "8481487", "kick uid is an integer string"); eq(e.get("name"), "Kicker", "kick name"); eq(e.get("flags"), 1, "kick sub")
	inner.content = "nice !play"; m.push.pub.data.data = JSON.stringify(inner)
	eq(KickSource.parse_push(m, "!play"), {}, "kick non-command")
	for bad: Variant in [null, [], {}, {"push": {}}, {"push": {"pub": {"data": {"data": "not json"}}}}]:
		eq(KickSource.parse_push(bad, "!play"), {}, "kick malformed payload")
	eq(KickSource._uuid().length(), 36, "uuid length")
	finished = "_kick"

func _youtube() -> void:
	var it := {"snippet": {"displayMessage": "!play", "publishedAt": "2026-12-22T10:00:05.123Z"}, "authorDetails": {"channelId": "UC1", "displayName": "@Viewer", "isChatSponsor": true}}
	var t := Time.get_unix_time_from_datetime_string("2026-12-22T10:00:00")
	eq(YouTubeSource.parse_item(it, "!play", t).get("name"), "Viewer", "youtube name")
	eq(YouTubeSource.parse_item(it, "!play", t + 60), {}, "youtube ignores chat from before the lobby")
	for pair: Array in [["https://www.youtube.com/watch?v=jfKfPfyJRdk&t=3", "jfKfPfyJRdk"], ["https://youtu.be/jfKfPfyJRdk", "jfKfPfyJRdk"], ["https://studio.youtube.com/video/jfKfPfyJRdk/livestreaming", "jfKfPfyJRdk"], ["@LofiGirl", ""]]:
		eq(YouTubeSource.video_id(pair[0]), pair[1], "video id " + pair[0])
	eq(YouTubeSource.explain({"code": 403, "json": {"error": {"errors": [{"reason": "quotaExceeded"}]}}}).left(9), "Daily API", "quota message")
	finished = "_youtube"

func _commands() -> void:
	for pair: Array in [["Name", "name"], ["@Name", "name"], ["https://www.twitch.tv/Name?x=1", "name"], ["https://kick.com/name/", "name"], [" #name ", "name"]]:
		eq(ChatSource.normalise(pair[0]), pair[1], "channel " + pair[0])
	finished = "_commands"

func _p(uid: String, nm := "", platform := 0, f := 0) -> Dictionary:
	return {"platform": platform, "uid": uid, "login": (nm if nm else "u" + uid).to_lower(), "name": nm if nm else "u" + uid, "color": null, "flags": f}

func _registry() -> void:
	var r := PlayerRegistry.new()
	r.configure(3, "everyone", "Nightbot, @badguy", {"0:99": true})
	eq(r.join(_p("1")), PlayerRegistry.Join.OK, "join"); eq(r.join(_p("1", "renamed")), PlayerRegistry.Join.DUPLICATE, "one entry per account")
	eq(r.join(_p("1", "", 1)), PlayerRegistry.Join.OK, "same id on another platform is another person")
	eq(r.join(_p("5", "NightBot")), PlayerRegistry.Join.BLOCKED, "bot"); eq(r.join(_p("6", "badguy")), PlayerRegistry.Join.BLOCKED, "blocklist")
	eq(r.join(_p("99")), PlayerRegistry.Join.PAST_WINNER, "past winner")
	eq(r.join(_p("2")), PlayerRegistry.Join.OK, "third"); eq(r.join(_p("3")), PlayerRegistry.Join.FULL, "full")
	eq(r.size(), 3, "size")
	r.clear(); r.configure(10, "subs", "", {})
	eq(r.join(_p("1")), PlayerRegistry.Join.NOT_ELIGIBLE, "subs only"); eq(r.join(_p("2", "", 0, 1)), PlayerRegistry.Join.OK, "sub ok")
	eq(PlayerRegistry.clean_name("a\u202Eb\u200Bc\n"), "abc", "control characters stripped")
	eq(PlayerRegistry.clean_name("\u200B"), "player", "invisible name")
	eq(PlayerRegistry.clean_name("日本語"), "日本語", "unicode kept")
	var big := PlayerRegistry.new(); big.configure(200000, "everyone", "", {})
	var t0 := Time.get_ticks_msec()
	for i in 200000: big.join(_p(str(i)))
	eq(big.size(), 200000, "200k players"); print("200k joins in %d ms" % (Time.get_ticks_msec() - t0))
	finished = "_registry"

func _rules() -> void:
	var w := RoundRules.winning_places
	eq(Array(w.call("first", 1, 50)), [1], "first"); eq(Array(w.call("last", 1, 50)), [50], "last"); eq(Array(w.call("top3", 0, 2)), [1, 2], "top 3 of 2")
	eq(Array(w.call("lastn", 2, 50)), [50, 49], "last n"); eq(Array(w.call("firstlast", 0, 1)), [1], "first+last solo")
	eq(Array(w.call("place", 69, 50)), [50], "lucky place clamps"); eq(w.call("random", 5, 50, 9).size(), 5, "random n")
	eq(w.call("random", 5, 50, 9), w.call("random", 5, 50, 9), "random is reproducible from the seed"); eq(w.call("first", 1, 0).size(), 0, "nobody")
	eq(RoundRules.finishers_needed("top5", 0, 100), 5, "need 5"); eq(RoundRules.finishers_needed("last", 0, 100), 100, "need all")
	finished = "_rules"

func _fin(events: Array, n: int) -> Dictionary:
	var b := PackedByteArray(); b.resize(maxi(events.size(), 1) * 32)
	for i in events.size():
		var e: Array = events[i]     # kind, slot, step, frac, data
		b.encode_u32(i * 32, (e[0] << 24) | e[1]); b.encode_u32(i * 32 + 4, e[2]); b.encode_float(i * 32 + 8, e[3]); b.encode_float(i * 32 + 12, e[4])
	var pos := PackedFloat32Array(); pos.resize(n * 4)
	var kills := PackedInt32Array(); kills.resize(n)
	return {"events": b.to_int32_array(), "pos": pos, "vel": pos.duplicate(), "kills": kills, "state": PackedInt32Array()}

func _ranking() -> void:
	var all := PackedByteArray(); all.resize(6); all.fill(1)
	var f := _fin([[1, 2, 500, 0.9, 0], [1, 0, 500, 0.2, 0], [1, 4, 400, 0.5, 0]], 6)
	f.pos[1 * 4 + 3] = 100.0; f.pos[3 * 4 + 3] = 300.0; f.pos[5 * 4 + 3] = 200.0
	eq(Array(RoundRules.rank_slots(WorldDef.Mode.RACE, f, 6, [], all)), [4, 0, 2, 3, 5, 1], "race: sub-step photo finish, then distance")
	f = _fin([[2, 1, 100, 0, 0], [2, 3, 300, 0, 0], [2, 0, 200, 0, 0], [2, 5, 200, 0, 0]], 6)
	f.kills[2] = 1; f.kills[4] = 7; f.kills[5] = 3
	eq(Array(RoundRules.rank_slots(WorldDef.Mode.DEATHMATCH, f, 6, [], all)), [4, 2, 3, 5, 0, 1], "deathmatch: survivors, then latest eliminated, ties by KOs")
	f = _fin([[2, 1, 100, 0, 250.0], [2, 3, 90, 0, 400.0], [1, 0, 900, 0, 0]], 6)
	f.pos[2 * 4 + 3] = 500.0; f.pos[4 * 4 + 3] = 600.0; f.pos[5 * 4 + 3] = 550.0
	eq(Array(RoundRules.rank_slots(WorldDef.Mode.KNOCKOUT, f, 6, [], all)), [0, 4, 5, 2, 3, 1], "knockout: finishers, alive, then furthest eliminated")
	f = _fin([[1, 0, 100, 0, 6.0], [1, 1, 900, 0, 0.0], [1, 2, 200, 0, 12.0], [1, 3, 50, 0, 6.0]], 4)
	eq(Array(RoundRules.rank_slots(WorldDef.Mode.PLINKO, f, 4, LevelBuilder.PLINKO_SCORES, all.slice(0, 4))), [2, 1, 3, 0], "plinko: score, then earliest")
	f = _fin([[1, 0, 100, 0, 1.0], [1, 5, 80, 0, 1.0]], 6)
	var players := PackedByteArray([1, 1, 1, 0, 0, 1])
	f.pos[1 * 4 + 2] = 3.0; f.pos[2 * 4 + 2] = 9.0
	eq(Array(RoundRules.rank_slots(WorldDef.Mode.COINS, f, 6, [], players)), [5, 0, 2, 1], "coins: order of falling, house coins ignored")
	f = _fin([[1, 0, 100, 0, 0], [1, 0, 200, 0, 0]], 1)
	eq(RoundRules.rank_slots(WorldDef.Mode.RACE, f, 1, [], PackedByteArray([1])).size(), 1, "nobody is ranked twice")
	finished = "_ranking"

func _results() -> void:
	var r := PlayerRegistry.new(); r.configure(10, "everyone", "", {})
	r.join(_p("1", "=cmd()")); r.join(_p("2", "@everyone")); r.join(_p("3", "a,b\"c"))
	var cfg := {"mode_title": "Race", "win_rule": "top3", "win_n": 3, "prize_type": "code", "prize_title": "Steam key"}
	var rec := ResultsStore.build(cfg, r, PackedInt32Array([1, 0, 2]), PackedInt32Array([1, 2, 3]), 5, 61.2)
	eq(rec.winners.size(), 3, "three winners"); eq(rec.winners[0].name, "@everyone", "order")
	var left := ResultsStore.assign_codes(rec, ResultsStore.parse_codes("AAA\n\n BBB \nAAA\n"))
	eq(rec.winners[1].code, "BBB", "codes are trimmed and de-duplicated"); eq(rec.winners[2].code, "", "ran out of codes"); eq(left.size(), 0, "codes used up")
	ok(not ResultsStore.to_text(rec).contains("AAA"), "public text never contains a code"); ok(ResultsStore.to_text(rec, true).contains("AAA"), "private text has it")
	eq(ResultsStore.discord_payload(rec).allowed_mentions, {"parse": []}, "names cannot ping a Discord server")
	eq(ResultsStore.csv("=cmd()"), "\"'=cmd()\"", "spreadsheet formula neutralised"); eq(ResultsStore.csv("a,b\"c"), "\"a,b\"\"c\"", "csv quoting")
	eq([ResultsStore.ordinal(1), ResultsStore.ordinal(12), ResultsStore.ordinal(23), ResultsStore.ordinal(1011)], ["1st", "12th", "23rd", "1,011th"], "ordinals")
	finished = "_results"

## Every track is there in full, its layers are exactly as long as each other, and no kind plays one track twice running.
func _music() -> void:
	var kinds := {}
	for t: String in Music.TITLES:
		kinds[Music.kind_of(t)] = kinds.get(Music.kind_of(t), 0) + 1
		var lengths := []
		for f in Music.files(t):
			ok(ResourceLoader.exists(f), "missing " + f)
			if ResourceLoader.exists(f):
				lengths.append((load(f) as AudioStream).get_length())
		ok(lengths.size() == Music.files(t).size() and lengths.max() - lengths.min() < 0.00001 and lengths[0] > 60.0, "%s layers differ in length: %s" % [t, lengths])
	for k: String in ["menu", "lobby", "race", "knock", "brawl", "plinko", "coins", "win"]:
		ok(kinds.get(k, 0) >= 2, "only %d tracks for %s" % [kinds.get(k, 0), k])
	for theme: String in Music.HOME:
		Music._bags.clear()
		Music._next.clear()
		eq(Music.prepare("lobby", theme), Music.HOME[theme][0], "the first lobby track suits the scene")
	var before := ""
	for i in 40:
		Music.scene("race", "neon", 0.0)
		var now: String = Music._decks[0].track
		ok(now != before and Music.kind_of(now) == "race", "%s after %s" % [now, before])
		before = now
		Music.hush(0.05)
	Music.enter("brawl", "neon", 0.28, 0.70)
	ok(Music._decks[0].gain == 1.0 and Music._decks[0].weight[2] > 0.9, "a round opens with everything in")
	Music._heat = 0.3
	ok(Music._wanted("_base") == 1.0 and Music._wanted("_mid") == 0.0 and Music._wanted("_top") == 0.0, "calm keeps the bed and drops the tune")
	Music.hush(0.05)
	finished = "_music"

## Names on screen: what crosses stacks up, what cannot be read is left out, and what is up stays up.
func _names() -> void:
	var cam := Director.new()
	add_child(cam)
	cam.current = true
	cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, 20))
	var n := Widgets.NameTags.new()
	n.size = get_viewport().get_visible_rect().size
	n.cam = cam
	add_child(n)
	var entry := func(slot: int, at: Vector3, minor: bool, place := 0, vel := Vector3.ZERO) -> Dictionary:
		return {"slot": slot, "pos": at, "vel": vel, "name": "Player%d" % slot, "place": place, "spot": false, "minor": minor}
	var run := func(t: Array, seconds: float) -> void:
		n.tags.assign(t)
		for i in int(seconds * 60.0): n._process(1.0 / 60.0)
	var three := [entry.call(1, Vector3.ZERO, false, 1), entry.call(2, Vector3(0.3, 0, 0), false, 2), entry.call(3, Vector3(-0.3, 0.1, 0), false, 3)]
	run.call(three, 1.0)
	eq(n._live.size(), 3, "three leaders side by side all keep their names")
	var r: Array = n._live.values().map(func(g: Widgets.NameTags.Tag) -> Rect2: return g.rect)
	ok(r.size() == 3 and not r[0].intersects(r[1]) and not r[0].intersects(r[2]) and not r[1].intersects(r[2]), "names that would overlap are stacked")
	n.clear()
	run.call([entry.call(4, Vector3(2, 0, 0), true)], 0.5)
	n.watched = {4: {"pos": Vector3(2.5, 0, 0), "vel": Vector3.ZERO}}
	run.call([], 2.0)
	ok(n._live.has(4) and n._live[4].a == 1.0 and absf(n._live[4].pos.x - 2.5) < 0.05, "a name stays up and follows its marble when others are reported instead")
	for i in 50:
		if n._live.has(4): run.call([], 0.1)
	ok(not n._live.has(4), "and makes room after a while")
	run.call([entry.call(4, Vector3(2, 0, 0), true)], 0.3)
	ok(not n._live.has(4), "a name that just left does not blink back")
	n.clear()
	n.watched = {}
	run.call([entry.call(5, Vector3.ZERO, true, 0, Vector3(60, 0, 0))], 0.05)
	ok(not n._live.has(5), "no name for a marble that is about to leave the picture")
	run.call([entry.call(6, Vector3.ZERO, true)], 0.5)
	n.banner = Rect2(Vector2.ZERO, n.size)
	run.call([entry.call(6, Vector3.ZERO, true)], 0.5)
	ok(not n._live.has(6), "names give way to a big announcement")
	n.queue_free()
	cam.queue_free()
	finished = "_names"

func _levels() -> void:
	for s in 60:
		var w := TrackBuilder.build(s * 7919 + 1, 800.0, 5 if s % 2 else 0)
		var n := w.track_pos.size()
		var worst := 1e9
		for a in range(0, n, 3):        # the run must never pass through itself
			for b in range(a + 45, n, 3):
				var d := w.track_pos[a] - w.track_pos[b]
				if absf(d.y) < 7.0:
					worst = minf(worst, Vector2(d.x, d.z).length() - w.track_hw[a] - w.track_hw[b])
		ok(worst > 0.5, "track seed %d overlaps itself (clearance %.1f)" % [s * 7919 + 1, worst])
		ok(w.finish_s < w.end_s and w.end_s < n, "finish before end")
		eq(w.track_pos, TrackBuilder.build(s * 7919 + 1, 800.0, 5 if s % 2 else 0).track_pos, "seed reproduces the track")
	for m in 5:
		var w := LevelBuilder.build(m, 3)
		ok(w.prims.size() < WorldDef.MAX_PRIMS, "prim budget")
		var g := w.build_grid()
		var most := 0
		for c in range(1, g.cells.size(), 2): most = maxi(most, g.cells[c])
		ok(most <= 48, "mode %d has a grid cell listing %d obstacles (solver reads 48)" % [m, most])
	finished = "_levels"
