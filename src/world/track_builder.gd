class_name TrackBuilder
extends RefCounted
## Procedural downhill marble run for Race and Knockout. The heading always averages back to
## "forwards", and helices drop further per turn than the walls are tall, so a track never crosses itself.

const START_LEN := 48
const GATE_S := 46.0

var w: WorldDef
var rng := RandomNumberGenerator.new()

# Per-metre design values, smoothed before being integrated into a centreline.
var _yaw := PackedFloat32Array()
var _slope := PackedFloat32Array()
var _hw := PackedFloat32Array()
var _rc := PackedFloat32Array()
var _wall := PackedFloat32Array()
var _todo: Array[Callable] = []           ## obstacle placement, run once the centreline exists

static func build(seed_value: int, target_len: float, knockout_gates := 0) -> WorldDef:
	var b := TrackBuilder.new()
	b.rng.seed = seed_value
	b.w = WorldDef.new()
	b.w.seed_value = seed_value
	b.w.mode = WorldDef.Mode.KNOCKOUT if knockout_gates > 0 else WorldDef.Mode.RACE
	b._generate(target_len, knockout_gates)
	return b.w

func _generate(target_len: float, knockout_gates: int) -> void:
	_run("Start", START_LEN, 0.0, 0.13, 14.0, 5.0, 6.5)
	for k in 4:                               # narrows gently, or a big field is thrown up over the walls
		_run("Launch", 13, 0.0, 0.17, lerpf(12.9, 8.5, k / 3.0), lerpf(4.6, 3.0, k / 3.0), lerpf(5.6, 2.8, k / 3.0))
	var pool: Array[Callable] = [_pegs, _spinners, _hammers, _bumpers, _sliders, _funnel, _rollers, _splitters]
	var scenic: Array[Callable] = [_s_curve, _helix, _drop]
	var bag: Array[Callable] = []
	var last_scenic := -1
	while _yaw.size() < target_len:
		if bag.is_empty():
			bag = pool.duplicate()
			for i in range(bag.size() - 1, 0, -1):   # seeded shuffle, so a seed always gives the same track
				var j := rng.randi_range(0, i)
				var t := bag[i]; bag[i] = bag[j]; bag[j] = t
		bag.pop_back().call()
		var pick := rng.randi_range(0, scenic.size() - 1)
		if pick == last_scenic:
			pick = (pick + 1) % scenic.size()
		last_scenic = pick
		scenic[pick].call()
	_run("Home straight", 70, 0.0, 0.13, 8.0, 2.5, 2.8)
	w.finish_s = _yaw.size() - 6.0
	_run("Run-out", 75, 0.0, 0.10, 11.0, 5.0, 5.0)
	w.end_s = _yaw.size() - 3.0
	_integrate()
	for c in _todo:
		c.call()
	_start_area()
	if knockout_gates > 0:
		var a := GATE_S + 90.0
		for g in knockout_gates:
			w.gates.append(roundf(lerpf(a, w.finish_s - 60.0, float(g) / maxf(knockout_gates - 1, 1))))
	w.key_min = 0.0
	w.key_max = w.finish_s
	w.bounds = AABB(w.track_pos[0], Vector3.ZERO)
	for p in w.track_pos:
		w.bounds = w.bounds.expand(p)
	w.bounds = w.bounds.grow(30.0)
	w.ground_y = w.track_pos[-1].y - 16.0

## Append a section of constant design values.
func _run(title: String, length: int, yaw_rate: float, slope: float, hw: float, rc: float, wall: float) -> int:
	var s0 := _yaw.size()
	for i in length:
		_yaw.append(yaw_rate); _slope.append(slope); _hw.append(hw); _rc.append(rc); _wall.append(wall)
	if not w.sections.is_empty() and w.sections[-1].name == title:
		w.sections[-1].s1 = _yaw.size()
	else:
		w.sections.append({"name": title, "s0": s0, "s1": _yaw.size()})
	return s0

func _smooth(a: PackedFloat32Array, win: int) -> PackedFloat32Array:
	var out := a
	for pass_i in 2:
		var src := out.duplicate()
		var n := src.size()
		var acc := 0.0
		for i in range(-win, win + 1):
			acc += src[clampi(i, 0, n - 1)]
		for i in n:
			out[i] = acc / (2 * win + 1)
			acc += src[mini(i + win + 1, n - 1)] - src[maxi(i - win, 0)]
	return out

