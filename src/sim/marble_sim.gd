class_name MarbleSim
extends Node3D
## GPU marble physics for up to 262,144 bodies plus the indirect MultiMesh rendering that draws them.
##
## Bodies never travel through the CPU. The host uploads the level and a colour per marble; the GPU
## returns a small stats block, the leading/trailing bodies, and an append-only log of finish and
## elimination events, which is the authoritative record results are built from.

signal events_logged(from_index: int, to_index: int)

const MAX_BODIES := 262144
const GRID_CELLS := 262144               ## keep in step with common.glslinc
const GRID_BLOCKS := 512
const DT := 1.0 / 240.0
const PARAM_FLOATS := 48 * 4
const EVENT_BYTES := 32
const EVENTS_PER_FRAME := 6000            ## spreads huge bursts over a few frames
const STATS_BYTES := 192
const LOD_CAPS: Array[int] = [6144, 40960, 131072, 262144, 131072]
const INST_FLOATS := 20
const NEAR_PICKS := 48
const EAR_PICKS := 64
const EAR_ROW := 1026 + NEAR_PICKS * 2
const WATCH_ROW := EAR_ROW + EAR_PICKS
const WATCH := 16
const PICK_ROWS := WATCH_ROW + WATCH * 2  ## leaders, trailers, spotlight, nearby, single impacts, watched

enum { EV_FINISH = 1, EV_ELIM = 2 }
enum { ST_ACTIVE = 1, ST_HOUSE = 5 }

var world: WorldDef
var rd: RenderingDevice
var ready_ok := false
var error_text := ""

var body_count := 0
var radius := 0.5
var target_radius := 0.5
var time := -1.0                          ## round clock: negative in the lobby, 0 at the gun
var running := false
var paused := false
var time_scale := 1.0
var step_index := 1
var damage_mult := 1.0
var storm_radius := 1.0e6
var shuffle_flash := 0.0
var focus_slot := -1                      ## body the streamer is spotlighting
var focus_valid := false
var focus_pos := Vector3.ZERO
var focus_vel := Vector3.ZERO
var gate_quotas := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
var wave_speed := 90.0
var shadow_range := 90.0
var lod_bias := 1.0

# Latest readback (two or three frames old).
var alive := 0
var ear := EarFrame.new()                 ## what the camera can hear; Sfx takes and clears it every frame
var ear_gate := 4.0                       ## Sfx moves this so only a handful of impacts are reported singly
var rescued := 0                          ## bodies the shader's safety net had to respawn; should stay 0
var gate_counts := PackedInt32Array()
var gate_closed := PackedInt32Array()
var lod_counts := PackedInt32Array()
var leaders: Array[Dictionary] = []       ## {slot, pos, vel, key} best first
var trailers: Array[Dictionary] = []      ## worst first
var nearby: Array[Dictionary] = []        ## bodies close enough to the camera to label
var watch := PackedInt32Array()           ## bodies to report every time, up to WATCH of them: those with a name on screen
var watched := {}                         ## slot -> {pos, vel}, while it is still in play
var tag_mask := 0                         ## thins out who can get a name tag; one less than a power of two
var pack_key := 0.0                       ## ranking key of the middle of the field
var picks_age := 0.0
var event_ints := PackedInt32Array()      ## 8 ints per event, see Event in common.glslinc
var event_count := 0
var steps_last_frame := 0
var max_steps := 8                        ## per frame; below 30 fps the sim slows down instead of exploding
var profile := false
var profile_ms := {}

var _b := {}                              ## name -> buffer RID
var _shader := {}
var _pipe := {}
var _sets := {}                           ## name -> [set for parity 0, set for parity 1]
var _cull_set1 := RID()
var _parity := 0
var _acc := 0.0
var _grid := {}
var _prim_total := 0
var _ear_prev := PackedInt64Array()
var _ear_new := 0
var _events_known := 0                    ## how many events the GPU has logged, per the latest stats
var _events_requested := 0
var _epoch := 0                           ## bumps on reset so stale readbacks are ignored
var _mm: Array[RID] = []
var _inst: Array[RID] = []
var _meshes: Array[Mesh] = []
var _pending_spawns: Array[Array] = []
var _pick_counts := Vector3i.ZERO
var _material: Material

