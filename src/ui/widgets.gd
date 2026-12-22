class_name Widgets
extends RefCounted
## Custom-drawn HUD pieces. They redraw from plain data, so hundreds of updates a second cost almost nothing.

## Recent joins and eliminations. Busy chats collapse into a running "+1,240 joined" line.
class Feed extends Control:
	const LIFE := 5.0
	const ROWS := 7
	var rows: Array[Dictionary] = []      ## {text, color, platform, t}
	var burst := 0
	var _burst_t := 0.0
	var _budget := 0.0

	func push(text: String, color: Color, platform := -1, other := "") -> void:
		if _budget >= 1.0:
			_budget -= 1.0
			rows.push_front({"text": text, "color": color, "platform": platform, "t": 0.0, "other": other})
			if rows.size() > ROWS:
				rows.resize(ROWS)
		else:
			burst += 1
			_burst_t = 0.0

	func clear() -> void:
		rows.clear()
		burst = 0

	## The part of the screen in use right now.
	func busy_rect() -> Rect2:
		var n := rows.size() + int(burst > 0)
		var g := get_global_rect()
		return Rect2(g.position.x, g.end.y - 46.0 * n, 560.0 if n > 0 else 0.0, 46.0 * n)

	func _process(d: float) -> void:
		if not is_visible_in_tree():
			return
		_budget = minf(_budget + d * 7.0, 5.0)
		_burst_t += d
		if _burst_t > 2.5:
			burst = 0
		for r in rows:
			r.t += d
		rows = rows.filter(func(r: Dictionary) -> bool: return r.t < LIFE)
		queue_redraw()

	func _draw() -> void:
		var f := UiKit.semi()
		var y := size.y - 44.0
		if burst > 0:
			var s := "+%s more" % ResultsStore.comma(burst)
			draw_rect(Rect2(0, y, f.get_string_size(s, 0, -1, 28).x + 28, 40), Color(UiKit.AMBER, 0.95))
			draw_string(f, Vector2(14, y + 29), s, 0, -1, 28, UiKit.INK)
			y -= 46.0
		for r in rows:
			var t: float = r.t
			var a := clampf(minf(t * 8.0, (LIFE - t) * 2.0), 0.0, 1.0)
			var x := -30.0 * (1.0 - minf(t * 8.0, 1.0))
			var w := f.get_string_size(r.text, 0, -1, 28).x + 28.0
			var ox := x
			var tag := 0.0
			if r.platform >= 0:
				tag = 12.0
			var extra: float = f.get_string_size(r.other, 0, -1, 28).x + 44.0 if r.other != "" else 0.0
			draw_rect(Rect2(ox, y, w + tag + extra, 40), Color(UiKit.INK, 0.80 * a))
			if tag > 0.0:
				draw_rect(Rect2(ox, y, tag, 40), Color(UiKit.PLATFORM[r.platform], a))
			draw_string(f, Vector2(ox + tag + 14, y + 29), r.text, 0, -1, 28, Color(r.color, a))
			if r.other != "":
				var cx := ox + tag + w + 8.0
				draw_line(Vector2(cx, y + 13), Vector2(cx + 14, y + 27), Color(UiKit.RED, a), 4.0)
				draw_line(Vector2(cx + 14, y + 13), Vector2(cx, y + 27), Color(UiKit.RED, a), 4.0)
				draw_string(f, Vector2(cx + 26, y + 29), r.other, 0, -1, 28, Color(UiKit.MUTED, a))
			y -= 46.0

