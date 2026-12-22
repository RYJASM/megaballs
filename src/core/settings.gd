extends Node
## Persistent preferences. Anything secret (API key, webhook, unused game codes) lives in a separate
## encrypted file and is never drawn on screen unmasked, because this app is usually being broadcast.

signal changed(key: String)

const PATH := "user://settings.cfg"
const SECRET_PATH := "user://secrets.bin"
const DEFAULTS := {
	"twitch_channel": "", "kick_channel": "", "youtube_channel": "",
	"command": "!play", "max_players": 200000,
	"eligibility": "everyone", "skip_past_winners": false, "blocklist": "nightbot, streamelements, streamlabs, moobot, fossabot, botrix, kickbot",
	"mode": 0, "win_rule": "first", "win_n": 3, "prize_type": "sub", "prize_title": "",
	"theme": "studio", "length": "medium", "countdown": 60, "seed": "",
	"quality": "high", "fps_cap": 120, "fullscreen": false, "auto_scale": true, "dof": true, "camera_shake": true,
	"vol_master": 0.8, "vol_sfx": 0.8, "vol_ambience": 0.6, "vol_atmosphere": 0.6, "vol_music": 0.55, "music_on": true,
	"show_joins": true, "show_tags": true, "auto_discord": false,
}
const SECRET_DEFAULTS := {"youtube_key": "", "discord_webhook": "", "codes": ""}

## Graphics presets. `msaa` is a Viewport.MSAA value.
const QUALITY := {
	"low": {"msaa": 0, "ssr": false, "ssil": false, "volumetrics": false, "ssao": false, "shadow_dist": 90.0, "marble_shadow": 45.0, "lod": 0.7, "shadow_size": 2048},
	"medium": {"msaa": 1, "ssr": false, "ssil": false, "volumetrics": false, "ssao": true, "shadow_dist": 130.0, "marble_shadow": 70.0, "lod": 0.9, "shadow_size": 4096},
	"high": {"msaa": 2, "ssr": true, "ssil": false, "volumetrics": false, "ssao": true, "shadow_dist": 170.0, "marble_shadow": 95.0, "lod": 1.0, "shadow_size": 4096},
	"ultra": {"msaa": 2, "ssr": true, "ssil": true, "volumetrics": true, "ssao": true, "shadow_dist": 220.0, "marble_shadow": 130.0, "lod": 1.5, "shadow_size": 8192},
}

var _values := DEFAULTS.duplicate()
var _secrets := SECRET_DEFAULTS.duplicate()
var _dirty := false
var _dirty_secret := false
## Test runs must never touch the streamer's real preferences.
var read_only := false
var results_fallback := false              ## Documents was blocked, results are in the app's own folder
var _results_dir := ""

func _init() -> void:
	read_only = Array(OS.get_cmdline_args() + OS.get_cmdline_user_args()).any(func(a: String) -> bool: return a.begins_with("--autotest") or a.contains("res://tests/"))
	var f := ConfigFile.new()
	if f.load(PATH) == OK:
		for k: String in DEFAULTS:
			var v: Variant = f.get_value("settings", k, DEFAULTS[k])
			if typeof(v) == typeof(DEFAULTS[k]) or (v is float and DEFAULTS[k] is int):
				_values[k] = v
	var s := ConfigFile.new()
	if s.load_encrypted_pass(SECRET_PATH, _pass()) == OK:
		for k: String in SECRET_DEFAULTS:
			_secrets[k] = str(s.get_value("secrets", k, ""))

func _pass() -> String:
	return "megaballs:" + OS.get_unique_id()

func value(key: String) -> Variant:
	return _secrets[key] if _secrets.has(key) else _values[key]

func put(key: String, v: Variant) -> void:
	if value(key) == v:
		return
	if _secrets.has(key):
		_secrets[key] = str(v)
		_dirty_secret = true
	else:
		_values[key] = v
		_dirty = true
	changed.emit(key)
	save.call_deferred()

func save() -> void:
	if read_only:
		return
	if _dirty:
		_dirty = false
		var f := ConfigFile.new()
		for k: String in _values:
			f.set_value("settings", k, _values[k])
		f.save(PATH)
	if _dirty_secret:
		_dirty_secret = false
		var s := ConfigFile.new()
		for k: String in _secrets:
			s.set_value("secrets", k, _secrets[k])
		s.save_encrypted_pass(SECRET_PATH, _pass())

func quality() -> Dictionary:
	return QUALITY.get(value("quality"), QUALITY.high)

## Where winners are saved: visible, predictable, easy to share with moderators.
## Windows can block new apps from writing to Documents (Controlled folder access), so that is checked first.
func results_dir() -> String:
	if read_only:
		return ProjectSettings.globalize_path("user://autotest_results")
	if _results_dir == "":
		_results_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("Mega Balls Results")
		if not _can_write(_results_dir):
			_results_dir = ProjectSettings.globalize_path("user://results")
			results_fallback = true
	return _results_dir

static func _can_write(dir: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	var probe := dir.path_join(".write_test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	return DirAccess.remove_absolute(probe) == OK
