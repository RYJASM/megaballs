class_name PlayerRegistry
extends RefCounted
## Everyone who has entered the current round. One entry per platform account, keyed by the platform's
## permanent user id so renames and duplicate commands cannot buy extra marbles.

enum { TWITCH, KICK, YOUTUBE, TEST }
enum Join { OK, DUPLICATE, FULL, BLOCKED, NOT_ELIGIBLE, PAST_WINNER }
const PLATFORM_NAMES: Array[String] = ["Twitch", "Kick", "YouTube", "Test"]
const FLAG_SUB := 1
const FLAG_MOD := 2
const FLAG_VIP := 4

# Columns rather than objects: 200,000 rows stay cheap to hold and to scan.
var names := PackedStringArray()
var user_ids := PackedStringArray()
var logins := PackedStringArray()
var platforms := PackedByteArray()
var flags := PackedByteArray()
var colors := PackedInt32Array()          ## rgba8
var patterns := PackedByteArray()
var joined_at := PackedFloat64Array()
var platform_totals := PackedInt32Array([0, 0, 0, 0])
var rejected := {}                        ## Join -> count

var _index := {}
var _blocked := {}
var _past_winners := {}
var max_players := 200000
var eligibility := "everyone"

func configure(max_n: int, elig: String, blocklist: String, past_winners: Dictionary) -> void:
	max_players = clampi(max_n, 2, 200000)
	eligibility = elig
	_past_winners = past_winners
	_blocked.clear()
	for n in blocklist.split(",", false):
		_blocked[n.strip_edges().trim_prefix("@").to_lower()] = true

func size() -> int:
	return names.size()

func clear() -> void:
	names.clear(); user_ids.clear(); logins.clear(); platforms.clear(); flags.clear()
	colors.clear(); patterns.clear(); joined_at.clear()
	platform_totals = PackedInt32Array([0, 0, 0, 0])
	rejected.clear()
	_index.clear()

static func key_of(platform: int, uid: String) -> String:
	return "%d:%s" % [platform, uid]

## `e`: {platform, uid, name, login, color (Color or null), flags}
func join(e: Dictionary) -> int:
	var key := key_of(e.platform, e.uid)
	if _index.has(key):
		return _reject(Join.DUPLICATE)
	if names.size() >= max_players:
		return _reject(Join.FULL)
	var login: String = e.login
	if _blocked.has(login.to_lower()) or _blocked.has((e.name as String).to_lower()):
		return _reject(Join.BLOCKED)
	if eligibility == "subs" and not (int(e.flags) & (FLAG_SUB | FLAG_MOD | FLAG_VIP)) and e.platform != TEST:
		return _reject(Join.NOT_ELIGIBLE)
	if _past_winners.has(key):
		return _reject(Join.PAST_WINNER)
	_index[key] = names.size()
	names.append(clean_name(e.name))
	user_ids.append(e.uid)
	logins.append(login)
	platforms.append(e.platform)
	flags.append(e.flags)
	joined_at.append(Time.get_unix_time_from_system())
	var h := key.hash()
	colors.append(_marble_color(e.get("color"), h))
	patterns.append(_pattern(h, e.flags))
	platform_totals[e.platform] += 1
	return Join.OK

func _reject(why: int) -> int:
	rejected[why] = int(rejected.get(why, 0)) + 1
	return why

func index_of(platform: int, uid: String) -> int:
	return _index.get(key_of(platform, uid), -1)

func key_at(i: int) -> String:
	return key_of(platforms[i], user_ids[i])

func look_of(i: int) -> PackedInt32Array:
	return PackedInt32Array([colors[i], patterns[i], key_at(i).hash() & 0xFFFF, 0])

func display_color(i: int) -> Color:
	var c := colors[i]
	return Color8(c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF)

func profile_url(i: int) -> String:
	match platforms[i]:
		TWITCH: return "https://twitch.tv/" + logins[i]
		KICK: return "https://kick.com/" + logins[i]
		YOUTUBE: return "https://youtube.com/channel/" + user_ids[i]
	return ""

## Strip control, bidi and zero-width characters that could break layouts or spoof another name.
static func clean_name(raw: String) -> String:
	var out := ""
	for ch in raw:
		var u := ch.unicode_at(0)
		if u < 0x20 or (u >= 0x7F and u < 0xA0) or (u >= 0x200B and u <= 0x200F) or (u >= 0x202A and u <= 0x202E) \
				or (u >= 0x2060 and u <= 0x206F) or u == 0xFEFF or u >= 0xE0000:
			continue
		out += ch
	out = out.strip_edges()
	return out.left(32) if out != "" else "player"

## Keep the viewer's chat colour, lifted enough to read on a dark track.
static func _marble_color(c: Variant, h: int) -> int:
	var col: Color
	if c is Color:
		col = c
	else:
		col = Color.from_hsv(fmod((h & 0xFFFFF) * 0.61803398875, 1.0), 0.55 + ((h >> 5) & 31) / 80.0, 0.75 + ((h >> 11) & 31) / 128.0)
	if col.v < 0.45:
		col.v = 0.45
	return col.r8 | (col.g8 << 8) | (col.b8 << 16) | (255 << 24)

## Six finishes for everyone; the glowing nebula is more likely for subscribers. Looks never affect physics.
static func _pattern(h: int, f: int) -> int:
	var r := (h >> 7) & 0xFF
	if f & (FLAG_SUB | FLAG_MOD | FLAG_VIP) and r < 110:
		return 3
	return [0, 1, 2, 4, 5, 0, 1, 3][r & 7]