## Live standings. Rows glide to their new position when the order changes.
class Standings extends Control:
	signal picked(slot: int)
	const ROW := 46.0
	var title := "LEADERS"
	var rows: Array[Dictionary] = []      ## {slot, place, name, platform, color, value, done}
	var spotlight := -1
	var _y := {}

	func set_rows(r: Array[Dictionary]) -> void:
		rows = r

	func _process(d: float) -> void:
		if not is_visible_in_tree():
			return
		var keep := {}
		for i in rows.size():
			var s: int = rows[i].slot
			var target := i * ROW
			keep[s] = lerpf(_y.get(s, target + 26.0), target, 1.0 - exp(-d * 20.0))
		_y = keep
		queue_redraw()

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			var i := int(((e as InputEventMouseButton).position.y - 52.0) / ROW)
			if i >= 0 and i < rows.size():
				picked.emit(rows[i].slot)
				accept_event()

	func _draw() -> void:
		if rows.is_empty():
			return
		var f := UiKit.semi()
		var hv := UiKit.heavy()
		draw_rect(Rect2(0, 0, size.x, 46), Color(UiKit.AMBER, 0.97))
		draw_string(hv, Vector2(16, 34), title, 0, -1, 30, UiKit.INK)
		draw_rect(Rect2(0, 46, size.x, rows.size() * ROW + 6), Color(UiKit.INK, 0.55))
		for k in range(rows.size() - 1, -1, -1):   # better places draw last, so a rising row slides over the one it passes
			var r := rows[k]
			var y: float = 49.0 + float(_y.get(r.slot, 0.0))
			var still := absf(y - 49.0 - k * ROW) < 1.0
			draw_rect(Rect2(0, y, size.x, ROW), Color(UiKit.INK, 0.86 if still else 1.0))   # solid while it slides over another name
			if r.slot == spotlight:
				draw_rect(Rect2(0, y, size.x, ROW), Color(1, 1, 1, 0.14))
			draw_rect(Rect2(0, y + 5, 7, ROW - 10), UiKit.PLATFORM[r.platform])
			draw_string(hv, Vector2(12, y + 33), str(r.place), HORIZONTAL_ALIGNMENT_RIGHT, 44, 30, UiKit.AMBER if r.done else UiKit.MUTED)
			draw_circle(Vector2(76, y + ROW * 0.5), 10.0, r.color)
			var vw := f.get_string_size(r.value, 0, -1, 25).x
			_clipped(f, Vector2(98, y + 32), r.name, size.x - 98 - vw - 26, 28, UiKit.TEXT)
			draw_string(f, Vector2(size.x - vw - 14, y + 31), r.value, 0, -1, 25, UiKit.MUTED)

	func _clipped(f: Font, at: Vector2, s: String, w: float, sz: int, c: Color) -> void:
		var line := TextLine.new()
		line.add_string(s, f, sz)
		line.width = w
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.draw(get_canvas_item(), at - Vector2(0, line.get_line_ascent()), c)

