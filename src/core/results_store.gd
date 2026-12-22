class_name ResultsStore
extends RefCounted
## Turns a finished round into something a moderator can act on, and never loses it.
## Codes are private: they appear only in the "PRIVATE" text, never in the public list or on screen.

const PRIZES := [
	{"id": "sub", "title": "Channel sub", "unit": "Channel subscription"},
	{"id": "code", "title": "Game code", "unit": "Game code"},
	{"id": "custom", "title": "Custom prize", "unit": "Prize"},
	{"id": "none", "title": "Just for fun", "unit": ""},
]

## Build the round record. `ranking` holds registry indices, best first.
static func build(cfg: Dictionary, reg: PlayerRegistry, ranking: PackedInt32Array, places: PackedInt32Array, seed_value: int, duration: float) -> Dictionary:
	var rec := {
		"id": Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"),
		"time": Time.get_datetime_string_from_system(false, true),
		"mode": cfg.mode_title, "rule": RoundRules.title(cfg.win_rule, cfg.win_n), "prize": prize_label(cfg),
		"prize_type": cfg.prize_type, "players": ranking.size(), "seed": seed_value, "duration": snappedf(duration, 0.1),
		"totals": Array(reg.platform_totals), "test": reg.platform_totals[PlayerRegistry.TEST] > 0, "winners": [],
	}
	for p in places:
		if p >= 1 and p <= ranking.size():
			rec.winners.append(winner_entry(reg, ranking[p - 1], p))
	return rec

static func winner_entry(reg: PlayerRegistry, i: int, place: int) -> Dictionary:
	return {"place": place, "name": reg.names[i], "login": reg.logins[i], "platform": PlayerRegistry.PLATFORM_NAMES[reg.platforms[i]],
		"user_id": reg.user_ids[i], "url": reg.profile_url(i), "key": reg.key_at(i), "index": i, "code": "",
		"joined": Time.get_datetime_string_from_unix_time(int(reg.joined_at[i]), true) + " UTC"}

static func prize_label(cfg: Dictionary) -> String:
	if cfg.prize_type == "none":
		return ""
	var t: String = (cfg.prize_title as String).strip_edges()
	if t != "":
		return t
	for p: Dictionary in PRIZES:
		if p.id == cfg.prize_type:
			return p.unit
	return ""

