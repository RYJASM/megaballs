extends Node3D
## Developer bench: spawn N bodies in a level, run it, print GPU cost and save screenshots.
var sim: MarbleSim
var cam := Camera3D.new()
var stage := Stage.new()
var vis := WorldVisual.new()
var t := 0.0
var shots := {}
var n := 5000
var prof := false
var mode := 0
var theme := "studio"
var out := "user://"
var started := false
var gpu_acc := 0.0
var frames := 0
var view_s := 0.0
var marks: Array = [4.8, 7.0, 12.0, 20.0]
var speed := 3.0   # sim seconds per wall second

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	for s in a:
		if s.begins_with("--players="): n = int(s.get_slice("=", 1))
		if s.begins_with("--marks="): marks = Array(s.get_slice("=", 1).split(",")).map(func(x: String) -> float: return float(x))
		if s.begins_with("--mode="): mode = int(s.get_slice("=", 1))
		if s == "--profile": prof = true
		if s.begins_with("--theme="): theme = s.get_slice("=", 1)
		if s.begins_with("--speed="): speed = float(s.get_slice("=", 1))
		if s.begins_with("--out="): out = s.get_slice("=", 1)
	add_child(stage); stage.apply(theme)
	stage.apply_quality({"ssr": true, "ssil": false, "volumetrics": false, "shadow_dist": 170.0})
	add_child(cam); cam.far = 3000.0; cam.fov = 55
	sim = MarbleSim.new(); add_child(sim); sim.profile = prof
	if sim.error_text != "": print("SIM ERROR ", sim.error_text); get_tree().quit(1); return
	var t0 := Time.get_ticks_msec()
	var w := LevelBuilder.build(mode, 7, "medium")
	print("track ", w.track_pos.size(), " prims ", w.prims.size(), " build ms ", Time.get_ticks_msec() - t0)
	var mat := ShaderMaterial.new(); mat.shader = load("res://src/render/%s.gdshader" % ("coin" if mode == 4 else "marble"))
	mat.set_shader_parameter("env_map", stage.sky_texture)
	add_child(vis); vis.build(w, stage)
	print("visual ms ", Time.get_ticks_msec() - t0)
	sim.load_world(w, MeshKit.coin_lods(w.coin_aspect) if mode == 4 else MeshKit.marble_lods(), mat)
	var look := PackedInt32Array()
	for i in n:
		look.append_array([randi() | 0xFF000000, randi() % 6, randi() & 0xFFFF, 0])
	sim.spawn(look)
	if w.house_coins > 0:
		var hl := PackedInt32Array()
		for i in w.house_coins: hl.append_array([-1, 9, randi() & 0xFFFF, 0])
		sim.spawn(hl, 5)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)

func _process(d: float) -> void:
	d *= speed
	t += d
	if t > 5.0 and not started:
		started = true; sim.running = true; sim.time = 0.0
		if mode == 4: LevelBuilder.begin_coin_rain(sim.world)
	var w := sim.world
	if w.is_track():
		var c := w.track_xform(maxf(view_s - 16.0, 0.0))
		if not sim.leaders.is_empty():
			view_s = lerpf(view_s, sim.leaders[0].key, 1.0 - exp(-d * 4.0))
		cam.global_position = cam.global_position.lerp(c * Vector3(5.0, 9.0, 0), 1.0 - exp(-d * 4.0)) if t > 0.1 else c * Vector3(5, 16, 0)
		cam.look_at(w.track_xform(view_s + 4.0).origin + Vector3.UP)
		stage.set_focus(cam.global_position.distance_to(w.track_xform(view_s).origin), 0.6)
	else:
		var v: Array = {1: [Vector3(50, 34, 52), Vector3(0, -2, 0)], 2: [Vector3(0, 52, 128), Vector3(0, 52, 0)], 4: [Vector3(12, 20, 44), Vector3(0, 1, 0)]}[mode]
		cam.global_position = v[0]; cam.look_at(v[1])
		if mode == 1 and started: sim.storm_radius = maxf(46.0 - sim.time * 1.5, 6.0); vis.set_storm(sim.storm_radius); sim.damage_mult = 1.0
	vis.pose(sim.time)
	if view_s > 0.0: pass
	sim.advance(d, cam, get_viewport().get_visible_rect().size.y)
	frames += 1
	gpu_acc += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	for mark: float in marks:
		if t > mark and not shots.has(mark):
			shots[mark] = true
			get_viewport().get_texture().get_image().save_png("%s/spike_m%d_%d_%02d.png" % [out, mode, n, int(mark)])
			print("t=%.1f fps=%d gpu=%.2fms alive=%d lead=%.0f v=%.1f fin=%d lods=%s r=%.3f steps=%d" % [t, Engine.get_frames_per_second(), gpu_acc / frames,
				sim.alive, view_s, sim.ear.count[0], sim.event_count, sim.lod_counts, sim.radius, sim.steps_last_frame])
			if prof: print("   ", sim.profile_ms)
			gpu_acc = 0.0; frames = 0
	if shots.size() == marks.size(): get_tree().quit()
