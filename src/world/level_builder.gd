class_name LevelBuilder
extends RefCounted
## Entry point for every mode's level.

const RACE_LENGTHS := {"short": 480.0, "medium": 800.0, "long": 1250.0}
const PLINKO_SCORES: Array[int] = [1000, 300, 150, 80, 40, 20, 10, 20, 40, 80, 150, 300, 1000]

static func build(mode: int, seed_value: int, length := "medium") -> WorldDef:
	match mode:
		WorldDef.Mode.RACE:
			return TrackBuilder.build(seed_value, RACE_LENGTHS.get(length, 800.0))
		WorldDef.Mode.KNOCKOUT:
			var gates: int = {"short": 3, "medium": 5, "long": 7}.get(length, 5)
			return TrackBuilder.build(seed_value, RACE_LENGTHS.get(length, 800.0), gates)
		WorldDef.Mode.DEATHMATCH:
			return _arena(seed_value)
		WorldDef.Mode.PLINKO:
			return _plinko(seed_value)
	return _coins(seed_value)

static func _arena(seed_value: int) -> WorldDef:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := WorldDef.new()
	w.mode = WorldDef.Mode.DEATHMATCH
	w.seed_value = seed_value
	w.arena_radius = 42.0
	w.arena_y = 0.0
	w.arena_curve = 0.0016
	w.brawl_accel = 17.0
	w.kill_y = -22.0
	w.ground_y = -34.0
	w.bounds = AABB(Vector3(-90, -60, -90), Vector3(180, 150, 180))
	w.spawn_center = Vector3(0, 20, 0)
	w.spawn_half = Vector3(24, 9, 24)
	w.fill_volume = 1500.0
	w.max_radius = 1.05
	w.restitution = 0.72
	w.friction = 0.4
	w.air_drag = 0.35
	w.key_max = 61.0
	# Centre hub with two long sweeper arms.
	w.add_cyl(Vector3(0, 1.2, 0), 2.6, 1.6, Basis.IDENTITY, "accent", 0.5)
	var dir := 1.0 if rng.randf() < 0.5 else -1.0
	for a in 2:
		var arm := w.add_box(Vector3(0, 1.5, 0), Vector3(17.0, 0.75, 0.55), Basis(Vector3.UP, a * PI * 0.5), "hazard", 0.35)
		arm.motion = WorldDef.Motion.SPIN
		arm.speed = 0.95 * dir
		arm.restitution = 0.9
	# Outer ring: bumpers alternating with small counter-rotating blades.
	for k in 8:
		var a := TAU * k / 8.0 + 0.2
		var c := Vector3(cos(a), 0, sin(a)) * 29.0
		c.y = w.arena_curve * 29.0 * 29.0
		if k % 2 == 0:
			var b := w.add_cyl(c + Vector3.UP * 0.9, 1.9, 1.5, Basis.IDENTITY, "bumper", 0.5)
			b.kick = 14.0
			b.restitution = 0.95
		else:
			w.add_cyl(c + Vector3.UP * 0.9, 0.7, 1.4, Basis.IDENTITY, "accent", 0.2)
			var s := w.add_box(c + Vector3.UP * 1.1, Vector3(5.2, 0.6, 0.4), Basis(Vector3.UP, a), "hazard", 0.25)
			s.motion = WorldDef.Motion.SPIN
			s.speed = -2.3 * dir
			s.restitution = 0.8
	return w