## Sound gathered since Sfx last looked. Arrays are near, mid, far.
class EarFrame:
	var knock := PackedFloat64Array([0, 0, 0])
	var right := PackedFloat64Array([0, 0, 0])
	var count := PackedFloat64Array([0, 0, 0])
	var roll := PackedFloat64Array([0, 0, 0])
	var frames := 0
	var reported := 0
	var impacts: Array[Dictionary] = []   ## {pos, speed, kind: 0 marble, 1 scenery, 2 bumper}

	func clear() -> void:
		for a: PackedFloat64Array in [knock, right, count, roll]:
			a.fill(0.0)
		frames = 0
		reported = 0
		impacts.clear()

func _ready() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		error_text = "Mega Balls needs a graphics card with Vulkan or DirectX 12 support."
		return
	RenderingServer.call_on_render_thread(_init_gpu)

func _init_gpu() -> void:
	for n: String in ["clear", "spawn", "prims", "integrate", "sort", "solve", "rank", "cull"]:
		var f: RDShaderFile = load("res://src/sim/shaders/%s.glsl" % n)
		var spirv := f.get_spirv()
		if spirv.compile_error_compute != "":
			error_text = "%s.glsl: %s" % [n, spirv.compile_error_compute]
			push_error(error_text)
			return
		_shader[n] = rd.shader_create_from_spirv(spirv, n)
		_pipe[n] = rd.compute_pipeline_create(_shader[n])
	var v4 := MAX_BODIES * 16
	for side: String in ["a", "b"]:
		for k: String in ["p", "v", "q", "w", "s"]:
			_b[k + side] = _zero_buffer(v4)
	_b.params = _zero_buffer(PARAM_FLOATS * 4)
	_b.cell_start = _zero_buffer((GRID_CELLS + 1) * 4)
	_b.body_cell = _zero_buffer(MAX_BODIES * 8)
	_b.sort_p = _zero_buffer(v4)
	_b.sort_v = _zero_buffer(v4)
	_b.sort_w = _zero_buffer(v4)
	_b.blocks = _zero_buffer(GRID_BLOCKS * 4)
	_b.look = _zero_buffer(v4)
	_b.stats = _zero_buffer(STATS_BYTES)
	_b.events = _zero_buffer(MAX_BODIES * EVENT_BYTES)
	_b.hist = _zero_buffer(2048 * 4)
	_b.picks = _zero_buffer(PICK_ROWS * 16)
	_b.kills = _zero_buffer(MAX_BODIES * 4)
	ready_ok = true

func _zero_buffer(bytes: int) -> RID:
	var r := rd.storage_buffer_create(bytes)
	rd.buffer_clear(r, 0, bytes)
	return r

# --- level and body management ---------------------------------------------------------------------

func load_world(def: WorldDef, meshes: Array[Mesh], material: Material) -> void:
	world = def
	_meshes = meshes
	_material = material
	_grid = def.build_grid()
	_prim_total = def.prims.size()
	RenderingServer.call_on_render_thread(_upload_world)
	_create_instances()
	reset()

func _replace(key: String, data: PackedByteArray) -> void:
	if _b.has(key):
		rd.free_rid(_b[key])
	_b[key] = rd.storage_buffer_create(maxi(data.size(), 16), data if data.size() >= 16 else _pad(data))

func _pad(data: PackedByteArray) -> PackedByteArray:
	var d := data.duplicate()
	d.resize(16)
	return d

