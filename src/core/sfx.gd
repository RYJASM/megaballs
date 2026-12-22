extends Node
## The mix. Marbles are heard from the camera: a few single impacts are placed in 3D where they happened, and
## everything else blends into crowd layers at three distances whose level follows the energy the physics
## reports. Layers swell and fade over a second or so, and a din that goes on for a while sinks back, the way
## ears tune it out, so changes stay audible and nobody has to talk over it.

enum { NEAR, MID, FAR }
const SOUND_SPEED := 343.0
const BANKS := {"knock": 6, "thud": 5, "peg": 5, "coin": 5, "bumper": 0}
## name: [file, band, level in dB when that band is busy, what drives it, energy per second that counts as busy]
const LAYERS := {
	"pour_near": [NEAR, -8.5, "knock", 3000.0], "pour_mid": [MID, -10.5, "knock", 5000.0], "pour_far": [FAR, -9.5, "knock", 1500.0],
	"roll_near": [NEAR, -11.0, "roll", 60000.0], "roll_far": [MID, -13.0, "roll", 90000.0],
	"coins_near": [NEAR, -10.0, "knock", 6000.0], "coins_mid": [MID, -9.5, "knock", 30000.0],
}
const QUIET := -60.0
const RISE := 0.30                         ## seconds for a layer to swell
const FALL := 1.1                          ## and to fade
const TUNE_OUT := 9.0                      ## dB a constant din sinks by...
const TUNE_OUT_TIME := 8.0                 ## ...after about this many seconds

var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _balls: Array[AudioStreamPlayer3D] = []
var _loops := {}
var _state := {}                           ## layer -> {db, tired, phase}
var _beds := {}
var _bed := ""
var _next := 0
var _next_ball := 0
var _last := {}
var _due: Array[Dictionary] = []           ## impacts whose sound is still on its way to the camera
var _tokens := 3.0
var _gap := 0.0
var _peak := 0.0
var _rate := 0.0
var _now := 0.0
var _usual := 0.0
var _duck := 0.0
var _duck_left := 0.0
var _pan := [0.0, 0.0]
var _panners: Array[AudioEffectPanner] = []
var _t := 0.0
var played := 0                            ## single impacts played, for the tests

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# A bus can only feed one created before it.
	_bus("Sfx", "Master")
	_bus("Marbles", "Master")
	_bus("Atmosphere", "Master")
	_bus("Near", "Marbles", [_room(0.35, 0.75, 0.10)])
	_bus("Mid", "Marbles", [_dull(4200.0), _room(0.62, 0.85, 0.24)])
	_bus("Far", "Marbles", [_dull(1300.0), _room(0.86, 0.92, 0.45)])
	for n: String in ["Near", "Mid"]:
		_panners.append(AudioEffectPanner.new())
		_bus(n + "Crowd", n, [_panners[-1]])
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -1.0
	AudioServer.add_bus_effect(0, lim)
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx"
		add_child(p)
		_voices.append(p)
	for i in 14:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = 9.0
		p.max_db = 0.0
		p.panning_strength = 1.7
		add_child(p)
		_balls.append(p)
	for n: String in LAYERS:
		_loops[n] = _looping(n, ["NearCrowd", "MidCrowd", "Far"][LAYERS[n][0]])
		_state[n] = {"db": QUIET, "tired": QUIET, "phase": randf() * TAU}
	apply_volumes()
	Settings.changed.connect(func(k: String) -> void:
		if k.begins_with("vol_"): apply_volumes())

func _bus(n: String, into: String, effects: Array[AudioEffect] = []) -> void:
	var i := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(i, n)
	AudioServer.set_bus_send(i, into)
	for e in effects:
		AudioServer.add_bus_effect(i, e)

func _room(size: float, damping: float, wet: float) -> AudioEffectReverb:
	var r := AudioEffectReverb.new()
	r.room_size = size
	r.damping = damping
	r.wet = wet
	r.dry = 1.0 - wet * 0.5
	r.hipass = 0.12
	r.predelay_msec = 20.0 + size * 40.0
	r.predelay_feedback = 0.1
	return r

func _dull(hz: float) -> AudioEffectLowPassFilter:
	var f := AudioEffectLowPassFilter.new()
	f.cutoff_hz = hz
	f.resonance = 0.3
	return f

func _looping(n: String, bus: String) -> AudioStreamPlayer:
	var s := _stream(n) as AudioStreamWAV
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = int(round(s.get_length() * s.mix_rate))
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	return p

func apply_volumes() -> void:
	for pair: Array in [["Master", "vol_master"], ["Sfx", "vol_sfx"], ["Marbles", "vol_ambience"], ["Atmosphere", "vol_atmosphere"]]:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(pair[0]), linear_to_db(maxf(Settings.value(pair[1]), 0.0001)))

