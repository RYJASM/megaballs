class_name RoundRules
extends RefCounted
## Who wins. Pure functions over the event log so they can be unit-tested without a GPU.

const RULES := [
	{"id": "first", "title": "First place", "n": false},
	{"id": "last", "title": "Last place", "n": false},
	{"id": "top3", "title": "Top 3", "n": false},
	{"id": "top5", "title": "Top 5", "n": false},
	{"id": "top10", "title": "Top 10", "n": false},
	{"id": "topn", "title": "Top N", "n": true},
	{"id": "lastn", "title": "Last N", "n": true},
	{"id": "firstlast", "title": "First + last", "n": false},
	{"id": "place", "title": "Lucky place", "n": true},
	{"id": "random", "title": "Random N", "n": true},
]

static func title(rule: String, n: int) -> String:
	match rule:
		"topn": return "Top %d" % n
		"lastn": return "Last %d" % n
		"place": return "Place #%d" % n
		"random": return "%d random" % n
	for r: Dictionary in RULES:
		if r.id == rule:
			return r.title
	return rule

## Winning places (1-based) for `players` entrants.
static func winning_places(rule: String, n: int, players: int, seed_value := 0) -> PackedInt32Array:
	var out := PackedInt32Array()
	if players <= 0:
		return out
	n = clampi(n, 1, players)
	match rule:
		"first": out.append(1)
		"last": out.append(players)
		"top3", "top5", "top10", "topn":
			var k: int = {"top3": 3, "top5": 5, "top10": 10}.get(rule, n)
			for i in mini(k, players): out.append(i + 1)
		"lastn":
			for i in n: out.append(players - i)
		"firstlast":
			out.append(1)
			if players > 1: out.append(players)
		"place": out.append(n)
		"random":
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value
			var seen := {}
			while seen.size() < n:
				seen[rng.randi_range(1, players)] = true
			for p: int in seen: out.append(p)
			out.sort()
	return out

## How many finishers must be recorded before the winners are certain (race-style modes).
static func finishers_needed(rule: String, n: int, players: int, seed_value := 0) -> int:
	match rule:
		"last", "lastn", "firstlast": return players
	var w := winning_places(rule, n, players, seed_value)
	return w[-1] if w.size() > 0 else 0

## The one ordering of finishers, used for both the live board and the saved result so the two can never disagree.
## Smaller is better: time to 1/16384 of a physics step (plinko: best slot first), then body slot, which is shuffled.
static func finish_key(mode: int, step: int, frac: float, score: int, slot: int) -> int:
	var t := (step << 14) | int(clampf(frac, 0.0, 1.0) * 16383.0)
	if mode == WorldDef.Mode.PLINKO:
		t = ((2000 - score) << 26) + (t >> 9)
	return (t << 18) | slot

## Complete finishing order, best first, as body slots.
## `fin` is MarbleSim.read_final_state(); `is_player` maps slot -> bool-ish (house coins are 0).
static func rank_slots(mode: int, fin: Dictionary, count: int, scores: Array[int], is_player: PackedByteArray) -> PackedInt32Array:
	var ev: PackedInt32Array = fin.events
	var evf := ev.to_byte_array().to_float32_array()
	var pos: PackedFloat32Array = fin.pos
	var vel: PackedFloat32Array = fin.vel
	var kills: PackedInt32Array = fin.kills
	var done := PackedByteArray()
	done.resize(count)
	# Sort keys pack into one int64 so the engine's native sort does the heavy lifting:
	# [group:4][primary:38][slot:18], smaller is better.
	var keys := PackedInt64Array()
	@warning_ignore("integer_division")
	var n_events: int = ev.size() / 8
	for e in n_events:
		var o := e * 8
		var kid := ev[o]
		var slot := kid & 0xFFFFFF
		var kind := (kid >> 24) & 0xFF
		if slot >= count or kind == 0 or not is_player[slot] or done[slot]:
			continue
		done[slot] = 1
		var step := ev[o + 1]
		var data := evf[o + 3]
		var primary := 0
		var group := 0
		if kind == 2:   # eliminated
			group = 8
			if mode == WorldDef.Mode.KNOCKOUT:
				primary = int((4000.0 - clampf(data, 0.0, 4000.0)) * 1000.0)      # further along is better
			else:
				primary = (1 << 36) - (step << 6) - mini(kills[slot], 63)           # later is better, then KOs
		else:
			var score := scores[clampi(int(data), 0, scores.size() - 1)] if mode == WorldDef.Mode.PLINKO else 0
			keys.append(finish_key(mode, step, evf[o + 2], score, slot))
			continue
		keys.append((group << 56) | (primary << 18) | slot)
	for slot in count:   # still in play when the round was called
		if done[slot] or not is_player[slot]:
			continue
		var o := slot * 4
		var primary := 0
		match mode:
			WorldDef.Mode.RACE, WorldDef.Mode.KNOCKOUT:
				primary = int((4000.0 - clampf(pos[o + 3], 0.0, 4000.0)) * 1000.0)
			WorldDef.Mode.DEATHMATCH:
				primary = (100000 - mini(kills[slot], 99999)) * 1000 + int((1.0 - clampf(vel[o + 3], 0.0, 1.0)) * 999.0)
			WorldDef.Mode.PLINKO:
				primary = int(clampf(pos[o + 1] + 100.0, 0.0, 1000.0) * 1000.0)
			WorldDef.Mode.COINS:
				primary = int((500.0 - clampf(pos[o + 2], -500.0, 500.0)) * 1000.0)
		keys.append((4 << 56) | (primary << 18) | slot)
	keys.sort()
	var out := PackedInt32Array()
	out.resize(keys.size())
	for i in keys.size():
		out[i] = keys[i] & 0x3FFFF
	return out
