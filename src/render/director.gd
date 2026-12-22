class_name Director
extends Camera3D
## The broadcast camera. Picks shots suited to the mode and moment, cuts between them, pulls focus onto
## the leader, and hands over to the streamer on request (number keys, or F to fly).

const SHOTS := {
	WorldDef.Mode.RACE: ["chase", "front", "rail", "drone", "macro", "pack", "flood"],
	WorldDef.Mode.KNOCKOUT: ["chase", "front", "rail", "drone", "macro", "pack", "flood"],
	WorldDef.Mode.DEATHMATCH: ["orbit", "low", "macro", "top"],
	WorldDef.Mode.PLINKO: ["board", "near", "wide", "slots"],
	WorldDef.Mode.COINS: ["machine", "edge", "macro", "top"],
}
## Ways to adjust a shot when something is in front of it, mildest first: [metres higher, share of the distance closer].
const DODGES := [[0.0, 0.0], [2.5, 0.0], [5.0, 0.15], [9.0, 0.3], [14.0, 0.45], [1.0, 0.45]]
const HOLD := {"chase": 8.0, "front": 6.5, "rail": 7.0, "drone": 7.0, "macro": 5.0, "launch": 7.0, "pack": 7.0, "flood": 6.5, "orbit": 9.0, "low": 6.5, "top": 5.0,
	"board": 12.0, "near": 6.0, "wide": 6.0, "slots": 7.0, "machine": 9.0, "edge": 8.0}

enum Phase { LOBBY, PLAY, FINISH, PODIUM, ATTRACT }

var sim: MarbleSim
var stage: Stage
var phase: int = Phase.LOBBY
var auto := true
var free_fly := false
var shot := "chase"
var dof_enabled := true
var shake_enabled := true
var chase_last := false                   ## follow the back of the field when last place wins
var podium_center := Vector3.ZERO
var podium_count := 3

var _age := 0.0
var _cut := true
var _lead_s := 0.0
var _pack_s := 0.0                        ## middle of the field, for the crowd shots
var _lead := Vector3.ZERO
var _lead_vel := Vector3.ZERO
var _look := Vector3.ZERO
var _rail_s := 0.0
var _side := 1.0
var _focus := 20.0
var _t := 0.0
var _kick := 0.0
var _fly_vel := Vector3.ZERO
var _dodge := 0
var _check_t := 0.0
var _hidden_t := 0.0                      ## how long the subject has been out of sight
var _wall_t := 0.0                        ## how long the camera itself has been behind or inside something
var _carry := Vector3.ZERO                ## how far the subject moved this frame
var _brawler := -1                        ## the marble being followed in a brawl

func _ready() -> void:
	far = 4000.0
	near = 0.08
	fov = 55.0

func begin(p: int) -> void:
	phase = p
	free_fly = false
	_age = 0.0
	_cut = true
	if p == Phase.LOBBY or p == Phase.ATTRACT:
		_lead_s = 0.0
		_lead = Vector3.ZERO
	if p == Phase.PLAY:
		shot = "launch" if sim.world.is_track() else SHOTS[sim.world.mode][0]
	elif shot not in shots() and not shots().is_empty():      # left over from another mode, where it pointed at something
		shot = shots()[0]

func shots() -> Array:
	return SHOTS[sim.world.mode] if sim.world else []

func choose(i: int) -> void:
	if i < shots().size():
		auto = false
		free_fly = false
		_set_shot(shots()[i])

func cut_to(s: String) -> void:
	if shot != s:
		_set_shot(s)

func punch(amount: float) -> void:
	_kick = minf(_kick + amount, 1.0)

func _set_shot(s: String) -> void:
	shot = s
	_age = 0.0
	_cut = true
	_side = 1.0 if randf() < 0.5 else -1.0
	_rail_s = _lead_s + 34.0
	_dodge = 0
	_hidden_t = 0.0
	if sim.world == null or phase == Phase.LOBBY or phase == Phase.PODIUM:
		return
	var a := _try_shot(s, _side)              # the better of the two sides
	var b := _try_shot(s, -_side)
	if b.score > a.score + 0.1:
		_side = -_side
		a = b
	_dodge = a.dodge

func toggle_fly() -> void:
	free_fly = not free_fly
	_fly_vel = Vector3.ZERO
	if not free_fly:
		_cut = true

func _unhandled_input(e: InputEvent) -> void:
	if free_fly and e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var m := e as InputEventMouseMotion
		rotate_y(-m.relative.x * 0.003)
		rotate_object_local(Vector3.RIGHT, -m.relative.y * 0.003)