## Names floating over marbles. A name that appears stays put over its marble long enough to be read, fades in and out,
## and is only shown while the marble can actually be seen.
class NameTags extends Control:
	const MAX_MINOR := 9
	const MAX_MAJOR := 4
	const MIN_LIFE := 1.6
	const STAY := 4.0                     ## a name keeps its place this long, whoever else would qualify by then
	var cam: Director
	var tags: Array[Dictionary] = []      ## latest report: {slot, pos, vel, name, place, spot, minor}
	var watched := {}                     ## slot -> {pos, vel} for the names on screen, also when nothing else reports them
	var _left := {}                       ## slot -> seconds until it may have a name again, so names do not blink
	var cuts := 0
	var keep_out: Array[Control] = []     ## panels names must not run underneath
	var age := 0.0
	var radius := 0.5
	var _live := {}                       ## slot -> name on screen
	var _first := -1                      ## who wears the leader's colour, changed only once it has settled
	var _first_t := 0.0
	var _eye := Transform3D()             ## where the camera was last frame, to notice a cut
	var _drift := Vector3.ZERO            ## how fast the camera itself is moving
	var banner := Rect2()                 ## the big announcement, while there is one

	class Tag:
		var name := ""
		var pos := Vector3.ZERO
		var vel := Vector3.ZERO
		var minor := true
		var spot := false
		var rank := 9
		var a := 0.0
		var life := 0.0
		var lost := 0.0                   # seconds since it was last reported, hidden or crowded out
		var seen := true
		var look_t := 0.0
		var at := Vector2.ZERO
		var rect := Rect2()
		var lift := 0.0                   # pixels above its marble, to clear another name
		var swap_t := 0.0                 # how long it has been reported at the other size
		var show := false
		var why := ""                     # what took it off the screen, for the test that watches names

	func clear() -> void:
		_live.clear()
		tags = []

	func on_screen() -> PackedInt32Array:
		return PackedInt32Array(_live.keys())

	func _process(d: float) -> void:
		if not is_visible_in_tree() or cam == null:
			_live.clear()
			return
		var eye := cam.global_transform
		if eye.origin.distance_to(_eye.origin) > 6.0 or eye.basis.z.dot(_eye.basis.z) < 0.9:   # a new shot starts with fresh names
			_live.clear()
			_left.clear()
			cuts += 1
			_drift = Vector3.ZERO
		else:
			_drift = _drift.lerp((eye.origin - _eye.origin) / maxf(d, 0.001), 1.0 - exp(-d * 6.0))
		_eye = eye
		var now := {}
		for t in tags:
			if not now.has(t.slot):               # leaders come first, and may be reported again as someone nearby
				now[t.slot] = t
			if t.place == 1 and not t.spot:
				_first_t = _first_t + d if t.slot != _first else 0.0
				if _first_t > 0.7 or not now.has(_first) and not _live.has(_first):
					_first = t.slot
					_first_t = 0.0
		for slot: int in _live.keys():
			var g: Tag = _live[slot]
			if now.has(slot) or watched.has(slot):
				var t: Dictionary = now[slot] if now.has(slot) else {"pos": watched[slot].pos, "vel": watched[slot].vel, "place": 0, "spot": false, "minor": true}
				var to: Vector3 = t.pos + t.vel * age
				g.pos = to if g.pos.distance_to(to) > 4.0 else (g.pos + t.vel * d).lerp(to, 1.0 - exp(-d * 14.0))
				g.vel = t.vel
				g.swap_t = g.swap_t + d if t.get("minor", false) != g.minor else 0.0
				if g.swap_t > 1.0:                # someone at the edge of the lead group must not flicker between two sizes
					g.minor = not g.minor
				g.spot = t.spot
				g.rank = 0 if t.spot else (int(t.place) if t.place > 0 else 9)
				if now.has(slot) or g.life < STAY:
					g.lost = maxf(g.lost - d * 2.0, 0.0)
				else:
					g.lost += d
			else:
				g.pos += g.vel * d
				g.lost += d * 1.5
		for slot: int in _left.keys():
			_left[slot] -= d
			if _left[slot] <= 0.0:
				_left.erase(slot)
		for slot: int in now:
			if not _live.has(slot) and (not _left.has(slot) or now[slot].spot):
				_admit(slot, now[slot])
		_settle(d)
		queue_redraw()

	func _measure(g: Tag) -> bool:
		var world := g.pos + Vector3.UP * (radius * 1.5 + 0.25)
		if cam.is_position_behind(world):
			return false
		g.at = cam.unproject_position(world)
		var w := UiKit.bold().get_string_size(g.name, 0, -1, _size_of(g)).x + 22
		g.rect = Rect2(clampf(g.at.x - w * 0.5, 8.0, maxf(size.x - w - 8.0, 8.0)), g.at.y - _size_of(g) - 21 - g.lift, w, _size_of(g) + 11)
		if cam.global_position.distance_to(world) > (80.0 if g.minor else 170.0) or not Rect2(Vector2.ZERO, size).grow(-10.0).has_point(g.at) or g.rect.position.y < 6.0:
			return false
		return not _covered(g.rect)

	func _covered(r: Rect2) -> bool:
		if banner.has_area() and banner.intersects(r):
			return true
		for c in keep_out:
			if c.is_visible_in_tree() and (c.busy_rect() if c is Feed else c.get_global_rect()).grow(4.0).intersects(r):
				return true
		return false

	func _size_of(g: Tag) -> int:
		return 25 if g.minor else 33

	## A newcomer only gets a name if there is room, it can be seen, and it is slow enough on screen to be read.
	func _admit(slot: int, t: Dictionary) -> void:
		var minor: bool = t.get("minor", false)
		if not t.spot and slot != _first and _live.values().filter(func(x: Tag) -> bool: return x.minor == minor).size() >= (MAX_MINOR if minor else MAX_MAJOR):
			return
		var g := Tag.new()
		g.name = t.name
		g.pos = t.pos + t.vel * age
		g.vel = t.vel
		g.minor = minor
		g.spot = t.spot
		if not _measure(g):
			return
		var taken: Array[Rect2] = []
		for o: Tag in _live.values():
			taken.append(o.rect.grow(16.0) if minor else o.rect)
		var up := _room(g.rect, taken, g)
		if up > (0.0 if minor else 150.0):
			return
		if slot != _first and not g.spot:         # not worth starting to read if it is about to leave the picture
			for ahead: float in ([0.4, 0.8, 1.3, 1.8] if minor else [0.4, 0.8]):
				var soon: Vector3 = g.pos + (g.vel - _drift) * ahead
				if cam.is_position_behind(soon):
					return
				var there := cam.unproject_position(soon)
				if there.distance_to(g.at) > 800.0 * ahead or not Rect2(Vector2.ZERO, size).grow(-50.0).has_point(there) or _covered(Rect2(g.rect.position + there - g.at, g.rect.size)):
					return
		if not cam.sees(cam.global_position, g.pos + Vector3.UP * radius):
			return
		_live[slot] = g

	## Who gives way when names cross: small ones before large ones, newer ones before older ones. Not by place, which changes all the time.
	func _before(x: Tag, y: Tag) -> bool:
		if x.spot != y.spot:
			return x.spot
		if x.minor != y.minor:
			return y.minor
		return x.life > y.life

	## How far above its marble a name has to go to be clear of `used`. INF when there is no room near enough.
	func _room(base: Rect2, used: Array[Rect2], g: Tag) -> float:
		var up := 0.0
		for tries in 7:
			var r := Rect2(base.position - Vector2(0, up), base.size)
			var next := up
			for u in used:
				if u.grow_individual(14.0, 0.0, 14.0, 0.0).intersects(r) if g.lift > 8.0 else u.intersects(r):
					next = maxf(next, base.end.y - u.position.y + 4.0)
			if next == up:
				return INF if up > (90.0 if g.minor else 150.0) or _covered(r) else up
			up = next
		return INF

	func _settle(d: float) -> void:
		var order := _live.keys()
		order.sort_custom(func(x: int, y: int) -> bool: return _before(_live[x], _live[y]))
		var used: Array[Rect2] = []
		var majors := 0
		for slot: int in order:
			var g: Tag = _live[slot]
			g.life += d
			g.look_t -= d
			if g.look_t <= 0.0:
				g.look_t = randf_range(0.08, 0.14)
				g.seen = cam.sees(cam.global_position, g.pos + Vector3.UP * radius)
			var on := _measure(g)
			# Names that cross stack up: the one giving way moves above the other, and a stem keeps it tied to its marble.
			var base := Rect2(g.rect.position + Vector2(0, g.lift), g.rect.size)
			var want := _room(base, used, g)
			var clash := is_inf(want)
			if not clash:
				g.lift = want if g.a <= 0.0 else lerpf(g.lift, want, 1.0 - exp(-d * 22.0))
				g.rect.position.y = base.position.y - g.lift
			if not g.minor and not g.spot:
				majors += 1
			if (clash and not g.spot) or not g.seen or (not g.minor and g.rank > 3 and g.life > 2.5 and majors > 1):
				g.lost += d * (8.0 if clash else 1.5)
			var was := g.show
			g.show = on and g.lost < (0.5 if g.life < MIN_LIFE else 0.25)
			if was and not g.show:
				g.why = "edge" if not on else ("clash" if clash else ("hidden" if not g.seen else ("outranked" if tags.any(func(t: Dictionary) -> bool: return t.slot == slot) else "not reported")))
				if g.minor: g.why += " (small)"
			g.a = move_toward(g.a, 1.0 if g.show else 0.0, d * (6.0 if g.show else 5.0))
			if g.show and not clash:
				used.append(Rect2(base.position - Vector2(0, want), base.size))
			if cam.is_position_behind(g.pos) or (g.a <= 0.0 and not g.show):
				_left[slot] = 1.5
				_live.erase(slot)

	func _draw() -> void:
		var f := UiKit.bold()
		var order := _live.keys()
		order.sort_custom(func(x: int, y: int) -> bool: return _before(_live[y], _live[x]))
		for slot: int in order:
			var g: Tag = _live[slot]
			var amber := g.spot or (slot == _first and not g.minor)
			var bg := UiKit.AMBER if amber else Color(UiKit.INK, 0.72 if g.minor else 0.88)
			bg.a *= g.a
			draw_rect(g.rect, bg)
			draw_colored_polygon(PackedVector2Array([Vector2(g.at.x - 7, g.rect.end.y), Vector2(g.at.x + 7, g.rect.end.y), Vector2(g.at.x, g.rect.end.y + 9)]), bg)
			if g.lift > 6.0:
				draw_line(Vector2(g.at.x, g.rect.end.y + 8), g.at, bg, 3.0)
			draw_string(f, Vector2(g.rect.position.x + 11, g.rect.end.y - 10), g.name, 0, -1, _size_of(g), Color(UiKit.INK if amber else UiKit.TEXT, g.a))

