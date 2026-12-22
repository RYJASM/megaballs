extends SceneTree
## Settings survive a restart and secrets are not readable on disk. Run twice with APPDATA pointing at an empty folder:
##   gd --headless --script tests/persist.gd -- write     then     ... -- read
func _init() -> void:
	var s: Node = load("res://src/core/settings.gd").new()
	assert(not s.read_only)
	if OS.get_cmdline_user_args().has("write"):
		s.put("win_rule", "top5"); s.put("win_n", 69); s.put("twitch_channel", "somebody"); s.put("codes", "SECRET-CODE-1\nSECRET-CODE-2")
		s.save()
		print("RESULT wrote settings")
	else:
		var ok: bool = s.value("win_rule") == "top5" and s.value("win_n") == 69 and s.value("twitch_channel") == "somebody" and s.value("codes") == "SECRET-CODE-1\nSECRET-CODE-2"
		var raw := FileAccess.get_file_as_bytes(s.SECRET_PATH).get_string_from_ascii() + FileAccess.get_file_as_string(s.PATH)
		print("RESULT settings and codes restored: ", ok, "; codes readable on disk: ", raw.contains("SECRET"), "; results folder writable: ", s._can_write(OS.get_user_data_dir().path_join("x")), "; blocked folder detected: ", not s._can_write("C:/Windows/System32/config/MegaBallsTest"))
	s.free()
	quit()