func tick(delta: float) -> void:
	if sim.world == null:
		return
	_t += delta
	_age += delta
	_kick = move_toward(_kick, 0.0, delta * 1.6)
	_track_subject(delta)
	if free_fly:
		_fly(delta)
		return
	var w := sim.world
	var d: Dictionary
	match phase:
		Phase.LOBBY: d = _lobby(w)
		Phase.PODIUM: d = _podium()
		_:
			if auto and (phase == Phase.PLAY or phase == Phase.ATTRACT):
				_maybe_cut(w)
			d = _keep_in_sight(w, _frame_shot(w), delta)
	_apply(d, delta)
	if phase == Phase.PLAY or phase == Phase.ATTRACT:
		_mind_the_walls(w, d, delta)

## The checks above are about where the camera is heading. On its way there it can still pass behind or into the track,
## so where it really is gets checked every frame as well.
func _mind_the_walls(w: WorldDef, d: Dictionary, delta: float) -> void:
	var first := _subjects(shot, d)[0]
	if _roomy(global_position) and _line(global_position, first, 1):
		_wall_t = 0.0
		return
	_wall_t += delta
	if _wall_t < 0.12:
		return
	_wall_t = 0.0
	if _roomy(d.pos) and _line(d.pos, first, 1):
		_cut = true                       # the planned spot is clear: go straight there
	elif auto and w.is_track() and shot != "finish" and _age > 0.5:
		_set_shot(_pick_shot(shots()))

# --- line of sight -----------------------------------------------------------------------------------

## Nothing solid between two points. The last bit is ignored, so a marble against a wall still counts as seen.
func sees(from: Vector3, to: Vector3) -> bool:
	return _line(from, to, 3)