func _integrate() -> void:
	_yaw = _smooth(_yaw, 6)
	_slope = _smooth(_slope, 6)
	_hw = _smooth(_hw, 5)
	_rc = _smooth(_rc, 5)
	_wall = _smooth(_wall, 5)
	var n := _yaw.size()
	var pos := Vector3.ZERO
	var heading := 0.0
	for i in n:
		var fwd := Vector3(sin(heading), 0.0, -cos(heading))
		fwd = (fwd + Vector3.DOWN * _slope[i]).normalized()
		var right := fwd.cross(Vector3.UP).normalized()
		var bank := clampf(atan(_yaw[i] * 240.0 / 18.0) * 0.75, -0.75, 0.75)   # lean into the turn
		right = right.rotated(fwd, bank)
		w.track_pos.append(pos)
		w.track_right.append(right)
		w.track_up.append(right.cross(fwd).normalized())
		w.track_hw.append(_hw[i])
		w.track_rc.append(minf(_rc[i], _hw[i] * 0.98))
		w.track_wall.append(_wall[i])
		w.track_lid.append(60.0 if i < START_LEN else lerpf(60.0, 12.0, clampf((i - START_LEN) / 10.0, 0.0, 1.0)))
		pos += fwd
		heading += _yaw[i]

func _start_area() -> void:
	var c := w.track_xform(23.0)
	w.spawn_basis = c.basis
	w.spawn_center = c * Vector3(0, 15.0, 0)
	w.spawn_half = Vector3(11.0, 5.0, 17.0)
	w.fill_volume = 1150.0
	w.min_radius = 0.09
	# The start gate rolls up into the arch when the round begins. WorldVisual draws it as a shutter, so the block itself is unseen.
	var g := w.track_xform(GATE_S)
	var p := w.add_box(g * Vector3(0, 5.0, 0), Vector3(14.6, 6.0, 0.45), g.basis, "", 0.15)
	p.motion = WorldDef.Motion.GATE
	p.axis = g.basis.y
	p.amp = 13.0
	p.friction = 0.0
	p.speed = 1.6
	p.phase = 0.0

# --- obstacle helpers: (s along, u across, h above the floor) --------------------------------------

func _at(s: float, u: float, h: float) -> Transform3D:
	var t := w.track_xform(s)
	return Transform3D(t.basis, t * Vector3(u, h, 0))

func _boost(s: float, accel := 16.0) -> void:
	_todo.append(func() -> void:
		var t := _at(s, 0, 1.0)
		var p := w.add_box(t.origin, Vector3(w.track_hw[int(s)] * 0.7, 1.4, 3.0), t.basis, "boost", 0.0)
		p.shape = WorldDef.Shape.ZONE
		p.accel = -t.basis.z * accel)

# --- sections --------------------------------------------------------------------------------------

func _pegs() -> void:
	var s0 := _run("Peg forest", 62, 0.0, 0.14, 9.0, 1.6, 2.8)
	_todo.append(func() -> void:
		for r in 11:
			var s := s0 + 8.0 + r * 4.6
			var n := 4 if r % 2 == 0 else 5
			for i in n:
				var u := (i - (n - 1) * 0.5) * 3.7
				var t := _at(s, u, 1.1)
				var p := w.add_cyl(t.origin, 0.42, 1.5, t.basis, "peg", 0.18)
				p.restitution = 0.7)

func _spinners() -> void:
	var s0 := _run("Windmills", 72, 0.0, 0.14, 9.5, 2.0, 2.8)
	var dir := 1.0 if rng.randf() < 0.5 else -1.0
	var sp := rng.randf_range(1.5, 2.1)
	_todo.append(func() -> void:
		for k in 3:
			var t := _at(s0 + 14.0 + k * 21.0, 0, 1.15)
			for a in 2:
				var p := w.add_box(t.origin, Vector3(7.6, 0.55, 0.34), t.basis.rotated(t.basis.y, a * PI * 0.5), "hazard", 0.2)
				p.motion = WorldDef.Motion.SPIN
				p.axis = t.basis.y
				p.speed = sp * dir * (1.0 if k % 2 == 0 else -1.0)
				p.restitution = 0.5
			w.add_cyl(t.origin, 0.9, 1.1, t.basis, "accent", 0.25))