func _stream(n: String) -> AudioStream:
	if not _streams.has(n):
		_streams[n] = load("res://assets/sfx/%s.wav" % n)
	return _streams[n]

## Sounds of the show itself: countdown, winners, buttons. `duck` holds the marbles back for that many seconds.
func play(n: String, db := 0.0, pitch := 1.0, min_gap := 0.03, duck := 0.0) -> void:
	if _too_soon(n, min_gap):
		return
	_duck_left = maxf(_duck_left, duck)
	var v := _voices[_next]
	_next = (_next + 1) % _voices.size()
	v.stream = _stream(n)
	v.volume_db = db
	v.pitch_scale = pitch
	v.play()

func play_at(n: String, pos: Vector3, db := 0.0, pitch := 1.0, min_gap := 0.03) -> void:
	if not _too_soon(n, min_gap):
		_send(_stream(n), pos, db, pitch, 2500.0)

func _too_soon(n: String, gap: float) -> bool:
	if _t - float(_last.get(n, -10.0)) < gap:
		return true
	_last[n] = _t
	return false

## Queue a sound at a place; it is heard once it has travelled to the camera.
func _send(s: AudioStream, pos: Vector3, db: float, pitch: float, cutoff: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _due.size() > 24:
		return
	var d := cam.global_position.distance_to(pos)
	_due.append({"s": s, "pos": pos, "db": db, "pitch": pitch, "cut": cutoff, "d": d, "at": _t + minf(d / SOUND_SPEED, 0.6)})

func _deliver() -> void:
	for k in range(_due.size() - 1, -1, -1):
		var e := _due[k]
		if e.at > _t:
			continue
		_due.remove_at(k)
		var p := _balls[_next_ball]
		_next_ball = (_next_ball + 1) % _balls.size()
		p.stream = e.s
		p.global_position = e.pos
		p.volume_db = e.db
		p.pitch_scale = e.pitch
		p.attenuation_filter_cutoff_hz = maxf(e.cut / (1.0 + e.d / 22.0), 260.0)      # distance takes the edge off first
		p.attenuation_filter_db = -26.0
		p.bus = "Near" if e.d < 16.0 else ("Mid" if e.d < 55.0 else "Far")
		p.play()

func _process(delta: float) -> void:
	_t += delta
	_duck_left = maxf(_duck_left - delta, 0.0)
	_duck = lerpf(_duck, -7.0 if _duck_left > 0.0 else 0.0, 1.0 - exp(-delta * (6.0 if _duck_left > 0.0 else 1.4)))
	_deliver()
	for n: String in _beds:
		var b: AudioStreamPlayer = _beds[n]
		b.volume_db = move_toward(b.volume_db, -80.0 if n != _bed else _bed_db(), delta * (16.0 if n != _bed else 14.0))
		if b.volume_db <= -79.0 and n != _bed and b.playing:
			b.stop()

## The room or weather of the scene, always there and always quiet.
func atmosphere(theme: String) -> void:
	var n := "bed_" + theme
	if n == _bed:
		return
	if not _beds.has(n):
		_beds[n] = _looping(n, "Atmosphere")
	_bed = n
	var b: AudioStreamPlayer = _beds[n]
	if not b.playing:
		b.volume_db = -46.0
		b.play(randf() * b.stream.get_length())

## How far the scene is being held back for a big moment, in dB. The music follows some of it.
func duck_db() -> float:
	return _duck

func _bed_db() -> float:
	return -7.5 + _duck * 0.3

## Called every frame. `level` trims everything, for the menu and the lobby.
func marbles(sim: MarbleSim, level: float, delta: float) -> void:
	var ear := sim.ear
	var coins := sim.world.mode == WorldDef.Mode.COINS
	var per := 1.0 / maxf(delta, 0.001)
	if sim.world.mode == WorldDef.Mode.DEATHMATCH:
		level += 4.0                                                  # the arena is mostly watched from the stands
	var slow := lerpf(0.8, 1.0, clampf(sim.time_scale, 0.0, 1.0))      # the finish in slow motion sounds slowed down
	var size := clampf(pow(0.45 / maxf(sim.radius, 0.05), 0.3), 0.84, 1.32)   # small marbles speak a little higher
	for n: String in LAYERS:
		var l: Array = LAYERS[n]
		var band: int = l[0]
		var wrong := n.begins_with("coins") != coins and n in ["pour_near", "pour_mid", "coins_near", "coins_mid"]
		var energy: float = ear.knock[band]
		if l[2] == "roll":
			energy = (ear.roll[band] + (0.6 * ear.roll[FAR] if band == MID else 0.0)) * (0.05 if coins else 1.0)   # coins slide, they hardly roll
		energy *= 0.0 if wrong else per
		_layer(n, energy, float(l[3]), l[1] + level, slow * size, delta)
	for b in 2:
		var side: float = clampf((2.0 * ear.right[b] / ear.knock[b] - 1.0) * 1.2, -1.0, 1.0) if ear.knock[b] > 0.5 else 0.0
		_pan[b] = lerpf(_pan[b], side * (0.55 if b == NEAR else 0.4), 1.0 - exp(-delta * 1.6))
		_panners[b].pan = _pan[b]
	_singles(sim, coins, level, slow * size, delta)
	ear.clear()

func _layer(n: String, energy: float, busy: float, full: float, pitch: float, delta: float) -> void:
	var s: Dictionary = _state[n]
	var p: AudioStreamPlayer = _loops[n]
	# Energy arrives in bursts, so average it before turning it into a level.
	s.e = lerpf(s.get("e", 0.0), energy, 1.0 - exp(-delta * 5.0))
	# Half the real dynamics: a huge field is louder than a small one, but never ten times louder. A thin scatter
	# of knocks is left to the single impacts.
	var want := clampf(full + 5.5 * log(maxf(s.e, 1e-3) / busy) / log(10.0), QUIET, full + 5.0)
	if s.e < busy * 0.03:
		want = lerpf(QUIET, want, clampf(s.e / (busy * 0.03), 0.0, 1.0))
	s.db += (want - s.db) * (1.0 - exp(-delta / (RISE if want > s.db else FALL)))
	s.tired += (s.db - s.tired) * (1.0 - exp(-delta / (TUNE_OUT_TIME if s.db > s.tired else 2.5)))
	s.phase += delta * 0.21
	var breath: float = 2.3 * sin(s.phase) + 1.5 * sin(s.phase * 2.37 + 1.0)
	var out: float = s.db - clampf((s.tired - full + 11.0) * 0.55, 0.0, TUNE_OUT) + breath + _duck
	var on := out > -55.0
	if on and not p.playing:
		p.play(randf() * p.stream.get_length())
	elif not on and p.playing:
		p.stop()
	p.volume_db = out
	p.pitch_scale = lerpf(p.pitch_scale, pitch * (1.0 + 0.02 * sin(s.phase * 1.7)), 1.0 - exp(-delta * 4.0))

## Pick the impacts worth hearing on their own: the loudest from here, a few a second, never a machine gun.
func _singles(sim: MarbleSim, coins: bool, level: float, pitch: float, delta: float) -> void:
	_rate = lerpf(_rate, sim.ear.reported / maxf(delta, 0.001), 1.0 - exp(-delta * 4.0))
	sim.ear_gate = clampf(sim.ear_gate * exp(delta * clampf(log(maxf(_rate, 1.0) / 70.0), -1.5, 3.0) * 2.0), 0.02, 200.0)
	# New commotion brings a burst of single knocks. A steady din is left to the crowd layers, and when only a few
	# marbles are left every touch counts.
	var loud := 0.0
	for b in 3:
		loud += sim.ear.knock[b] / maxf(delta, 0.001)
	_now = lerpf(_now, loud, 1.0 - exp(-delta * 5.0))
	_usual = lerpf(_usual, loud, 1.0 - exp(-delta * 0.22))
	var fresh := clampf(log(maxf(_now, 1.0) / maxf(_usual, 1.0)) / log(4.0), 0.0, 1.0)
	var sparse := 1.0 - smoothstep(6.0, 40.0, _rate)
	var lively := maxf(fresh, sparse)
	_tokens = minf(_tokens + delta * (1.1 + 6.0 * lively), 1.5 + 4.0 * lively)
	_gap -= delta
	_peak *= exp(-delta * 0.8)
	if _gap > 0.0 or _tokens < 1.0 or sim.ear.impacts.is_empty():
		return
	var ear_at := get_viewport().get_camera_3d().global_position
	var best := {}
	var top := maxf(_peak * 0.08, 0.04)         # masked by something much louder a moment ago
	for h in sim.ear.impacts:
		var e: float = h.speed * h.speed * 49.0 / (49.0 + ear_at.distance_squared_to(h.pos))
		if e > top:
			top = e
			best = h
	if best.is_empty():
		return
	_peak = maxf(_peak, top)
	_tokens -= 1.0
	_gap = 0.04 - log(maxf(randf(), 0.01)) * lerpf(0.30, 0.07, lively)    # irregular, like the real thing
	played += 1
	var bank := "knock"
	if coins: bank = "coin"
	elif best.kind == 2: bank = "bumper"
	elif best.kind == 1: bank = "peg" if sim.world.mode == WorldDef.Mode.PLINKO else "thud"
	var force := clampf((best.speed - 1.2) / 13.0, 0.0, 1.0)
	var file := bank if BANKS[bank] == 0 else bank + str(randi() % int(BANKS[bank]))
	# A harder hit is brighter as well as louder.
	_send(_stream(file), best.pos, lerpf(-9.0, 4.0, sqrt(force)) + randf_range(-2.0, 1.0) + level + _duck, pitch * randf_range(0.93, 1.07), lerpf(1300.0, 4800.0, force))