## `layers`: 1 fixed scenery, 2 moving obstacles.
func _line(from: Vector3, to: Vector3, layers: int) -> bool:
	var gap := to - from
	var l := gap.length()
	if l < 1.0:
		return true
	var q := PhysicsRayQueryParameters3D.create(from, to - gap * minf(0.5 / l, 0.5), layers)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _roomy(p: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.8
	q.shape = ball
	q.transform.origin = p
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

## What has to be visible in a shot, the most important point first.
func _subjects(s: String, d: Dictionary) -> Array[Vector3]:
	var w := sim.world
	var h := sim.radius + 0.2
	if w.is_track():
		var at := _lead_s
		if s in ["pack", "flood"]: at = _pack_s
		elif s == "launch": at = TrackBuilder.GATE_S
		elif s == "finish": at = w.finish_s
		var hw := w.track_hw[clampi(int(at), 0, w.track_hw.size() - 1)] * 0.5
		var ahead := clampf(_lead_vel.length() * 0.7, 3.0, 16.0)
		var first: Vector3 = _x(at, 0, 1.0) if s in ["pack", "flood", "launch", "finish"] else _lead + Vector3.UP * h
		return [first, _x(at + ahead, 0, 1.0), _x(at, hw, 1.0), _x(at, -hw, 1.0), _x(maxf(at - 7.0, 1.0), 0, 1.0)]
	if s in ["macro", "near"]:
		return [_lead + Vector3.UP * h, _lead + _lead_vel * 0.4 + Vector3.UP * h]
	if w.mode == WorldDef.Mode.DEATHMATCH:    # the aim point can be inside the platform or the board: use the air above it
		return [Vector3(d.look.x, maxf(d.look.y, 5.0), d.look.z)]
	if w.mode == WorldDef.Mode.PLINKO:
		return [Vector3(d.look.x, d.look.y, 2.5)]
	return [d.look]

## Share of the subject the camera would see from `p`, 0 to 1.
func _score(p: Vector3, subjects: Array[Vector3]) -> float:
	if not _roomy(p):
		return 0.0
	var got := 0.0
	for i in subjects.size():
		if _line(p, subjects[i], 1):         # something swinging past is part of the show, so only fixed scenery counts
			got += 1.0 if i > 0 else float(subjects.size())
	return got / (subjects.size() * 2.0 - 1.0)

func _dodged(d: Dictionary, i: int) -> Vector3:
	var pos: Vector3 = d.pos
	var near_pos := pos.lerp(d.look, DODGES[i][1])
	return Vector3(near_pos.x, pos.y + float(DODGES[i][0]), near_pos.z)

## Best way to take shot `s` right now: {score, dodge}.
func _try_shot(s: String, side: float) -> Dictionary:
	var was := shot
	var was_side := _side
	shot = s
	_side = side
	var d := _frame_shot(sim.world)
	var subjects := _subjects(s, d)
	shot = was
	_side = was_side
	var best := {"score": -1.0, "dodge": 0}
	for i in DODGES.size():
		var sc := _score(_dodged(d, i), subjects) - i * 0.03
		if sc > best.score:
			best = {"score": sc, "dodge": i}
		if i == 0 and sc > 0.95:
			break
	return best

## Move the camera when scenery gets in the way, or cut to another shot if moving does not help.
func _keep_in_sight(w: WorldDef, d: Dictionary, delta: float) -> Dictionary:
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.1
		var subjects := _subjects(shot, d)
		var now := _score(_dodged(d, _dodge), subjects)
		if now < 0.7:
			_hidden_t += 0.1
			if _hidden_t > 0.25:              # a passing obstacle is fine, a wall is not
				var alt := _try_shot(shot, _side)
				if alt.score > now + 0.15:
					_dodge = alt.dodge
				if alt.score < 0.7 and _hidden_t > 0.6:
					if auto and w.is_track() and shot != "finish":
						_set_shot(_pick_shot(shots()))
					elif _try_shot(shot, -_side).score > alt.score + 0.2:
						_set_shot(shot)
					return _keep_in_sight(w, _frame_shot(w), 0.0)
		else:
			_hidden_t = 0.0
			if _dodge > 0 and _age > 1.5 and _score(_dodged(d, 0), subjects) > 0.95 and _score(_dodged(d, 1), subjects) > 0.95:
				_dodge = 0
	d.pos = _dodged(d, _dodge)
	return d

## A random shot from `pool` that can actually see its subject; the least bad one if none can.
func _pick_shot(pool: Array) -> String:
	var order := pool.filter(func(s: String) -> bool: return s != shot)
	order.shuffle()
	var best := {"score": -1.0, "shot": shot}
	for s: String in order:
		var sc: float = maxf(_try_shot(s, 1.0).score, _try_shot(s, -1.0).score)
		if sc > 0.8:
			return s
		if sc > best.score:
			best = {"score": sc, "shot": s}
	return best.shot

func _track_subject(delta: float) -> void:
	var src := sim.trailers if chase_last and not sim.trailers.is_empty() and phase == Phase.PLAY and sim.time > 12.0 else sim.leaders
	var p := Vector3.ZERO
	if sim.focus_slot >= 0 and sim.focus_valid:
		p = sim.focus_pos + sim.focus_vel * sim.picks_age
		_lead_vel = sim.focus_vel
	elif not src.is_empty():
		# Average the first few so the camera does not twitch every time the lead changes hands.
		# Only those close to the first, though, or it ends up looking at the empty floor between them.
		var n := 0
		var v := Vector3.ZERO
		var head: Dictionary = src[0] if sim.world.mode != WorldDef.Mode.DEATHMATCH else _pick_brawler(src)
		for l: Dictionary in ([head] if sim.world.mode == WorldDef.Mode.DEATHMATCH else src.slice(0, 3)):
			if (l.pos as Vector3).distance_to(head.pos) < 5.0:
				n += 1
				p += l.pos
				v += l.vel
		p = p / n + v / n * sim.picks_age
		_lead_vel = v / n
	else:
		return
	if sim.world.mode == WorldDef.Mode.COINS:   # stay on the bed instead of following coins down the chute
		p = Vector3(p.x, maxf(p.y, 0.3), minf(p.z, sim.world.bed_front))
	var k := 1.0 - exp(-delta * 7.0)
	var was := _lead
	# Move with the marble first and only then correct, or the camera trails metres behind a fast one.
	_lead = p if _cut or _lead == Vector3.ZERO else (_lead + _lead_vel * delta).lerp(p, k)
	_carry = _lead - was if _lead.distance_to(was) < 3.0 else Vector3.ZERO
	if sim.world.is_track():
		_pack_s = sim.pack_key if _cut or absf(sim.pack_key - _pack_s) > 60.0 else lerpf(_pack_s, sim.pack_key, 1.0 - exp(-delta * 2.5))
		var fwd := -sim.world.track_xform(_lead_s).basis.z
		_lead_s = lerpf(_lead_s + maxf(_lead_vel.dot(fwd), 0.0) * delta * float(not _cut), _project(p), 1.0 if _cut else k)

## Stay with one fighter while it is on the platform; one that has been thrown off is no use to look at.
func _pick_brawler(src: Array[Dictionary]) -> Dictionary:
	var on_deck := src.filter(func(l: Dictionary) -> bool: return l.pos.y > -0.5 and Vector2(l.pos.x, l.pos.z).length() < sim.world.arena_radius)
	if on_deck.is_empty():
		return src[0]
	for l: Dictionary in on_deck:
		if l.slot == _brawler and _age < 6.0:
			return l
	_brawler = on_deck[0].slot
	return on_deck[0]

## Distance along the track of a world position, searched near the current one.
func _project(p: Vector3) -> float:
	var w := sim.world
	if sim.focus_slot < 0 and not sim.leaders.is_empty() and not chase_last:
		return sim.leaders[0].key
	var best := _lead_s
	var bd := INF
	for k in range(maxi(int(_lead_s) - 80, 0), mini(int(_lead_s) + 80, w.track_pos.size())):
		var dd := w.track_pos[k].distance_squared_to(p)
		if dd < bd:
			bd = dd
			best = k
	return best

func _maybe_cut(w: WorldDef) -> void:
	if w.is_track() and phase == Phase.PLAY and w.finish_s - _lead_s < 62.0 and not chase_last:
		if shot != "finish":
			_set_shot("finish")
		return
	if w.mode == WorldDef.Mode.PLINKO and phase == Phase.PLAY:
		var want := "board"
		if sim.time < 3.0: want = "board"
		elif _lead.y < 22.0 or sim.event_count > 0: want = "slots" if int(_t / 8.0) % 3 != 2 else "wide"
		elif int(_t / 6.0) % 3 == 1: want = "near"
		if shot != want: _set_shot(want)
		return
	var done: bool = _age > float(HOLD.get(shot, 7.0))
	if shot == "rail" and _lead_s > _rail_s + 16.0:
		done = true
	if done:
		var crowd := ["pack", "flood"]
		var pool := shots().filter(func(s: String) -> bool: return s != shot)
		if w.is_track():
			# Alternate between the front of the race and the crowd behind it whenever they have drifted apart.
			var apart := absf(_lead_s - _pack_s) > 45.0
			var go_crowd: bool = apart and shot not in crowd and sim.alive > 12
			pool = pool.filter(func(s: String) -> bool: return (s in crowd) == go_crowd)
		_set_shot(_pick_shot(pool))

func _x(s: float, u: float, h: float) -> Vector3:
	var t := sim.world.track_xform(s)
	return t.origin + t.basis.x * u + Vector3.UP * h

## Above the edge of the channel, wherever banking has put it.
func _rim(s: float, side: float, over: float) -> Vector3:
	var k := clampi(int(s), 0, sim.world.track_hw.size() - 1)
	return sim.world.track_xform(s) * Vector3(side * (sim.world.track_hw[k] + 0.3), sim.world.track_wall[k], 0) + Vector3.UP * over

func _frame_shot(w: WorldDef) -> Dictionary:
	var s := _lead_s
	var hw := w.track_hw[clampi(int(s), 0, w.track_hw.size() - 1)] if w.is_track() else 0.0
	var r := sim.radius
	var heap := clampf((log(maxf(sim.alive, 1.0)) / log(10.0) - 2.5) / 2.5, 0.0, 1.0) * 5.0     # big fields pile up: look over them
	match shot:
		"launch": return {"pos": _x(TrackBuilder.GATE_S + 30.0, _side * 3.0, 7.5), "look": _x(TrackBuilder.GATE_S + 2.0, 0, 1.0), "fov": 50.0, "dof": 0.5, "k": 3.0}
		"pack": return {"pos": _x(_pack_s + 26.0, _side * 2.0, 6.5 + heap), "look": _x(_pack_s, 0, 0.5), "fov": 56.0, "dof": 0.45, "k": 4.0}
		"flood": return {"pos": _x(maxf(_pack_s - 26.0, 1.0), _side * 6.0, 13.0), "look": _x(_pack_s + 6.0, 0, 0), "fov": 60.0, "dof": 0.3, "k": 3.0}
		"chase": return {"pos": _x(maxf(s - 17.0, 1.0), 0.0, 7.4 + heap * 0.7), "look": _x(s + 7.0, 0, 0.0), "fov": 58.0, "dof": 0.45, "k": 5.0}
		"front": return {"pos": _x(s + 19.0, _side * 2.5, 3.6), "look": _x(s - 3.0, 0, 0.6), "fov": 50.0, "dof": 0.75, "k": 6.0}
		"rail": return {"pos": _rim(_rail_s, _side, 3.0), "look": _lead, "fov": clampf(70.0 - absf(_rail_s - s), 34.0, 62.0), "dof": 0.8, "k": 30.0}
		"drone": return {"pos": _x(s - 8.0, _side * 20.0, 23.0), "look": _x(s + 2.0, 0, 0), "fov": 44.0, "dof": 0.25, "k": 3.0}
		"finish": return {"pos": _x(w.finish_s + 17.0, hw * 0.45, 5.0), "look": _x(minf(maxf(s, w.finish_s - 26.0), w.finish_s + 1.0), 0, 0.8), "fov": 46.0, "dof": 0.6, "k": 4.0}
		"macro":
			var back := 5.0 + r * 9.0
			if w.is_track():
				return {"pos": _x(s + back, _side * 1.6, 1.3 + r * 2.2), "look": _lead, "fov": 40.0, "dof": 1.0, "k": 7.0}
			if w.mode == WorldDef.Mode.COINS:
				return {"pos": _lead + Vector3(_side * 3.0, 4.2, 9.0), "look": _lead, "fov": 36.0, "dof": 1.0, "k": 2.5}
			var out := Vector3(_lead.x, 0, _lead.z).normalized() if Vector2(_lead.x, _lead.z).length() > 2.0 else Vector3.BACK
			return {"pos": _lead + out * (9.0 + r * 5.0) + Vector3.UP * (3.2 + r * 2.0), "look": _lead, "fov": 42.0, "dof": 0.95, "k": 3.0}
		"orbit":
			var a := _t * 0.13
			return {"pos": Vector3(cos(a) * 60.0, 30.0, sin(a) * 60.0), "look": Vector3(0, -1.0, 0), "fov": 48.0, "dof": 0.35, "k": 6.0}
		"low":
			var a := _t * 0.09 + _side
			var rr := minf(sim.storm_radius, 42.0) + 7.0
			return {"pos": Vector3(cos(a) * rr, 7.5, sin(a) * rr), "look": _lead.lerp(Vector3.UP, 0.5), "fov": 52.0, "dof": 0.8, "k": 3.0}
		"top":
			if w.mode == WorldDef.Mode.COINS:
				return {"pos": Vector3(0, 22.5, 20.0), "look": Vector3(0, 0, 2.0), "fov": 54.0, "dof": 0.4, "k": 4.0}
			return {"pos": Vector3(cos(_t * 0.05) * 9.0, 62.0, sin(_t * 0.05) * 9.0), "look": Vector3.ZERO, "fov": 62.0, "dof": 0.0, "k": 4.0}
		"board":
			var y := clampf(_lead.y + 9.0, 22.0, 120.0) if sim.time > 0.4 else 104.0
			return {"pos": Vector3(_lead.x * 0.25 + 7.0 * sin(_t * 0.2), y + 2.0, 50.0), "look": Vector3(_lead.x * 0.2, y - 5.0, 0), "fov": 56.0, "dof": 0.35, "k": 2.4}
		"near":
			var y := maxf(_lead.y, 16.0)
			return {"pos": Vector3(clampf(_lead.x * 0.8, -20.0, 20.0) + _side * 6.0, y + 3.0, 21.0), "look": Vector3(_lead.x * 0.9, y + 1.5, 0), "fov": 50.0, "dof": 0.8, "k": 3.5}
		"wide": return {"pos": Vector3(26.0 * _side, 36.0, 98.0), "look": Vector3(0, 39.0, 0), "fov": 60.0, "dof": 0.0, "k": 3.0}
		"slots": return {"pos": Vector3(sin(_t * 0.25) * 11.0, 15.0, 34.0), "look": Vector3(sin(_t * 0.25) * 6.0, 7.5, 0), "fov": 56.0, "dof": 0.55, "k": 3.0}
		"machine":
			var a := sin(_t * 0.17) * 0.42
			return {"pos": Vector3(sin(a) * 38.0, 16.0, 6.0 + cos(a) * 32.0), "look": Vector3(0, 1.5, 1.0), "fov": 50.0, "dof": 0.4, "k": 3.0}
		"edge": return {"pos": Vector3(clampf(_lead.x, -10.0, 10.0) + _side * 5.0, 6.4, w.bed_front + 15.5), "look": Vector3(clampf(_lead.x, -11.0, 11.0) * 0.9, -2.2, w.bed_front), "fov": 50.0, "dof": 0.9, "k": 2.0}
	return {"pos": Vector3(0, 40, 80), "look": Vector3.ZERO, "fov": 50.0, "dof": 0.0, "k": 4.0}

func _lobby(w: WorldDef) -> Dictionary:
	var a := sin(_t * 0.11) * 0.55
	match w.mode:
		WorldDef.Mode.DEATHMATCH:
			var b := _t * 0.08
			return {"pos": Vector3(cos(b) * 50.0, 22.0, sin(b) * 50.0), "look": Vector3(0, 0, 0), "fov": 50.0, "dof": 0.55, "k": 3.0}
		WorldDef.Mode.PLINKO:
			var top: float = w.cam_hints.top
			return {"pos": Vector3(sin(a) * 30.0, top + 13.0, 40.0), "look": Vector3(0, top + 9.0, 0), "fov": 56.0, "dof": 0.5, "k": 3.0}
		WorldDef.Mode.COINS:
			return {"pos": Vector3(sin(a) * 32.0, 15.0, 8.0 + cos(a) * 28.0), "look": Vector3(0, 1.0, 1.0), "fov": 50.0, "dof": 0.6, "k": 3.0}
	var c := w.track_xform(27.0)
	return {"pos": c * Vector3(sin(a) * 13.0, 11.5, 21.0 * cos(a)), "look": c * Vector3(0, 1.2, -4.0), "fov": 56.0, "dof": 0.75, "k": 3.0}

func _podium() -> Dictionary:
	var a := sin(_t * 0.22) * 0.38
	var swoop := exp(-_age * 1.3)
	# The list of winners covers the right 45% of the screen, so aim to the right of the podium: everyone on it fits beside the list.
	var away := 10.5 if podium_count < 2 else 14.0
	var right := Vector3(cos(a), 0, -sin(a))
	return {"pos": podium_center + Vector3(sin(a) * (away + swoop * 14.0), 3.4 + swoop * 9.0, cos(a) * (away + swoop * 14.0)),
		"look": podium_center + right * away * 0.28 + Vector3.UP * 2.0, "fov": 40.0, "dof": 0.7, "k": 9.0}

func _apply(d: Dictionary, delta: float) -> void:
	var k := 1.0 if _cut else 1.0 - exp(-delta * float(d.k))
	if shot in ["chase", "front", "macro", "drone"] and (phase == Phase.PLAY or phase == Phase.ATTRACT):
		global_position += _carry
		_look += _carry
	var pos: Vector3 = global_position.lerp(d.pos, k)
	_look = d.look if _cut else _look.lerp(d.look, 1.0 if shot == "rail" and phase == Phase.PLAY else 1.0 - exp(-delta * maxf(float(d.k), 5.0)))
	fov = lerpf(fov, d.fov, 1.0 if _cut else 1.0 - exp(-delta * 3.0))
	_cut = false
	if shake_enabled:
		var amp := 0.022 + _kick * 0.5
		pos += Vector3(sin(_t * 1.7) + sin(_t * 2.9), sin(_t * 1.3 + 2.0) + sin(_t * 3.3), sin(_t * 1.9 + 4.0)) * amp
		if _kick > 0.01:
			pos += Vector3(sin(_t * 47.0), sin(_t * 53.0 + 1.0), 0.0) * _kick * 0.16
	global_position = pos
	if pos.distance_squared_to(_look) > 0.01:
		var up := Vector3.UP if absf((_look - pos).normalized().y) < 0.995 else Vector3.FORWARD
		look_at(_look, up)
	var target := _lead if phase == Phase.PLAY or phase == Phase.ATTRACT else _look
	if shot in ["launch", "pack", "flood"]:
		target = _look
	if shot == "finish" or shot == "slots" or shot == "orbit" or shot == "wide":
		target = _look
	_focus = lerpf(_focus, maxf(pos.distance_to(target), 1.5), 1.0 if k == 1.0 else 1.0 - exp(-delta * 6.0))
	stage.set_focus(_focus, float(d.dof) if dof_enabled else 0.0)

func _fly(delta: float) -> void:
	var dir := Vector3(Input.get_axis("ui_left", "ui_right"), 0, Input.get_axis("ui_up", "ui_down"))
	dir.x += float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
	dir.z += float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
	dir.y += float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
	var sp := 60.0 if Input.is_key_pressed(KEY_SHIFT) else 20.0
	_fly_vel = _fly_vel.lerp(global_basis * dir.limit_length() * sp, 1.0 - exp(-delta * 6.0))
	global_position += _fly_vel * delta
	stage.set_focus(20.0, 0.0)
