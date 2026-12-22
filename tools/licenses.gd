extends SceneTree
## Writes dist/Licenses.txt: every third-party notice the build must ship with.
func _init() -> void:
	var out := PackedStringArray(["MEGA BALLS - THIRD-PARTY NOTICES", "", "ARTWORK",
		"Environments and surface textures by Poly Haven (polyhaven.com), released under CC0:",
		"brown_photostudio_02, shanghai_bund, belfast_sunset_puresky, oak_veneer_01, rosewood_veneer1, dark_wood,",
		"marble_01, brushed_concrete, metal_plate, velour_velvet, granite_tile.", "",
		"MUSIC", "All music was written for this game. It is played on recorded instruments from these libraries, with thanks:",
		"VSCO 2 Community Edition by Versilian Studios / Sam Gossner and Ivy Audio / Simon Dalzell (CC0);",
		"Virtuosity Drums by Versilian Studios and Karoryfer Samples (CC0); D. Smolken Double Bass (CC0);",
		"Big Rusty Drums, Growlybass, Emilyguitar, Shinyguitar and Body Percussion by Karoryfer Samples (CC0);",
		"jRhodes3c by Jeff Learman (CC BY 4.0, github.com/sfzinstruments/jlearman.jRhodes3c).", "",
		"FONTS", "Barlow and Barlow Condensed", "", FileAccess.get_file_as_string("res://assets/fonts/OFL.txt").strip_edges(), "",
		"ENGINE", "This game uses Godot Engine, available under the following license:", "", Engine.get_license_text().strip_edges(), "",
		"COMPONENTS INCLUDED WITH THE ENGINE", ""])
	for c: Dictionary in Engine.get_copyright_info():
		out.append(c.name)
		for p: Dictionary in c.parts:
			for l: String in p.copyright: out.append("  (c) " + l)
			out.append("  License: " + p.license)
		out.append("")
	var texts := Engine.get_license_info()
	for k: String in texts:
		out.append_array(["-".repeat(80), k, "-".repeat(80), (texts[k] as String).strip_edges(), ""])
	FileAccess.open("res://dist/Licenses.txt", FileAccess.WRITE).store_string("\r\n".join(out).replace("\r\n", "\n").replace("\n", "\r\n"))
	quit()