func _upload_world() -> void:
	_replace("prims", world.pack_prims().to_byte_array())
	var ps := PackedByteArray()
	ps.resize(maxi(_prim_total, 1) * 64)
	_replace("prim_state", ps)
	_replace("cells", (_grid.cells as PackedInt32Array).to_byte_array())
	_replace("cell_idx", (_grid.indices as PackedInt32Array).to_byte_array())
	_replace("track", world.pack_track().to_byte_array())
	_build_sets()

## Re-send obstacles after changing their motion. The set of obstacles itself must stay the same.
func update_prims() -> void:
	var bytes := world.pack_prims().to_byte_array()
	RenderingServer.call_on_render_thread(func() -> void:
		rd.buffer_update(_b.prims, 0, bytes.size(), bytes))

func _build_sets() -> void:
	# Freeing a buffer also frees the uniform sets that referenced it, so they are always rebuilt together.
	for n: String in _pipe:
		_sets[n] = []
		for parity in 2:
			var i := "a" if parity == 0 else "b"
			var o := "b" if parity == 0 else "a"
			var order := [_b.params, _b["p" + i], _b["v" + i], _b["q" + i], _b["w" + i], _b["s" + i],
				_b["p" + o], _b["v" + o], _b["q" + o], _b["w" + o], _b["s" + o],
				_b.cell_start, _b.body_cell, _b.prims, _b.prim_state, _b.cells, _b.cell_idx, _b.track,
				_b.look, _b.stats, _b.events, _b.hist, _b.picks, _b.kills,
				_b.sort_p, _b.sort_v, _b.sort_w, _b.blocks]
			var us: Array[RDUniform] = []
			for k in order.size():
				us.append(_storage_uniform(k, order[k]))
			_sets[n].append(rd.uniform_set_create(us, _shader[n], 0))

func _storage_uniform(binding: int, buf: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = binding
	u.add_id(buf)
	return u

func _create_instances() -> void:
	_free_instances()
	var us: Array[RDUniform] = []
	var big := AABB(Vector3.ONE * -20000.0, Vector3.ONE * 40000.0)
	for k in LOD_CAPS.size():
		var mm := RenderingServer.multimesh_create()
		RenderingServer.multimesh_allocate_data(mm, LOD_CAPS[k], RenderingServer.MULTIMESH_TRANSFORM_3D, true, true, true)
		RenderingServer.multimesh_set_mesh(mm, _meshes[k].get_rid())
		RenderingServer.multimesh_set_custom_aabb(mm, big)
		var inst := RenderingServer.instance_create2(mm, get_world_3d().scenario)
		RenderingServer.instance_geometry_set_material_override(inst, _material.get_rid())
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst,
			RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY if k == 4 else RenderingServer.SHADOW_CASTING_SETTING_OFF)
		RenderingServer.instance_set_custom_aabb(inst, big)
		_mm.append(mm)
		_inst.append(inst)
	RenderingServer.call_on_render_thread(func() -> void:
		for k in LOD_CAPS.size():
			us.append(_storage_uniform(k, RenderingServer.multimesh_get_buffer_rd_rid(_mm[k])))
		for k in LOD_CAPS.size():
			us.append(_storage_uniform(5 + k, RenderingServer.multimesh_get_command_buffer_rd_rid(_mm[k])))
		_cull_set1 = rd.uniform_set_create(us, _shader.cull, 1))

func _free_instances() -> void:
	for i in _inst:
		RenderingServer.free_rid(i)
	for m in _mm:
		RenderingServer.free_rid(m)
	_inst.clear()
	_mm.clear()

func set_marbles_visible(v: bool) -> void:
	for i in _inst:
		RenderingServer.instance_set_visible(i, v)