static func _plinko(seed_value: int) -> WorldDef:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := WorldDef.new()
	w.mode = WorldDef.Mode.PLINKO
	w.seed_value = seed_value
	var hx := 32.5
	var hz := 2.7
	w.bounds = AABB(Vector3(-hx, -30, -hz), Vector3(hx * 2, 200, hz * 2))
	w.ground_y = -22.0
	w.gravity = Vector3(0, -26, 0)
	w.restitution = 0.5
	w.friction = 0.15
	w.air_drag = 0.25
	w.roll_drag = 0.1
	w.max_radius = 0.95
	w.min_radius = 0.09
	w.fill_volume = 820.0
	w.slot_scores = PLINKO_SCORES.duplicate()
	w.slot_y = 5.0
	w.kill_y = -12.0
	w.key_min = -135.0
	w.key_max = 0.0
	var zrot := Basis(Vector3.RIGHT, PI * 0.5)
	var slot_w := hx * 2.0 / w.slot_scores.size()
	for k in w.slot_scores.size() + 1:
		var x := -hx + k * slot_w
		w.add_box(Vector3(x, 4.0, 0), Vector3(0.22, 6.0, hz), Basis.IDENTITY, "accent", 0.18)
	# Peg field, offset every other row. A few rows hold spinners and bumpers instead.
	var rows := 17
	for r in rows:
		var y := 15.5 + r * 4.1
		var off := 0.0 if r % 2 == 0 else 0.5
		var special := r in [4, 9, 13]
		var n := 15
		for i in n + 1:
			var x := (i - n * 0.5 + off) * 4.33
			if absf(x) > hx - 0.8:
				continue
			if special and i % 5 == 2:
				if r == 9:
					var b := w.add_cyl(Vector3(x, y, 0), 1.25, hz, zrot, "bumper", 0.25)
					b.kick = 9.0
					b.restitution = 0.9
				else:
					for a in 2:
						var s := w.add_box(Vector3(x, y, 0), Vector3(2.0, 0.3, hz * 0.94), Basis(Vector3.BACK, a * PI * 0.5), "hazard", 0.2)
						s.motion = WorldDef.Motion.SPIN
						s.axis = Vector3.BACK
						s.speed = 2.4 * (1.0 if rng.randf() < 0.5 else -1.0) if a == 0 else w.prims[-2].speed
				continue
			if special and (i % 5 == 1 or i % 5 == 3):
				continue
			var p := w.add_cyl(Vector3(x, y, 0), 0.4, hz, zrot, "peg", 0.12)
			p.restitution = 0.65
	# Hopper: two slopes down to a mouth closed by a sliding gate.
	var top := 15.5 + rows * 4.1 + 6.0
	var mouth := 5.0
	for sg: float in [-1.0, 1.0]:
		var a := Vector2(sg * mouth, top); var b := Vector2(sg * (hx + 1.0), top + 13.0)
		var m := (a + b) * 0.5
		var ang := atan2(b.y - a.y, (b.x - a.x))
		w.add_box(Vector3(m.x, m.y, 0), Vector3((b - a).length() * 0.5, 0.35, hz), Basis(Vector3.BACK, ang), "shell", 0.2)
		# Unseen backing under the slope. Without it the weight of a big crowd squeezes small marbles through the plate.
		var down := Vector3(sin(ang), -cos(ang), 0) * signf(cos(ang))
		w.add_box(Vector3(m.x, m.y, 0) + down * 1.7, Vector3((b - a).length() * 0.5, 1.7, hz), Basis(Vector3.BACK, ang), "", 0.2)
	# Two doors carry the slopes on to a point, and slide back up underneath them.
	for sg: float in [-1.0, 1.0]:
		var u := Vector3(sg * (hx + 1.0 - mouth), 13.0, 0).normalized()
		var under := Vector3(u.y * sg, -absf(u.x), 0) * 0.62
		var long := mouth / absf(u.x) * 0.5 + 0.1
		var g := w.add_box(Vector3(sg * mouth, top, 0) - u * (long - 0.35) + under, Vector3(long, 0.24, hz), Basis(Vector3.BACK, atan2(u.y, u.x) if sg > 0.0 else atan2(-u.y, -u.x)), "hazard", 0.15)
		var back := w.add_box(g.pos - u * 0.35 + Vector3(u.y * sg, -absf(u.x), 0) * 1.3, Vector3(long + 0.35, 1.3, hz), Basis(g.quat), "", 0.15)
		for d: WorldDef.Prim in [g, back]:
			d.motion = WorldDef.Motion.GATE
			d.axis = u
			d.amp = long * 2.0 + 0.4 + (0.7 if d == back else 0.0)
			d.speed = 0.9
	w.spawn_center = Vector3(0, top + 26.0, 0)
	w.spawn_half = Vector3(20, 9, hz * 0.75)
	w.cam_hints = {"top": top}
	return w