func _hammers() -> void:
	var s0 := _run("Hammer alley", 66, 0.0, 0.14, 8.0, 1.5, 2.8)
	var sp := rng.randf_range(1.9, 2.4)
	_todo.append(func() -> void:
		for k in 4:
			var t := _at(s0 + 12.0 + k * 13.0, 0, 1.75)
			var p := w.add_box(t.origin, Vector3(1.9, 1.3, 1.3), t.basis, "hazard", 0.45)
			p.motion = WorldDef.Motion.SWING
			p.axis = -t.basis.z
			p.pivot = 10.0
			p.amp = 0.62
			p.speed = sp
			p.phase = k * 1.7
			p.arm = 10.0
			p.restitution = 0.6)

func _bumpers() -> void:
	var s0 := _run("Bumper zone", 64, 0.0, 0.15, 9.5, 2.0, 2.8)
	_todo.append(func() -> void:
		for r in 6:
			var s := s0 + 10.0 + r * 8.6
			var n := 2 if r % 2 == 0 else 3
			for i in n:
				var t := _at(s, (i - (n - 1) * 0.5) * 5.6, 0.7)
				var p := w.add_cyl(t.origin, 1.15, 1.1, t.basis, "bumper", 0.35)
				p.kick = 7.0
				p.restitution = 0.9)

func _sliders() -> void:
	var s0 := _run("Crushers", 60, 0.0, 0.14, 8.5, 1.5, 2.8)
	var sp := rng.randf_range(1.3, 1.8)
	_todo.append(func() -> void:
		for k in 4:
			var t := _at(s0 + 10.0 + k * 13.0, 0, 1.2)
			var p := w.add_box(t.origin, Vector3(3.0, 1.35, 0.9), t.basis, "hazard", 0.25)
			p.motion = WorldDef.Motion.SLIDE
			p.axis = t.basis.x
			p.amp = 5.2
			p.speed = sp
			p.phase = k * 1.9)

func _funnel() -> void:
	_run("The Squeeze", 18, 0.0, 0.13, 8.0, 7.0, 2.8)
	_run("The Squeeze", 26, 0.0, 0.18, 3.6, 3.5, 3.4)
	var s := _run("The Squeeze", 18, 0.0, 0.14, 8.5, 5.0, 2.8)
	_boost(s - 6.0, 14.0)

func _rollers() -> void:
	var s0 := _run("Rolling logs", 56, 0.0, 0.15, 8.0, 1.2, 2.8)
	_todo.append(func() -> void:
		for k in 5:
			var t := _at(s0 + 10.0 + k * 9.0, 0, -1.25)
			var b := t.basis.rotated(t.basis.z, PI * 0.5)
			var p := w.add_cyl(t.origin, 1.6, 7.9, b, "roller", 0.1)
			p.motion = WorldDef.Motion.SPIN
			p.axis = t.basis.x
			p.speed = -7.0   # tops roll downhill and fling marbles onwards
			p.friction = 0.7)

func _splitters() -> void:
	var s0 := _run("Split decision", 68, 0.0, 0.14, 9.5, 1.5, 2.8)
	_todo.append(func() -> void:
		for k in 3:
			var off := (-1.0 if k % 2 == 0 else 1.0) * 2.4
			var t := _at(s0 + 16.0 + k * 18.0, off, 0.9)
			w.add_box(t.origin, Vector3(0.45, 1.5, 6.0), t.basis, "accent", 0.35)
			var c := _at(s0 + 16.0 + k * 18.0 - 6.4, off, 0.9)
			var p := w.add_cyl(c.origin, 0.95, 1.5, c.basis, "bumper", 0.3)
			p.kick = 4.0)

func _s_curve() -> void:
	var d := 1.0 if rng.randf() < 0.5 else -1.0
	var r := rng.randf_range(0.030, 0.038)
	_run("Switchback", 34, d * r, 0.12, 8.0, 5.5, 3.2)
	_run("Switchback", 68, -d * r, 0.13, 8.0, 5.5, 3.2)
	_run("Switchback", 34, d * r, 0.12, 8.0, 5.5, 3.2)

func _helix() -> void:
	var d := 1.0 if rng.randf() < 0.5 else -1.0
	var rate := 1.0 / 23.0
	_run("Corkscrew", int(round(TAU / rate)), d * rate, 0.13, 7.0, 6.0, 3.6)

func _drop() -> void:
	_run("The Drop", 14, 0.0, 0.16, 8.0, 4.0, 2.8)
	_run("The Drop", 34, 0.0, 0.42, 8.0, 4.0, 3.2)
	_run("The Drop", 26, 0.0, 0.10, 8.5, 4.0, 3.2)