## Remove every body and forget all events. The level stays loaded.
func reset() -> void:
	_epoch += 1
	body_count = 0
	time = -1.0
	running = false
	step_index = 1
	damage_mult = 1.0
	storm_radius = 1.0e6
	shuffle_flash = 0.0
	focus_slot = -1
	focus_valid = false
	alive = 0
	leaders.clear()
	trailers.clear()
	nearby.clear()
	pack_key = 0.0
	event_ints.clear()
	event_count = 0
	_events_known = 0
	_events_requested = 0
	_ear_prev.clear()
	_ear_new = 0
	ear.clear()
	_pending_spawns.clear()
	target_radius = world.radius_for(1)
	radius = target_radius
	RenderingServer.call_on_render_thread(func() -> void:
		for k: String in ["sa", "sb", "kills", "stats"]:
			var bytes := MAX_BODIES * 16 if k.begins_with("s") and k != "stats" else (STATS_BYTES if k == "stats" else MAX_BODIES * 4)
			rd.buffer_clear(_b[k], 0, bytes))

## Append bodies. `look` holds 4 ints per body: rgba8 colour, pattern, seed, spare.
func spawn(look: PackedInt32Array, state := ST_ACTIVE) -> void:
	@warning_ignore("integer_division")
	var n := look.size() / 4
	n = mini(n, MAX_BODIES - body_count)
	if n <= 0:
		return
	var from := body_count
	body_count += n
	_pending_spawns.append([from, body_count, state])
	write_look(from, look.slice(0, n * 4))

func write_look(first_slot: int, look: PackedInt32Array) -> void:
	var bytes := look.to_byte_array()
	RenderingServer.call_on_render_thread(func() -> void:
		rd.buffer_update(_b.look, first_slot * 16, bytes.size(), bytes))

# --- per frame --------------------------------------------------------------------------------------

## Advance the simulation and prepare this frame's draw data. Call once per frame.
func advance(delta: float, cam: Camera3D, viewport_h: float) -> void:
	if not ready_ok or world == null:
		return
	target_radius = world.radius_for(body_count)
	# Shrinking lags a little so it looks smooth, but never so much that a rush of players no longer fits.
	radius = minf(lerpf(radius, target_radius, 1.0 - exp(-delta * 3.0)), target_radius * 1.1)
	shuffle_flash = maxf(shuffle_flash - delta * 1.8, 0.0)
	picks_age += delta
	var steps := 0
	if not paused:
		_acc += minf(delta, 0.5) * time_scale
		steps = mini(int(_acc / DT), max_steps)
		_acc -= steps * DT
		if steps == max_steps:
			_acc = fmod(_acc, DT)
	steps_last_frame = steps
	var params := _write_params(cam, viewport_h).to_byte_array()
	var spawns := _pending_spawns.duplicate()
	_pending_spawns.clear()
	RenderingServer.call_on_render_thread(_gpu_frame.bind(params, spawns, steps, _acc))

func _gpu_frame(params: PackedByteArray, spawns: Array, steps: int, extrapolate: float) -> void:
	if profile:
		_read_profile()
	rd.buffer_update(_b.params, 0, params.size(), params)
	var cl := rd.compute_list_begin()
	for s: Array in spawns:
		_dispatch(cl, "spawn", _groups(s[1] - s[0]), [s[0], s[1], s[2]])
	for i in steps:
		cl = _mark(cl, "clear")
		_dispatch(cl, "clear", GRID_CELLS / 256 + 1, [0])
		_dispatch(cl, "prims", _groups(maxi(_prim_total, 1)))
		cl = _mark(cl, "integrate")
		_dispatch(cl, "integrate", _groups(body_count))
		cl = _mark(cl, "sort")
		_dispatch(cl, "sort", GRID_BLOCKS / 64, [0])
		_dispatch(cl, "sort", 1, [1])
		_dispatch(cl, "sort", GRID_BLOCKS / 64, [2])
		_dispatch(cl, "sort", _groups(body_count), [3])
		cl = _mark(cl, "solve")
		_dispatch(cl, "solve", _groups(body_count), [1 if i == steps - 1 else 0], float(steps))
		_parity = 1 - _parity
		step_index += 1
		if running:
			time += DT
	cl = _mark(cl, "rank")
	_dispatch(cl, "clear", 8, [1])
	_dispatch(cl, "rank", _groups(body_count), [0])
	_dispatch(cl, "rank", 1, [1])
	_dispatch(cl, "rank", _groups(body_count), [2])
	cl = _mark(cl, "cull")
	_dispatch(cl, "cull", _groups(body_count), [0], extrapolate)
	_dispatch(cl, "cull", 1, [1])
	cl = _mark(cl, "end")
	rd.compute_list_end()
	var ep := _epoch
	rd.buffer_get_data_async(_b.stats, _on_stats.bind(ep), 0, STATS_BYTES)
	rd.buffer_get_data_async(_b.picks, _on_picks.bind(ep), 0, PICK_ROWS * 16)
	# Requested here and not from _on_stats: a readback started inside another readback's callback returns zeros.
	if _events_known > _events_requested:
		var from := _events_requested
		var n := mini(_events_known - from, EVENTS_PER_FRAME)
		_events_requested += n
		rd.buffer_get_data_async(_b.events, _on_events.bind(ep, from), from * EVENT_BYTES, n * EVENT_BYTES)

