extends Node
## The score. Every track was written for this game and played on free sampled instruments (tools/make_music.py), so none
## of it comes from a released song. A track is up to three recordings running in lock step: a bed that always plays, the
## drive, and the tune with the big sounds. `heat` (0 to 1) says how tense the moment is and fades them in and out.

const TITLES := {
	"menu_front_row": "Front Row", "menu_house_lights": "House Lights",
	"lobby_come_on_in": "Come On In", "lobby_harbour_lights": "Harbour Lights", "lobby_after_dark": "After Dark", "lobby_side_room": "Side Room",
	"race_downhill": "Downhill", "race_hairpin": "Hairpin", "race_open_road": "Open Road",
	"knock_last_gate": "Last Gate", "knock_cut_line": "Cut Line", "brawl_the_pit": "The Pit", "brawl_storm_wall": "Storm Wall",
	"plinko_pegs": "Pegs", "plinko_free_fall": "Free Fall", "coins_loose_change": "Loose Change", "coins_small_fortune": "Small Fortune",
	"win_top_step": "Top Step", "win_encore": "Encore",
}
## What suits a scene best; it is played first there, then the others take turns.
const HOME := {"neon": ["lobby_after_dark", "race_downhill"], "sunset": ["lobby_harbour_lights", "race_open_road"], "studio": ["lobby_come_on_in", "race_hairpin"]}
const STEMS := {"menu": [""], "lobby": ["_base", "_top"], "win": [""]}        ## every other kind has three
const FULL := ["_base", "_mid", "_top"]
## Heat at which a stem starts to come in, and where it is all the way in.
const ENTER := {"_base": [-1.0, 0.0], "_mid": [0.40, 0.62], "_top": [0.68, 0.90]}
const TRIM := {"menu": -3.0, "lobby": -4.0, "win": -1.5}                      ## dB; rounds use -3
const SILENT := 0.001

class Deck:
	var player := AudioStreamPlayer.new()
	var track := ""
	var stems: Array = []
	var weight := PackedFloat32Array()
	var length := 1.0
	var age := 0.0
	var gain := 0.0
	var goal := 0.0
	var rate := 1.0

var heat := 0.0
var _heat := 0.0
var _bump := 0.0                           ## a moment's extra heat: the start, a gate closing
var _decks: Array[Deck] = []
var _kind := ""
var _theme := ""
var _next := {}                            ## kind -> track lined up
var _bags := {}                            ## kind -> tracks not heard yet
var _last := {}                            ## kind -> track played most recently
var _streams := {}
var _filter := AudioEffectLowPassFilter.new()
var _muffle := 0.0
var _muffled := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var i := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(i, "Music")
	AudioServer.set_bus_send(i, "Master")
	_filter.resonance = 0.35
	_filter.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(i, _filter)
	AudioServer.set_bus_effect_enabled(i, 0, false)
	for k in 3:                              # one playing, two that may still be fading out
		var d := Deck.new()
		d.player.bus = "Music"
		add_child(d.player)
		_decks.append(d)
	apply_volume()
	Settings.changed.connect(func(k: String) -> void:
		if k in ["vol_music", "music_on"]: apply_volume())

func apply_volume() -> void:
	var i := AudioServer.get_bus_index("Music")
	var v: float = Settings.value("vol_music")
	AudioServer.set_bus_mute(i, v < 0.005 or not Settings.value("music_on"))
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))

## The track you hear, for the settings screen.
func now_playing() -> String:
	return TITLES.get(_decks[0].track, "") if _decks[0].goal > 0.0 else ""

static func kind_of(track: String) -> String:
	return track.get_slice("_", 0)

static func files(track: String) -> PackedStringArray:
	var out := PackedStringArray()
	for s: String in STEMS.get(kind_of(track), FULL):
		out.append("res://assets/music/%s%s.ogg" % [track, s])
	return out

## Choose and start loading the next track of a kind, so it can begin on the beat later.
func prepare(kind: String, theme: String) -> String:
	if _next.has(kind):
		return _next[kind]
	var bag: Array = _bags.get(kind, [])
	if bag.is_empty():
		bag = TITLES.keys().filter(func(t: String) -> bool: return kind_of(t) == kind)
		bag.shuffle()
		if bag.size() > 1 and bag[0] == _last.get(kind, ""):                                   # never the same one twice running
			bag.append(bag.pop_front())
		if not _bags.has(kind):                                                                # the first pick fits the scenery
			for t: String in HOME.get(theme, []):
				if t in bag:
					bag.erase(t)
					bag.push_front(t)
	var pick: String = bag.pop_front()
	_bags[kind] = bag
	_next[kind] = pick
	for f in files(pick):
		if not _streams.has(f):
			ResourceLoader.load_threaded_request(f)
	return pick

