class_name ChatHub
extends Node
## Owns the platform connections and feeds join commands to the game at a bounded rate per frame.

signal joined(entry: Dictionary)

const MAX_PER_FRAME := 1500

var sources := {}                         ## platform -> ChatSource
var _open := false
var _test_left := 0
var _test_rate := 0.0
var _test_acc := 0.0
var _test_serial := 0

const _ADJ: Array[String] = ["Turbo", "Sneaky", "Cosmic", "Salty", "Lucky", "Silent", "Mega", "Tiny", "Frosty", "Rapid", "Neon", "Grumpy", "Golden", "Wobbly", "Quantum", "Pixel", "Lazy", "Royal", "Feral", "Mellow"]
const _NOUN: Array[String] = ["Otter", "Goblin", "Pickle", "Falcon", "Wizard", "Toaster", "Panda", "Comet", "Badger", "Noodle", "Raptor", "Waffle", "Ninja", "Yeti", "Moose", "Gecko", "Viking", "Muffin", "Lobster", "Phantom"]

func connect_all() -> void:
	for p: int in [PlayerRegistry.TWITCH, PlayerRegistry.KICK, PlayerRegistry.YOUTUBE]:
		connect_platform(p)

func connect_platform(p: int) -> void:
	disconnect_platform(p)
	var key: String = ["twitch_channel", "kick_channel", "youtube_channel"][p]
	var chan := str(Settings.value(key)).strip_edges()
	if chan == "":
		return
	var s: ChatSource
	match p:
		PlayerRegistry.TWITCH: s = TwitchSource.new()
		PlayerRegistry.KICK: s = KickSource.new()
		_:
			s = YouTubeSource.new()
			(s as YouTubeSource).api_key = Settings.value("youtube_key")
	s.channel = chan
	s.command = command()
	s.set_joins_open(_open)
	sources[p] = s
	s.start()

func disconnect_platform(p: int) -> void:
	if sources.has(p):
		(sources[p] as ChatSource).stop()
		sources.erase(p)

static func command() -> String:
	var c := str(Settings.value("command")).strip_edges().to_lower()
	return c if c != "" else "!play"

func set_joins_open(open: bool) -> void:
	_open = open
	if not open:
		_test_left = 0
	for s: ChatSource in sources.values():
		s.set_joins_open(open)

func status(p: int) -> Dictionary:
	if sources.has(p):
		return (sources[p] as ChatSource).snapshot()
	return {"status": ChatSource.Status.OFF, "detail": "", "messages": 0, "queued": 0}

func any_live() -> bool:
	return sources.values().any(func(s: ChatSource) -> bool: return s.snapshot().status == ChatSource.Status.LIVE)

## Rehearsal crowd: simulated viewers who join over a few seconds. Rounds containing them are marked TEST.
func add_test_players(n: int, seconds := 6.0) -> void:
	_test_left += n
	_test_rate = maxf(_test_left / maxf(seconds, 0.1), 8.0)

func _process(delta: float) -> void:
	if not _open:
		return
	for s: ChatSource in sources.values():
		for e in s.drain(MAX_PER_FRAME):
			joined.emit(e)
	if _test_left > 0:
		_test_acc += delta * _test_rate
		var k := mini(mini(int(_test_acc), _test_left), 4000)
		_test_acc -= int(_test_acc)
		_test_left -= k
		for i in k:
			_test_serial += 1
			var h := hash(_test_serial * 2654435761)
			var nm := "%s%s%d" % [_ADJ[h % _ADJ.size()], _NOUN[(h >> 8) % _NOUN.size()], (h >> 16) % 1000]
			joined.emit({"platform": PlayerRegistry.TEST, "uid": str(_test_serial), "login": nm.to_lower(), "name": nm, "color": null, "flags": h >> 20 & 1})

func _exit_tree() -> void:
	for p: int in sources.keys():
		disconnect_platform(p)