## Developer profiling: per-pass GPU milliseconds, averaged, in `profile_ms`.
func _mark(cl: int, label: String) -> int:
	if not profile:
		return cl
	rd.compute_list_end()
	rd.capture_timestamp("mb_" + label)
	return rd.compute_list_begin()

func _read_profile() -> void:
	var prev_t := 0
	var prev := ""
	var sums := {}
	for i in rd.get_captured_timestamps_count():
		var nm := rd.get_captured_timestamp_name(i)
		var t := rd.get_captured_timestamp_gpu_time(i)
		if prev.begins_with("mb_") and prev != "mb_end":
			sums[prev] = sums.get(prev, 0.0) + (t - prev_t) / 1.0e6
		prev = nm
		prev_t = t
	for k: String in sums:
		profile_ms[k] = lerpf(profile_ms.get(k, sums[k]), sums[k], 0.1)

func _groups(n: int) -> int:
	return maxi(ceili(n / 64.0), 1)

func _dispatch(cl: int, pass_name: String, groups: int, args: Array = [], farg := 0.0) -> void:
	var pc := PackedByteArray()
	pc.resize(32)
	pc.encode_u32(0, step_index)
	pc.encode_float(4, time)
	pc.encode_float(8, DT)
	for k in args.size():
		pc.encode_u32(12 + k * 4, args[k])
	pc.encode_float(28, farg)
	rd.compute_list_bind_compute_pipeline(cl, _pipe[pass_name])
	rd.compute_list_bind_uniform_set(cl, _sets[pass_name][_parity], 0)
	if pass_name == "cull":
		rd.compute_list_bind_uniform_set(cl, _cull_set1, 1)
	rd.compute_list_set_push_constant(cl, pc, 32)
	rd.compute_list_dispatch(cl, groups, 1, 1)
	rd.compute_list_add_barrier(cl)