## Play this kind of music. Asking again for what is already on changes nothing.
func scene(kind: String, theme: String, fade := 2.0) -> void:
	if kind == _kind and _decks[0].goal > 0.0:
		return
	_kind = kind
	_theme = theme
	_muffled = false
	_start(prepare(kind, theme), fade)

func _start(track: String, fade: float) -> void:
	_next.erase(kind_of(track))
	_last[kind_of(track)] = track
	_decks.push_front(_decks.pop_back())
	var d := _decks[0]
	d.track = track
	d.stems = STEMS.get(kind_of(track), FULL)
	var s := AudioStreamSynchronized.new()
	s.stream_count = d.stems.size()
	d.weight.resize(d.stems.size())
	var paths := files(track)
	for i in paths.size():
		if not _streams.has(paths[i]):
			var o: AudioStreamOggVorbis = ResourceLoader.load_threaded_get(paths[i]) if ResourceLoader.load_threaded_get_status(paths[i]) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE else load(paths[i])
			o.loop = true
			_streams[paths[i]] = o
		s.set_sync_stream(i, _streams[paths[i]])
		d.weight[i] = _wanted(d.stems[i])
		s.set_sync_stream_volume(i, linear_to_db(maxf(d.weight[i], SILENT)))
	d.length = _streams[paths[0]].get_length()
	d.age = 0.0
	d.goal = 1.0
	d.gain = 1.0 if fade <= 0.05 else 0.0
	d.rate = 1.0 / maxf(fade, 0.05)
	if fade <= 0.05:
		_muffle = 0.0                       # an entrance on the beat, not out of a fog
	d.player.stream = s
	d.player.volume_db = _level(d)
	d.player.play()
	for old: Deck in _decks.slice(1):
		old.goal = 0.0
		old.rate = maxf(old.rate, 1.0 / maxf(fade, 0.35))

## Straight in at full strength, on the beat. `extra` heat wears off over the first ten seconds or so.
func enter(kind: String, theme: String, h: float, extra: float) -> void:
	heat = h
	_bump = extra
	_heat = h + extra
	scene(kind, theme, 0.0)

## Fade away. With `sink` it also goes dull, as if the doors closed on it.
func hush(seconds: float, sink := false) -> void:
	_kind = ""
	_muffled = sink
	for d in _decks:
		d.goal = 0.0
		d.rate = 1.0 / maxf(seconds, 0.05)

func skip() -> void:
	if _kind != "":
		_start(prepare(_kind, _theme), 1.2)

func bump(amount: float) -> void:
	_bump = maxf(_bump, amount)

func _wanted(stem: String) -> float:
	var e: Array = ENTER.get(stem, [-1.0, 0.0])
	return smoothstep(e[0], e[1], _heat)

func _level(d: Deck) -> float:
	# A straight line sounds like a dip in the middle of a crossfade; a quarter circle does not.
	return linear_to_db(maxf(sin(d.gain * PI * 0.5), SILENT)) + TRIM.get(kind_of(d.track), -3.0) + Sfx.duck_db() * 0.55

func _process(delta: float) -> void:
	_bump = maxf(_bump - delta * 0.06, 0.0)
	var want := clampf(heat + _bump, 0.0, 1.0)
	_heat = lerpf(_heat, want, 1.0 - exp(-delta / (0.9 if want > _heat else 2.6)))
	for d in _decks:
		if not d.player.playing:
			continue
		d.age += delta
		d.gain = move_toward(d.gain, d.goal, d.rate * delta)
		if d.gain <= 0.0 and d.goal <= 0.0:
			d.player.stop()
			continue
		d.player.volume_db = _level(d)
		var s: AudioStreamSynchronized = d.player.stream
		for i in d.stems.size():
			if d == _decks[0] and d.goal > 0.0:          # a track on its way out keeps the shape it had
				d.weight[i] = move_toward(d.weight[i], _wanted(d.stems[i]), delta / 1.6)
				s.set_sync_stream_volume(i, linear_to_db(maxf(d.weight[i], SILENT)))
	# Waiting can take a while, so the menu and the lobby move on after two times through.
	var now := _decks[0]
	if _kind in ["menu", "lobby"] and now.goal > 0.0:
		if now.age > now.length * 2.0 - 12.0:
			prepare(_kind, _theme)
		if now.age > now.length * 2.0 - 4.0:
			_start(prepare(_kind, _theme), 4.0)
	_muffle = move_toward(_muffle, 1.0 if _muffled else 0.0, delta * (1.6 if _muffled else 3.0))
	var bus := AudioServer.get_bus_index("Music")
	AudioServer.set_bus_effect_enabled(bus, 0, _muffle > 0.0)
	_filter.cutoff_hz = 20000.0 * pow(450.0 / 20000.0, _muffle)