static func _coins(seed_value: int) -> WorldDef:
	var w := WorldDef.new()
	w.mode = WorldDef.Mode.COINS
	w.seed_value = seed_value
	var hx := 17.0
	var back := -21.0
	var front := 11.0
	w.bounds = AABB(Vector3(-hx, -40, back), Vector3(hx * 2, 120, 70))
	w.ground_y = -26.0
	w.gravity = Vector3(0, -30, 0)
	w.restitution = 0.15
	w.friction = 0.5
	w.air_drag = 0.3
	w.max_radius = 0.62
	w.min_radius = 0.12
	w.fill_volume = 2100.0            # flat discs pack differently; tuned so the bed ends up a few layers deep
	w.house_coins = 5200
	w.bed_front = front - 0.5
	w.kill_y = -13.5
	w.key_min = back
	w.key_max = front + 1.0
	w.add_box(Vector3(0, -1.0, (back + front) * 0.5), Vector3(hx, 1.0, (front - back) * 0.5), Basis.IDENTITY, "bed", 0.12)
	var push := w.add_box(Vector3(0, 1.25, -15.0), Vector3(hx - 0.05, 1.25, 8.0), Basis.IDENTITY, "roller", 0.12)
	push.motion = WorldDef.Motion.SLIDE
	push.axis = Vector3.BACK
	push.amp = 3.6
	push.speed = 1.25
	push.friction = 0.6
	# The scraper stops coins riding back with the pusher, which is what feeds them onto the bed.
	# It reaches right down to the shelf: any gap lets flat coins slip under and get lost behind it.
	w.add_box(Vector3(0, 13.0, -17.5), Vector3(hx, 10.51, 0.5), Basis.IDENTITY, "shell", 0.1)
	# A glass front keeps every player on the shelf until the start, then lifts away.
	var hold := w.add_box(Vector3(0, 9.6, -6.6), Vector3(hx - 0.1, 7.0, 0.14), Basis.IDENTITY, "glass", 0.05)
	hold.motion = WorldDef.Motion.GATE
	hold.axis = Vector3.UP
	hold.amp = 16.0
	hold.speed = 0.8
	# What goes over the edge lands on a steel chute and slides back under the bed, out of sight, before it is recycled.
	var a := Vector3(0, -6.0, front + 11.0)
	var b := Vector3(0, -10.6, front - 6.0)
	var chute := w.add_box((a + b) * 0.5, Vector3(hx + 0.4, 0.3, a.distance_to(b) * 0.5), Basis(Vector3.RIGHT, -atan2(a.y - b.y, a.z - b.z)), "strut", 0.1)
	chute.friction = 0.04
	w.add_box(Vector3(0, -4.5, front + 0.05), Vector3(hx + 0.6, 2.5, 0.35), Basis.IDENTITY, "shell", 0.1)
	w.add_box(Vector3(0, -6.9, front + 11.2), Vector3(hx + 1.3, 2.6, 0.35), Basis.IDENTITY, "shell", 0.15)
	cover_bed(w)
	return w

## House coins fall across the whole bed.
static func cover_bed(w: WorldDef) -> void:
	w.spawn_center = Vector3(0, 13.0, 2.3)
	w.spawn_half = Vector3(15.5, 9.0, 7.6)

## Extra house coins so the bed is still covered when a big lobby makes every coin small.
static func bed_top_up(w: WorldDef, radius: float) -> int:
	return maxi(int(2.0 * 480.0 / (PI * radius * radius)) - w.house_coins, 0)

## Small coins travel as one solid sheet, so big lobbies get shorter, busier strokes to keep the race to the edge long.
static func pace_pusher(w: WorldDef, players: int, length: String) -> void:
	for p in w.prims:
		if p.motion == WorldDef.Motion.SLIDE:
			p.amp = 3.6 * clampf(pow(1500.0 / maxf(players, 1.0), 0.35), 0.22, 1.0)
			p.speed = {"short": 1.9, "medium": 1.35, "long": 0.95}.get(length, 1.35)

## After the start, recycled house coins drop onto the pusher shelf only.
static func begin_coin_rain(w: WorldDef) -> void:
	w.spawn_center = Vector3(0, 17.0, -12.5)
	w.spawn_half = Vector3(14.5, 5.0, 3.2)
	w.coins_split = true