## Mirrors the U[] names in common.glslinc.
func _write_params(cam: Camera3D, viewport_h: float) -> PackedFloat32Array:
	var w := world
	var f := PackedFloat32Array()
	var lo := w.bounds.position
	var hi := w.bounds.end
	var g: Vector3 = _grid.origin
	var gd: Vector3i = _grid.dims
	var q := w.spawn_basis.get_rotation_quaternion()
	f.append_array([w.gravity.x, w.gravity.y, w.gravity.z, radius])
	f.append_array([lo.x, lo.y, lo.z, radius * w.coin_aspect])
	f.append_array([hi.x, hi.y, hi.z, float(w.mode)])
	f.append_array([float(body_count), w.restitution, w.friction, w.roll_drag])
	f.append_array([float(w.track_pos.size()), w.finish_s, w.end_s, w.air_drag])
	f.append_array([g.x, g.y, g.z, _grid.cell])
	f.append_array([float(gd.x), float(gd.y), float(gd.z), float(_prim_total)])
	f.append_array([w.arena_radius, w.arena_y, storm_radius, w.arena_curve])
	f.append_array([damage_mult, w.brawl_accel, w.kill_y, 1.0 if running else 0.0])
	f.append_array([w.spawn_center.x, w.spawn_center.y, w.spawn_center.z, w.bed_front])
	f.append_array([w.spawn_half.x, w.spawn_half.y, w.spawn_half.z, float(w.gates.size())])
	f.append_array([q.x, q.y, q.z, q.w])
	for k in 8:
		f.append(w.gates[k] if k < w.gates.size() else 1.0e9)
	for k in 8:
		f.append(gate_quotas[k])
	f.append_array([w.key_min, w.key_max, w.slot_y, float(w.slot_scores.size())])
	f.append_array([float(w.seed_value & 0xFFFFF), w.max_speed, shuffle_flash, wave_speed])
	f.resize(20 * 4)
	var proj := viewport_h * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var cp := cam.global_position
	f.append_array([cp.x, cp.y, cp.z, proj])
	for pl: Plane in cam.get_frustum():
		f.append_array([pl.normal.x, pl.normal.y, pl.normal.z, -pl.d])
	f.append_array([shadow_range, lod_bias, float(focus_slot), float(tag_mask)])
	var side := cam.global_basis.x
	f.append_array([side.x, side.y, side.z, ear_gate])
	for k in WATCH:
		f.append(float(watch[k]) if k < watch.size() else -1.0)
	f.resize(PARAM_FLOATS)
	return f

# --- readback ---------------------------------------------------------------------------------------

func _on_stats(data: PackedByteArray, ep: int) -> void:
	if ep != _epoch or data.size() < STATS_BYTES:
		return
	var d := data.to_int32_array()
	var total: int = mini(d[0], MAX_BODIES)
	alive = d[1]
	gate_counts = d.slice(4, 12)
	gate_closed = d.slice(12, 20)
	_pick_counts = Vector3i(mini(d[20], 256), mini(d[21], 256), mini(d[30], NEAR_PICKS))   # the matching picks arrive right after this
	lod_counts = d.slice(24, 29)
	if d[30] > NEAR_PICKS:                # too many to report them all, so which ones arrived is chance: thin out and wait
		_pick_counts.z = 0
	var close_by := float(d[30]) * (d[2] + 1)   # d[2] is the mask this count was made with, a few frames ago
	tag_mask = d[2]
	while close_by / (tag_mask + 1) > NEAR_PICKS * 0.8:
		tag_mask = tag_mask * 2 + 1
	while tag_mask > 0 and close_by / ((tag_mask >> 1) + 1) < NEAR_PICKS * 0.4:
		tag_mask >>= 1
	rescued = d[29]
	pack_key = lerpf(world.key_min, world.key_max, (d[31] + 0.5) / 2048.0)
	_events_known = maxi(_events_known, total)
	_hear(d.slice(32, 45))

## Turn the shader's running totals into what was added since the last readback.
func _hear(now: PackedInt32Array) -> void:
	if _ear_prev.size() != now.size():
		_ear_prev.resize(now.size())
		_ear_prev.fill(0)
	var add := PackedInt64Array()
	for k in now.size():
		add.append((now[k] - _ear_prev[k]) & 0xFFFFFFFF)
		_ear_prev[k] = now[k]
	for b in 3:
		ear.knock[b] += add[b] / 64.0
		ear.right[b] += add[3 + b] / 64.0
		ear.count[b] += add[6 + b]
		ear.roll[b] += add[9 + b] / 4.0
	ear.frames += 1
	_ear_new = add[12]