static func parse_codes(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for line in text.split("\n", false):
		var c := line.strip_edges()
		if c != "" and not out.has(c):
			out.append(c)
	return out

## Hand out one unused code per winner that lacks one. Returns the codes that remain.
static func assign_codes(rec: Dictionary, codes: PackedStringArray) -> PackedStringArray:
	var left := codes.duplicate()
	for w: Dictionary in rec.winners:
		if w.code == "" and left.size() > 0:
			w.code = left[0]
			left.remove_at(0)
	return left

## Text for moderators. With `private` true it includes game codes and account ids.
static func to_text(rec: Dictionary, private := false) -> String:
	var s := "MEGA BALLS - %s winners\n%s | %s | %s players\n" % [rec.mode, rec.time, rec.rule, comma(rec.players)]
	if rec.prize != "":
		s += "Prize: %s\n" % rec.prize
	if rec.test:
		s += "** TEST ROUND - includes simulated players **\n"
	s += "\n"
	for w: Dictionary in rec.winners:
		s += "%s  %s (%s)" % [ordinal(w.place), w.name, w.platform]
		if w.url != "":
			s += "  %s" % w.url
		s += "\n"
		if private:
			if w.code != "":
				s += "      Code: %s\n" % w.code
			elif rec.prize_type == "code":
				s += "      Code: %s\n" % ("none used, test round" if rec.test else "NONE LEFT - add more codes")
			s += "      Account id: %s | entered %s\n" % [w.user_id, w.joined]
	if private:
		s += "\nPRIVATE: contains prize details. Check the account id, not just the name, before handing out prizes.\n"
	return s

static func discord_payload(rec: Dictionary) -> Dictionary:
	var lines := PackedStringArray()
	var count := 0
	for w: Dictionary in rec.winners:
		var line := "**%s** %s (%s)" % [ordinal(w.place), md(w.name), w.platform]
		if w.url != "":
			line += " <%s>" % w.url
		if w.code != "":
			line += "\n> Code: ||%s||" % w.code
		if "\n".join(lines).length() + line.length() > 3700:   # Discord rejects descriptions over 4096 characters
			lines.append("...and %d more, see the exported file." % (rec.winners.size() - count))
			break
		lines.append(line)
		count += 1
	var fields := [{"name": "Mode", "value": rec.mode, "inline": true}, {"name": "Rule", "value": rec.rule, "inline": true},
		{"name": "Players", "value": comma(rec.players), "inline": true}]
	if rec.prize != "":
		fields.append({"name": "Prize", "value": md(rec.prize), "inline": false})
	# allowed_mentions is empty so a player called "@everyone" cannot ping the server.
	return {"username": "Mega Balls", "allowed_mentions": {"parse": []}, "embeds": [{"title": ("TEST ROUND: " if rec.test else "") + "Giveaway winners",
		"description": "\n".join(lines), "color": 0xFFB224, "fields": fields, "footer": {"text": "Round %s" % rec.id}}]}

static func md(t: String) -> String:
	for ch: String in ["\\", "*", "_", "~", "`", "|", ">", "[", "]"]:
		t = t.replace(ch, "\\" + ch)
	return t

## Write winners.txt (private), winners.json and the full placement CSV. Returns the folder or "".
static func save(rec: Dictionary, reg: PlayerRegistry, ranking: PackedInt32Array) -> String:
	var dir := Settings.results_dir().path_join("%s %s" % [rec.id, (rec.mode as String).to_lower()])
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return ""
	if not write_winners(rec, dir):
		return ""
	var f := FileAccess.open(dir.path_join("all placements.csv"), FileAccess.WRITE)
	if f == null:
		return ""
	var buf := PackedStringArray(["place,name,platform,account_id,profile"])
	for i in ranking.size():
		var p := ranking[i]
		buf.append("%d,%s,%s,%s,%s" % [i + 1, csv(reg.names[p]), PlayerRegistry.PLATFORM_NAMES[reg.platforms[p]], csv(reg.user_ids[p]), reg.profile_url(p)])
		if buf.size() >= 4096:
			f.store_string("\n".join(buf) + "\n")
			buf.clear()
	f.store_string("\n".join(buf) + "\n")
	return dir

static func write_winners(rec: Dictionary, dir: String) -> bool:
	var a := FileAccess.open(dir.path_join("winners.txt"), FileAccess.WRITE)
	var b := FileAccess.open(dir.path_join("winners.json"), FileAccess.WRITE)
	if a == null or b == null:
		return false
	a.store_string(to_text(rec, true))
	b.store_string(JSON.stringify(rec, "  "))
	return a.get_error() == OK and b.get_error() == OK

## Quote for CSV, and neutralise cells a spreadsheet would run as a formula.
static func csv(t: String) -> String:
	if t != "" and t[0] in ["=", "+", "-", "@", "\t"]:
		t = "'" + t
	return '"%s"' % t.replace('"', '""') if t.contains(",") or t.contains('"') or t.contains("'") else t

static func load_history(limit := 40) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var root := Settings.results_dir()
	var dirs := Array(DirAccess.get_directories_at(root)) if DirAccess.dir_exists_absolute(root) else []
	dirs.sort()
	dirs.reverse()
	for d: String in dirs:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join(d).path_join("winners.json")))
		if parsed is Dictionary and parsed.has("winners"):
			parsed["dir"] = root.path_join(d)
			out.append(parsed)
			if out.size() >= limit:
				break
	return out

static func ordinal(n: int) -> String:
	var t := "th"
	if n % 100 < 11 or n % 100 > 13:
		t = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return comma(n) + t

static func comma(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return ("-" if n < 0 else "") + s + out