## Course map: sections, gates and where the field is.
class Progress extends Control:
	var world: WorldDef
	var lead := 0.0
	var tail := 0.0
	var gates_closed := 0
	var _shown := 0.0

	func _process(d: float) -> void:
		if is_visible_in_tree():
			_shown = lerpf(_shown, lead, 1.0 - exp(-d * 6.0)) if lead >= _shown - 60.0 else lead
			queue_redraw()

	func section() -> String:
		for s in world.sections:
			if _shown >= s.s0 and _shown < s.s1:
				return s.name
		return ""

	func _draw() -> void:
		if world == null or not world.is_track():
			return
		var f := UiKit.bold()
		var w := size.x
		var end := world.finish_s
		draw_rect(Rect2(-22, -12, w + 44, 88), Color(UiKit.INK, 0.62))
		draw_string(f, Vector2(0, 26), section().to_upper(), 0, -1, 30, UiKit.TEXT)
		var left := "%d m to go" % maxi(int(end - _shown), 0)
		draw_string(f, Vector2(w - f.get_string_size(left, 0, -1, 30).x, 26), left, 0, -1, 30, UiKit.TEXT)
		var y := 48.0
		draw_rect(Rect2(0, y, w, 12), Color(UiKit.INK, 0.85))
		var x0 := clampf(tail / end, 0.0, 1.0) * w
		var x1 := clampf(_shown / end, 0.0, 1.0) * w
		draw_rect(Rect2(x0, y, maxf(x1 - x0, 2.0), 12), UiKit.AMBER)
		for s in world.sections:
			if s.s0 > 0:
				draw_rect(Rect2(s.s0 / end * w - 1, y, 2, 12), Color(UiKit.INK, 0.9))
		for i in world.gates.size():
			var gx := world.gates[i] / end * w
			draw_rect(Rect2(gx - 4, y - 7, 8, 26), UiKit.RED if i < gates_closed else UiKit.GREEN)
		draw_circle(Vector2(x1, y + 6), 12.0, UiKit.TEXT)
		draw_circle(Vector2(x1, y + 6), 8.0, UiKit.AMBER)

class Fade extends ColorRect:
	func _init() -> void:
		color = UiKit.INK
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