func _on_events(data: PackedByteArray, ep: int, from: int) -> void:
	if ep != _epoch:
		return
	assert(event_ints.size() == from * 8, "event batches arrived out of order")
	event_ints.append_array(data.to_int32_array())
	@warning_ignore("integer_division")
	event_count = event_ints.size() / 8
	events_logged.emit(from, event_count)

func _on_picks(data: PackedByteArray, ep: int) -> void:
	if ep != _epoch:
		return
	var f := data.to_float32_array()
	leaders = _parse_picks(f, 0, _pick_counts.x, true)
	trailers = _parse_picks(f, 2048, _pick_counts.y, false)
	watched.clear()
	for k in WATCH:
		var o := (WATCH_ROW + k * 2) * 4
		if f[o + 3] >= 0.0 and int(f[o + 7]) in [ST_ACTIVE, 2]:
			watched[int(f[o + 3])] = {"pos": Vector3(f[o], f[o + 1], f[o + 2]), "vel": Vector3(f[o + 4], f[o + 5], f[o + 6])}
	nearby.clear()
	for k in _pick_counts.z:
		var o := (1026 + k * 2) * 4
		nearby.append({"slot": int(f[o + 3]), "pos": Vector3(f[o], f[o + 1], f[o + 2]), "vel": Vector3(f[o + 4], f[o + 5], f[o + 6])})
	var last := _ear_prev[12] if _ear_prev.size() > 12 else 0
	ear.reported += _ear_new
	for k in mini(_ear_new, EAR_PICKS):
		var o := (EAR_ROW + posmod(last - 1 - k, EAR_PICKS)) * 4
		var kind := int(f[o + 3] / 100.0)
		ear.impacts.append({"pos": Vector3(f[o], f[o + 1], f[o + 2]), "speed": f[o + 3] - kind * 100.0, "kind": kind})
	_ear_new = 0
	picks_age = 0.0
	focus_valid = focus_slot >= 0 and int(f[4099]) in [ST_ACTIVE, 2, 3]
	if focus_valid:
		focus_pos = Vector3(f[4096], f[4097], f[4098])
		focus_vel = Vector3(f[4100], f[4101], f[4102])

func _parse_picks(f: PackedFloat32Array, base: int, n: int, best_first: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var order: Array[Vector2] = []
	for k in n:
		var key := f[base + k * 8 + 7]
		order.append(Vector2(-key if best_first else key, k))
	order.sort()
	for k in mini(n, 64):
		var o := base + int(order[k].y) * 8
		out.append({"slot": int(f[o + 3]), "pos": Vector3(f[o], f[o + 1], f[o + 2]),
			"vel": Vector3(f[o + 4], f[o + 5], f[o + 6]), "key": f[o + 7]})
	return out

## Blocking read of every body's ranking key and state; only used once, when a round ends.
func read_final_state() -> Dictionary:
	var i := "a" if _parity == 0 else "b"
	return {"pos": rd.buffer_get_data(_b["p" + i], 0, maxi(body_count, 1) * 16).to_float32_array(),
		"vel": rd.buffer_get_data(_b["v" + i], 0, maxi(body_count, 1) * 16).to_float32_array(),
		"state": rd.buffer_get_data(_b["s" + i], 0, maxi(body_count, 1) * 16).to_int32_array(),
		"kills": rd.buffer_get_data(_b.kills, 0, maxi(body_count, 1) * 4).to_int32_array(),
		"events": rd.buffer_get_data(_b.events, 0, maxi(read_event_total(), 1) * EVENT_BYTES).to_int32_array()}

func read_event_total() -> int:
	return mini(rd.buffer_get_data(_b.stats, 0, 4).decode_u32(0), MAX_BODIES)

func _exit_tree() -> void:
	_free_instances()
	if rd == null:
		return
	RenderingServer.call_on_render_thread(func() -> void:
		for k: String in _b:
			rd.free_rid(_b[k])
		for k: String in _shader:
			rd.free_rid(_shader[k]))
