class_name WorldVisual
extends Node3D
## Builds everything you see of a level from its WorldDef. Static obstacles are batched into
## MultiMeshes; moving ones are nodes posed with the same maths the GPU uses.

const CHUNK := 48
const HEADER := 9.3                       ## height above the floor where an arch's sign begins

var def: WorldDef
var stage: Stage
var _moving: Array = []                   ## [prim, node]
var _gate_strips: Array[Dictionary] = []  ## knockout arches: {mat, label, shutter}
var _shutters: Array[Dictionary] = []     ## roller shutters inside arches: {slats, open, prim}
var _solid := StaticBody3D.new()          ## what blocks the camera's view; marbles never touch it
var _solid_moving: Array = []             ## [prim, body]
var _last_t := -1.0

func build(d: WorldDef, s: Stage) -> void:
	def = d
	stage = s
	add_child(_solid)
	# Thousands of flat metal discs all lie at the same angle, so they would all flash white in the sun together.
	stage.sun.light_specular = 0.2 if def.mode == WorldDef.Mode.COINS else 1.0
	if def.is_track():
		_build_track()
		_build_ends()
		_build_supports()
		_build_arches()
	match def.mode:
		WorldDef.Mode.DEATHMATCH: _dress_arena()
		WorldDef.Mode.PLINKO: _dress_plinko()
		WorldDef.Mode.COINS: _dress_coins()
	_build_prims()
	_build_ground()

func pose(t: float) -> void:
	for m: Array in _moving:
		(m[1] as Node3D).transform = (m[0] as WorldDef.Prim).xform_at(t)
	for m: Array in _solid_moving:
		(m[1] as StaticBody3D).transform = (m[0] as WorldDef.Prim).xform_at(t)
	if _glass != null:
		_glass.visible = t < 0.9                 # lifted clear by then
	var dt := clampf(t - _last_t, 0.0, 0.1)
	_last_t = t
	for sh in _shutters:
		if sh.prim != null:
			_set_shutter(sh, sh.prim.xform_at(t).origin.distance_to(sh.prim.pos))
		else:                                    # knockout gates drop shut
			sh.open = maxf(sh.open - dt * 26.0, 0.0) if sh.shut else HEADER
			_set_shutter(sh, sh.open)

## Slats ride up behind the sign and disappear into it.
func _set_shutter(sh: Dictionary, lift: float) -> void:
	for s: Array in sh.slats:
		var y: float = s[1] + lift
		(s[0] as Node3D).position.y = y
		(s[0] as Node3D).visible = y < HEADER

func set_gate_state(i: int, survivors_text: String, closed: bool) -> void:
	if i >= _gate_strips.size():
		return
	var g := _gate_strips[i]
	for l: Label3D in g.label:
		l.text = survivors_text
	g.shutter.shut = closed
	var c := Color(1.0, 0.06, 0.04) if closed else Color(0.15, 1.0, 0.35)
	(g.mat as StandardMaterial3D).emission = c

# --- track -----------------------------------------------------------------------------------------

func _build_track() -> void:
	var n := def.track_pos.size()
	for a in range(0, n - 1, CHUNK):
		var b := mini(a + CHUNK, n - 1)
		var mesh := ArrayMesh.new()
		_sweep(mesh, a, b, _inner_profile, "floor")
		_sweep(mesh, a, b, _rim_profile.bind(-1.0), "rim")
		_sweep(mesh, a, b, _rim_profile.bind(1.0), "rim")
		_sweep(mesh, a, b, _shell_profile, "shell")
		_solid_strip(a, b)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		add_child(mi)

## Each profile returns [points, normals, u coordinates] in (right, up) space for sample k.
func _inner_profile(k: int) -> Array:
	var hw := def.track_hw[k]; var rc := def.track_rc[k]; var wall := maxf(def.track_wall[k], rc + 0.05)
	var p := PackedVector2Array(); var nn := PackedVector2Array(); var u := PackedFloat32Array()
	p.append(Vector2(-hw, wall)); nn.append(Vector2(1, 0))
	for i in 9:
		var a := PI * 0.5 * i / 8.0
		p.append(Vector2(-hw + rc - cos(a) * rc, rc - sin(a) * rc)); nn.append(Vector2(cos(a), sin(a)))
	for i in 9:
		var a := PI * 0.5 * (1.0 - i / 8.0)
		p.append(Vector2(hw - rc + cos(a) * rc, rc - sin(a) * rc)); nn.append(Vector2(-cos(a), sin(a)))
	p.append(Vector2(hw, wall)); nn.append(Vector2(-1, 0))
	for i in p.size():
		u.append(p[i].x + signf(p[i].x) * p[i].y)
	return [p, nn, u]

func _rim_profile(k: int, side: float) -> Array:
	var hw := def.track_hw[k]; var wall := maxf(def.track_wall[k], def.track_rc[k] + 0.05)
	var p := PackedVector2Array(); var nn := PackedVector2Array(); var u := PackedFloat32Array()
	for i in 9:   # half-round bead along the top of the wall
		var a := PI * i / 8.0
		var x := -cos(a) * 0.26
		p.append(Vector2(side * hw + side * 0.22 + x, wall + sin(a) * 0.24)); nn.append(Vector2(-cos(a), sin(a)))
		u.append(x)
	return [p, nn, u]

func _shell_profile(k: int) -> Array:
	var hw := def.track_hw[k] + 0.45; var wall := maxf(def.track_wall[k], def.track_rc[k] + 0.05)
	var rc := minf(def.track_rc[k] + 0.45, hw)
	var p := PackedVector2Array(); var nn := PackedVector2Array(); var u := PackedFloat32Array()
	p.append(Vector2(hw, wall)); nn.append(Vector2(1, 0))
	for i in 7:
		var a := PI * 0.5 * i / 6.0
		p.append(Vector2(hw - rc + cos(a) * rc, rc - 0.45 - sin(a) * rc)); nn.append(Vector2(cos(a), -sin(a)))
	for i in 7:
		var a := PI * 0.5 * (1.0 - i / 6.0)
		p.append(Vector2(-hw + rc - cos(a) * rc, rc - 0.45 - sin(a) * rc)); nn.append(Vector2(-cos(a), -sin(a)))
	p.append(Vector2(-hw, wall)); nn.append(Vector2(-1, 0))
	for i in p.size():
		u.append(p[i].x)
	return [p, nn, u]

func _sweep(mesh: ArrayMesh, a: int, b: int, profile: Callable, slot: String) -> void:
	var pos := PackedVector3Array(); var nor := PackedVector3Array(); var tan := PackedFloat32Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var m := 0
	for k in range(a, b + 1):
		var prof: Array = profile.call(k)
		var pts: PackedVector2Array = prof[0]
		m = pts.size()
		var c := def.track_pos[k]; var r := def.track_right[k]; var up := def.track_up[k]
		var fwd := up.cross(r)
		for i in m:
			var nv: Vector2 = prof[1][i]
			pos.append(c + r * pts[i].x + up * pts[i].y)
			nor.append(r * nv.x + up * nv.y)
			uv.append(Vector2(k, prof[2][i]))
			tan.append_array([fwd.x, fwd.y, fwd.z, 1.0])
	for k in b - a:
		for i in m - 1:
			var o := k * m + i
			idx.append_array([o, o + 1, o + m, o + 1, o + m + 1, o + m])
	# Winding depends on which way the profile runs; make the first face agree with its normal.
	var fn := (pos[idx[1]] - pos[idx[0]]).cross(pos[idx[2]] - pos[idx[0]])
	if fn.dot(nor[idx[0]] + nor[idx[1]]) > 0.0:
		for i in range(0, idx.size(), 3):
			var t := idx[i + 1]; idx[i + 1] = idx[i + 2]; idx[i + 2] = t
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos; arr[Mesh.ARRAY_NORMAL] = nor; arr[Mesh.ARRAY_TANGENT] = tan
	arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(mesh.get_surface_count() - 1, stage.material(slot))

## A coarse copy of the channel for the camera's line-of-sight checks.
func _solid_strip(a: int, b: int) -> void:
	var rings: Array[PackedVector3Array] = []
	for k in range(a, b + 1, 3):
		var j := mini(k, b)
		var pts: PackedVector2Array = _inner_profile(j)[0]
		var ring := PackedVector3Array()
		for i: int in [0, 1, 5, 9, 10, 14, 18, 19]:
			ring.append(def.track_pos[j] + def.track_right[j] * pts[i].x + def.track_up[j] * pts[i].y)
		rings.append(ring)
	var f := PackedVector3Array()
	for r in rings.size() - 1:
		for i in 7:
			f.append_array([rings[r][i], rings[r][i + 1], rings[r + 1][i], rings[r][i + 1], rings[r + 1][i + 1], rings[r + 1][i]])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(f)
	_add_solid(_solid, shape, Transform3D.IDENTITY)

func _add_solid(body: StaticBody3D, shape: Shape3D, xf: Transform3D) -> void:
	var c := CollisionShape3D.new()
	c.shape = shape
	c.transform = xf
	body.add_child(c)

func _solid_box(xf: Transform3D, half: Vector3) -> void:
	var b := BoxShape3D.new()
	b.size = half * 2.0
	_add_solid(_solid, b, xf)

## A flat panel filling the channel's cross-section.
func _cap(k: int, slot: String) -> void:
	var prof: Array = _shell_profile(k)
	var pts: PackedVector2Array = prof[0]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := def.track_pos[k]; var r := def.track_right[k]; var up := def.track_up[k]
	var fwd := up.cross(r)
	for side: float in [1.0, -1.0]:
		for i in pts.size():
			var tri := [Vector2(0, def.track_wall[k] * 0.6), pts[i], pts[(i + 1) % pts.size()]]
			if side < 0.0: tri.reverse()
			for p: Vector2 in tri:
				st.set_normal(fwd * side)
				st.set_tangent(Plane(r, 1.0))
				st.set_uv(p)
				st.add_vertex(o + r * p.x + up * p.y + fwd * side * 0.2)
	_mesh(st.commit(), stage.material(slot))

## Close both ends of the run: a back wall behind the grid, and a garage the marbles roll into after the finish.
func _build_ends() -> void:
	_cap(0, "shell")
	var last := def.track_pos.size() - 1
	var from := last - 16
	var mesh := ArrayMesh.new()
	_sweep(mesh, from, last, _roof_profile.bind(0.0), "shell")
	_sweep(mesh, from, last, _roof_profile.bind(-0.5), "void")
	_mesh(mesh, null)
	var lip := ArrayMesh.new()
	_sweep(lip, from - 1, from, _roof_profile.bind(0.12), "rim")
	_mesh(lip, null)
	var t := def.track_xform(last)
	var hw := def.track_hw[last]
	_box(self, Vector3.ZERO, Vector3(hw + 0.5, 6.4, 0.2), stage.material("void")).transform = t * Transform3D(Basis.IDENTITY, Vector3(0, 4.4, 0))
	_box(self, Vector3.ZERO, Vector3(hw + 0.6, 6.5, 0.2), stage.material("shell")).transform = t * Transform3D(Basis.IDENTITY, Vector3(0, 4.4, -0.45))

func _roof_profile(k: int, grow: float) -> Array:
	var hw := def.track_hw[k] + 0.45 + grow; var y := maxf(def.track_wall[k], def.track_rc[k] + 0.05)
	var p := PackedVector2Array(); var nn := PackedVector2Array(); var u := PackedFloat32Array()
	for i in 17:
		var a := PI * i / 16.0
		p.append(Vector2(cos(a) * hw, y + sin(a) * (5.0 + grow)))
		nn.append(Vector2(cos(a), sin(a)).normalized() * (1.0 if grow > -0.1 else -1.0))
		u.append(a * hw)
	return [p, nn, u]

## A cross-beam under the track carried by two columns, every so often.
func _build_supports() -> void:
	var cols: Array[Transform3D] = []; var feet: Array[Transform3D] = []; var collars: Array[Transform3D] = []
	var n := def.track_pos.size()
	for k in range(8, n - 4, 26):
		var t := def.track_xform(k)
		var hw := def.track_hw[k]
		var tops: Array[Vector3] = []
		for side: float in [-1.0, 1.0]:
			var q := t * Vector3(side * (hw + 0.2), -1.0, 0)
			var clear := true
			for j in range(0, n, 3):             # never stab through a lower part of the run
				if absi(j - k) > 14 and def.track_pos[j].y < q.y + 1.0:
					var dx := def.track_pos[j].x - q.x; var dz := def.track_pos[j].z - q.z
					if dx * dx + dz * dz < pow(def.track_hw[j] + 2.0, 2.0):
						clear = false
						break
			if clear:
				tops.append(q)
		if tops.is_empty():
			continue
		_box(self, Vector3.ZERO, Vector3(hw + 0.75, 0.3, 0.42), stage.material("strut")).transform = t * Transform3D(Basis.IDENTITY, Vector3(0, -0.85, 0))
		for q in tops:
			var h := q.y - def.ground_y
			cols.append(Transform3D(Basis.from_scale(Vector3(1, h, 1)), Vector3(q.x, def.ground_y + h * 0.5, q.z)))
			feet.append(Transform3D(Basis.IDENTITY, Vector3(q.x, def.ground_y + 0.25, q.z)))
			collars.append(Transform3D(Basis.IDENTITY, Vector3(q.x, q.y - 0.55, q.z)))
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.34; cyl.bottom_radius = 0.34; cyl.height = 1.0; cyl.radial_segments = 20; cyl.rings = 1
	_multi(cyl, stage.material("strut"), cols)
	_multi(MeshKit.rounded_cylinder(1.1, 0.25, 0.1, 28), stage.material("strut"), feet)
	_multi(MeshKit.rounded_cylinder(0.52, 0.22, 0.08, 24), stage.material("roller"), collars)

func _build_arches() -> void:
	var gate: WorldDef.Prim = null
	for p in def.prims:
		if p.motion == WorldDef.Motion.GATE:
			gate = p
	var start := _arch(TrackBuilder.GATE_S, "START", stage.material("glow"))
	_shutter(start.root, TrackBuilder.GATE_S, gate)
	for g in def.gates.size():
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.BLACK
		mat.emission_enabled = true
		mat.emission = Color(0.15, 1.0, 0.35)
		mat.emission_energy_multiplier = 4.0
		var a := _arch(def.gates[g], "GATE %d" % (g + 1), mat)
		_gate_strips.append({"mat": mat, "label": a.labels, "shutter": _shutter(a.root, def.gates[g], null)})
	_arch(def.finish_s, "FINISH", stage.material("glow2"))
	_checker(def.finish_s)

## Two truss towers joined under the track, carrying a framed sign with lamps. Returns {root, labels}.
func _arch(s: float, text: String, strip: Material) -> Dictionary:
	var t := def.track_xform(s)
	var hw := def.track_hw[int(s)] + 1.35
	var root := Node3D.new()
	root.transform = t
	add_child(root)
	var frame := stage.material("strut")
	var low := -1.4
	var top := HEADER + 2.6
	var rungs: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		for dx: float in [-0.42, 0.42]:
			for dz: float in [-0.42, 0.42]:
				_tube(root, Vector3(side * hw + dx, low, dz), Vector3(side * hw + dx, top, dz), 0.11, frame)
		var n := 9
		for i in n:                              # zigzag bracing on all four faces
			var y0 := lerpf(low, HEADER, float(i) / n); var y1 := lerpf(low, HEADER, float(i + 1) / n)
			var sg := 1.0 if i % 2 == 0 else -1.0
			for e: float in [-0.42, 0.42]:
				rungs.append(_span(Vector3(side * hw - 0.42 * sg, y0, e), Vector3(side * hw + 0.42 * sg, y1, e)))
				rungs.append(_span(Vector3(side * hw + e, y0, -0.42 * sg), Vector3(side * hw + e, y1, 0.42 * sg)))
		_box(root, Vector3(side * (hw - 0.62), HEADER * 0.5 + 0.2, 0.0), Vector3(0.06, HEADER * 0.5 - 0.5, 0.14), strip)
		_solid_box(t * Transform3D(Basis.IDENTITY, Vector3(side * hw, (low + top) * 0.5, 0)), Vector3(0.55, (top - low) * 0.5, 0.55))
	var rung := CylinderMesh.new()
	rung.top_radius = 0.055; rung.bottom_radius = 0.055; rung.height = 1.0; rung.radial_segments = 8; rung.rings = 1
	_multi(rung, frame, rungs, root)
	_box(root, Vector3(0, low, 0), Vector3(hw + 0.6, 0.28, 0.5), frame)
	# The sign: a panel in the scene's own material, brass edges, dark face for the text and a row of lamps.
	var mid := HEADER + 1.35
	_box(root, Vector3(0, mid, 0), Vector3(hw + 0.75, 1.35, 0.62), stage.material("shell"))
	_solid_box(t * Transform3D(Basis.IDENTITY, Vector3(0, mid, 0)), Vector3(hw + 0.75, 1.4, 0.7))
	_box(root, Vector3(0, HEADER - 0.08, 0), Vector3(hw - 0.55, 0.06, 0.14), strip)
	var lamps: Array[Transform3D] = []
	var labels: Array[Label3D] = []
	for face: float in [1.0, -1.0]:
		for y: float in [-1.28, 1.28]:
			_tube(root, Vector3(-hw - 0.75, mid + y, face * 0.62), Vector3(hw + 0.75, mid + y, face * 0.62), 0.1, stage.material("rim"))
		for x: float in [-hw - 0.72, hw + 0.72]:
			_tube(root, Vector3(x, mid - 1.28, face * 0.62), Vector3(x, mid + 1.28, face * 0.62), 0.1, stage.material("rim"))
		var w := clampf(text.length() * 0.62 + 1.6, 4.4, hw - 0.6)
		_box(root, Vector3(0, mid, face * 0.62), Vector3(w, 0.98, 0.05), stage.material("gate"))
		var count := int((hw + 0.2 - w) / 0.95)
		for i in count:
			for side: float in [-1.0, 1.0]:
				for y: float in [-0.62, 0.0, 0.62]:
					lamps.append(Transform3D(Basis.IDENTITY, Vector3(side * (w + 0.6 + i * 0.95), mid + y, face * 0.66)))
		var lbl := Label3D.new()
		lbl.text = text
		lbl.font = load("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
		lbl.font_size = 200
		lbl.pixel_size = 0.0086
		lbl.outline_size = 0
		lbl.modulate = Color(1.7, 1.65, 1.55)
		lbl.position = Vector3(0, mid + 0.02, face * 0.69)
		lbl.rotation.y = 0.0 if face > 0.0 else PI
		root.add_child(lbl)
		labels.append(lbl)
	_multi(MeshKit.icosphere(2), stage.material("lamp"), lamps, root, 0.13)
	return {"root": root, "labels": labels}

## Horizontal slats cut to the shape of the channel.
func _shutter(root: Node3D, s: float, prim: WorldDef.Prim) -> Dictionary:
	var k := int(s)
	var hw := def.track_hw[k]; var rc := def.track_rc[k]
	var slats := []
	var y := 0.24
	while y < HEADER - 0.3:
		var x := hw - 0.12 if y >= rc else hw - rc + sqrt(maxf(rc * rc - (rc - y + 0.18) * (rc - y + 0.18), 0.0)) - 0.12
		var mi := _box(root, Vector3(0, y, 0), Vector3(x, 0.17, 0.09), stage.material("hazard" if slats.is_empty() else "roller"))
		slats.append([mi, y])
		y += 0.42
	var sh := {"slats": slats, "open": HEADER, "prim": prim, "shut": false}
	_shutters.append(sh)
	return sh

func _span(a: Vector3, b: Vector3) -> Transform3D:
	var d := b - a
	var up := d.normalized()
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP).normalized()
	return Transform3D(Basis(side, d, side.cross(up)), (a + b) * 0.5)

func _tube(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r; c.bottom_radius = r; c.height = a.distance_to(b); c.radial_segments = 12; c.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = mat
	mi.transform = _span(a, b).orthonormalized()
	parent.add_child(mi)

func _checker(s: float) -> void:
	var t := def.track_xform(s)
	var hw := def.track_hw[int(s)] - def.track_rc[int(s)] * 0.6
	var white: Array[Transform3D] = []; var black: Array[Transform3D] = []
	var n := 14
	for i in n:
		for j in 3:
			var x := lerpf(-hw, hw, (i + 0.5) / n)
			var xf := t * Transform3D(Basis.from_scale(Vector3(hw * 2.0 / n, 1, 0.9)), Vector3(x, 0.012, (j - 1) * 0.9))
			(white if (i + j) % 2 == 0 else black).append(xf)
	var q := PlaneMesh.new()
	q.size = Vector2.ONE
	for pair: Array in [[white, Color(0.92, 0.92, 0.9)], [black, Color(0.02, 0.02, 0.025)]]:
		var m := StandardMaterial3D.new()
		m.albedo_color = pair[1]
		m.roughness = 0.35
		_multi(q, m, pair[0])

# --- obstacles -------------------------------------------------------------------------------------

func _build_prims() -> void:
	var batches := {}
	var cache := {}
	for p in def.prims:
		if p.mat == "":
			continue
		_solid_prim(p)
		if p.shape == WorldDef.Shape.ZONE:
			_chevrons(p)
			continue
		if p.mat == "bumper":
			_bumper_ring(p)
		var key := "%d|%s|%.3f" % [p.shape, p.half.snappedf(0.001), p.rounding]
		if not cache.has(key):
			cache[key] = _prim_mesh(p)
		if p.motion == WorldDef.Motion.STATIC:
			var bk := key + p.mat
			if not batches.has(bk):
				batches[bk] = {"mesh": cache[key], "mat": p.mat, "xf": [] as Array[Transform3D]}
			batches[bk].xf.append(p.xform_at(0.0))
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = cache[key]
			mi.material_override = _object_material(p.mat)
			add_child(mi)
			if p.arm > 0.0:
				_box(mi, Vector3(0, p.half.y + p.arm * 0.5 - 0.2, 0), Vector3(0.16, p.arm * 0.5, 0.16), stage.material("gate"))
				_hammer_frame(p)
			_moving.append([p, mi])
			_dress_moving(p, mi)
	for b: Dictionary in batches.values():
		_multi(b.mesh, stage.material(b.mat), b.xf)
	pose(-1.0)

func _solid_prim(p: WorldDef.Prim) -> void:
	if p.shape == WorldDef.Shape.ZONE or p.mat == "glass":
		return
	var shape: Shape3D
	match p.shape:
		WorldDef.Shape.CYL:
			shape = CylinderShape3D.new()
			shape.radius = p.half.x; shape.height = p.half.y * 2.0
		WorldDef.Shape.SPHERE:
			shape = SphereShape3D.new()
			shape.radius = p.half.x
		_:
			shape = BoxShape3D.new()
			shape.size = p.half * 2.0
	if p.motion == WorldDef.Motion.STATIC:
		_add_solid(_solid, shape, p.xform_at(0.0))
		return
	var body := StaticBody3D.new()
	body.collision_layer = 2
	add_child(body)
	_add_solid(body, shape, Transform3D.IDENTITY)
	_solid_moving.append([p, body])

## Give machines a visible reason to move: rails for the crushers, housings for the logs, lamps on the pusher.
func _dress_moving(p: WorldDef.Prim, node: MeshInstance3D) -> void:
	if p.mat == "glass":
		_glass = node
	elif p.motion == WorldDef.Motion.SLIDE and def.is_track():
		for side: float in [-1.0, 1.0]:
			_box(node, Vector3(side * (p.half.x + 0.02), 0.1, 0), Vector3(0.05, p.half.y * 0.72, p.half.z * 0.7), stage.material("glow2"))
			_box(node, Vector3(side * p.half.x * 0.5, p.half.y, 0), Vector3(p.half.x * 0.42, 0.05, p.half.z * 0.72), stage.material("roller"))
		var floor_y := -p.half.y + 0.17         # see TrackBuilder._sliders for the height above the floor
		var root := Node3D.new()
		root.transform = Transform3D(Basis(p.quat), p.pos)
		add_child(root)
		_box(root, Vector3(0, floor_y - 0.01, 0), Vector3(p.amp + p.half.x, 0.02, 0.34), stage.material("gate"))
		for z: float in [-0.4, 0.4]:
			_box(root, Vector3(0, floor_y, z), Vector3(p.amp + p.half.x, 0.035, 0.06), stage.material("rim"))
	elif p.motion == WorldDef.Motion.SPIN and p.shape == WorldDef.Shape.CYL and def.is_track():
		var root := Node3D.new()                 # the log's lower half runs in a trough slung under the floor
		root.transform = Transform3D(Basis(p.quat), p.pos) * Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO)
		add_child(root)
		_box(root, Vector3(0, -0.45, 0), Vector3(p.half.y + 0.5, 1.45, p.half.x + 0.35), stage.material("shell"))
	elif p.motion == WorldDef.Motion.SLIDE and def.mode == WorldDef.Mode.COINS:
		for y: float in [-0.95, 0.95]:
			_box(node, Vector3(0, y, p.half.z), Vector3(p.half.x - 0.1, 0.09, 0.07), stage.material("rim"))
		var lamps: Array[Transform3D] = []
		for i in 25:
			lamps.append(Transform3D(Basis.IDENTITY, Vector3((i - 12) * p.half.x * 2.0 / 26.0, 0, p.half.z + 0.03)))
		_multi(MeshKit.icosphere(2), stage.material("lamp"), lamps, node, 0.16)

## Moving parts must not use world-space texture projection or the pattern would swim.
func _object_material(slot: String) -> Material:
	var m := stage.material(slot)
	if m is StandardMaterial3D and (m as StandardMaterial3D).uv1_world_triplanar:
		var c := m.duplicate() as StandardMaterial3D
		c.uv1_world_triplanar = false
		return c
	return m

func _prim_mesh(p: WorldDef.Prim) -> Mesh:
	match p.shape:
		WorldDef.Shape.CYL:
			return MeshKit.rounded_cylinder(p.half.x, p.half.y, p.rounding, 40 if p.half.x > 0.8 else 24)
		WorldDef.Shape.SPHERE:
			var s := SphereMesh.new()
			s.radius = p.half.x; s.height = p.half.x * 2.0
			return s
	return MeshKit.rounded_box(p.half, p.rounding)

## Pinball look: enamel body with two lit collars.
func _bumper_ring(p: WorldDef.Prim) -> void:
	var tm := TorusMesh.new()
	tm.inner_radius = p.half.x * 0.93
	tm.outer_radius = p.half.x * 1.06
	tm.rings = 40
	tm.ring_segments = 10
	for y: float in [0.45, -0.15]:
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = stage.material("glow")
		mi.transform = Transform3D(Basis(p.quat), p.pos) * Transform3D(Basis.IDENTITY, Vector3(0, p.half.y * y, 0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

func _hammer_frame(p: WorldDef.Prim) -> void:
	var b := Basis(p.quat)
	var top := p.pos + b.y * p.pivot
	var hw := 9.4
	var root := Node3D.new()
	root.transform = Transform3D(b, top)
	add_child(root)
	_box(root, Vector3.ZERO, Vector3(hw, 0.3, 0.3), stage.material("gate"))
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(side * hw, -p.pivot * 0.5 - 0.6, 0), Vector3(0.3, p.pivot * 0.5 + 0.9, 0.3), stage.material("gate"))

func _chevrons(p: WorldDef.Prim) -> void:
	var dir := p.accel.normalized()
	var root := Node3D.new()
	root.transform = Transform3D(Basis(p.quat), p.pos)
	add_child(root)
	for k in 4:
		for side: float in [-1.0, 1.0]:
			var mi := _box(root, Vector3(side * 1.05, -0.97, 2.4 - k * 1.6), Vector3(1.25, 0.03, 0.17), stage.material("glow"))
			mi.rotation.y = side * -0.6
	root.set_meta("dir", dir)

func _build_ground() -> void:
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6000, 6000)
	g.mesh = pm
	g.material_override = stage.material("ground")
	g.position = Vector3(def.bounds.get_center().x, def.ground_y, def.bounds.get_center().z)
	add_child(g)

func _box(parent: Node3D, pos: Vector3, half: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.rounded_box(half, minf(0.08, minf(half.x, minf(half.y, half.z)) * 0.5))
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _multi(mesh: Mesh, mat: Material, xf: Array[Transform3D], parent: Node3D = null, scaled := 1.0) -> void:
	if xf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i] * Transform3D(Basis.from_scale(Vector3.ONE * scaled), Vector3.ZERO))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	(parent if parent != null else self).add_child(node)

# --- arena-style modes -------------------------------------------------------------------------------

var storm_mat: ShaderMaterial
var _glass: Node3D
var _storm: MeshInstance3D

func _dress_arena() -> void:
	var r := def.arena_radius
	var pr := PackedVector2Array()
	for i in 25:
		var x := r * i / 24.0
		pr.append(Vector2(x, def.arena_curve * x * x))
	var rim_y := def.arena_curve * r * r
	pr.append_array([Vector2(r + 0.5, rim_y - 0.25), Vector2(r + 0.5, rim_y - 1.6), Vector2(r - 7, -4.5), Vector2(9, -7), Vector2(0, -7)])
	_mesh(MeshKit.lathe(pr, 128, 20.0), stage.material("floor_tri"))
	for ring: Array in [[r + 0.25, rim_y - 0.05, 0.16, "rim"], [r * 0.52, def.arena_curve * pow(r * 0.52, 2) + 0.01, 0.07, "glow"], [8.0, 0.11, 0.07, "glow2"]]:
		var tm := TorusMesh.new()
		tm.inner_radius = ring[0] - ring[2]; tm.outer_radius = ring[0] + ring[2]
		tm.rings = 160; tm.ring_segments = 10
		var mi := _mesh(tm, stage.material(ring[3]))
		mi.position.y = ring[1] - ring[2] * 0.6
	var col := CylinderMesh.new()
	col.top_radius = 9.0; col.bottom_radius = 12.0; col.height = -def.ground_y - 6.5; col.radial_segments = 64
	_mesh(col, stage.material("shell")).position.y = def.ground_y + col.height * 0.5
	storm_mat = ShaderMaterial.new()
	storm_mat.shader = load("res://src/render/storm.gdshader")
	storm_mat.set_shader_parameter("tint", stage.glow_color(true))
	var wall := CylinderMesh.new()
	wall.top_radius = 1.0; wall.bottom_radius = 1.0; wall.height = 16.0; wall.radial_segments = 160; wall.rings = 1
	wall.cap_top = false; wall.cap_bottom = false
	_storm = _mesh(wall, storm_mat)
	_storm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_storm.visible = false

func set_storm(radius: float) -> void:
	if _storm == null:
		return
	_storm.visible = radius < 100.0
	_storm.scale = Vector3(maxf(radius, 0.05), 1.0, maxf(radius, 0.05))
	_storm.position.y = def.arena_curve * radius * radius + 6.0

func _dress_plinko() -> void:
	var hx := def.bounds.size.x * 0.5
	var hz := def.bounds.size.z * 0.5
	var top: float = def.cam_hints.top + 34.0
	var mid := (top - 4.0) * 0.5
	var hh := (top + 4.0) * 0.5
	_box(self, Vector3(0, mid, -hz - 0.6), Vector3(hx + 1.6, hh, 0.6), stage.material("floor_tri"))
	for sg: float in [-1.0, 1.0]:
		_box(self, Vector3(sg * (hx + 0.8), mid, 0), Vector3(0.8, hh, hz + 0.4), stage.material("shell"))
		_box(self, Vector3(sg * (hx + 0.8), mid, hz + 0.45), Vector3(0.14, hh - 0.6, 0.08), stage.material("glow"))
	_box(self, Vector3(0, top + 0.6, 0), Vector3(hx + 1.6, 0.8, hz + 0.5), stage.material("shell"))
	var n := def.slot_scores.size()
	var sw := hx * 2.0 / n
	var fade := GradientTexture2D.new()          # each pocket is lit from below
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color.BLACK)
	fade.gradient.set_color(1, Color.WHITE)
	fade.gradient.add_point(0.45, Color(0.10, 0.10, 0.10))
	fade.fill_to = Vector2(0, 1)
	for k in n:
		var x := -hx + (k + 0.5) * sw
		var pts := def.slot_scores[k]
		var hot := clampf(log(pts / 10.0) / log(100.0), 0.0, 1.0)
		var c := stage.glow_color(true).lerp(stage.glow_color(), 1.0 - hot)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.03, 0.03, 0.035)
		m.roughness = 0.35
		m.emission_enabled = true
		m.emission = c
		m.emission_texture = fade
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		m.emission_energy_multiplier = 1.0 + 2.4 * hot
		var q := QuadMesh.new()
		q.size = Vector2(sw - 0.44, 9.0)
		var mi := _mesh(q, m)
		mi.position = Vector3(x, 3.6, -hz + 0.04)
		var bar := StandardMaterial3D.new()
		bar.albedo_color = Color.BLACK
		bar.emission_enabled = true
		bar.emission = c
		bar.emission_energy_multiplier = 1.6 + 2.6 * hot
		_box(self, Vector3(x, 1.42, hz + 0.25), Vector3(sw * 0.5 - 0.3, 0.07, 0.12), bar)
		_text(str(pts), Vector3(x, -0.4, hz + 0.5), 0.016 if pts < 1000 else 0.0135, Color(1.8, 1.75, 1.6))
	_box(self, Vector3(0, -0.4, hz + 0.25), Vector3(hx + 1.6, 1.7, 0.18), stage.material("gate"))
	# The machine's base. Marbles that have scored drop out of sight inside it.
	var foot := def.ground_y
	var cy := (foot - 2.0) * 0.5
	var ch := (-2.0 - foot) * 0.5
	_box(self, Vector3(0, cy, hz + 0.9), Vector3(hx + 2.4, ch, 0.4), stage.material("shell"))
	_box(self, Vector3(0, cy, -hz - 0.9), Vector3(hx + 2.4, ch, 0.4), stage.material("shell"))
	for sg: float in [-1.0, 1.0]:
		_box(self, Vector3(sg * (hx + 2.0), cy, 0), Vector3(0.4, ch, hz + 1.2), stage.material("shell"))
	_box(self, Vector3(0, -2.05, hz + 1.0), Vector3(hx + 2.5, 0.12, 0.42), stage.material("rim"))
	_box(self, Vector3(0, foot + 0.6, 0.0), Vector3(hx + 3.0, 0.6, hz + 2.0), stage.material("strut"))
	_box(self, Vector3(0, cy, hz + 1.32), Vector3(hx * 0.62, 5.2, 0.05), stage.material("gate"))
	for y: float in [-5.2, 5.2]:
		_box(self, Vector3(0, cy + y, hz + 1.36), Vector3(hx * 0.62, 0.09, 0.09), stage.material("glow"))
	for x: float in [-1.0, 1.0]:
		_box(self, Vector3(x * hx * 0.62, cy, hz + 1.36), Vector3(0.09, 5.2, 0.09), stage.material("glow"))
	_text("PLINKO", Vector3(0, cy, hz + 1.42), 0.058, Color(1.8, 1.75, 1.6))

func _dress_coins() -> void:
	var hx := def.bounds.size.x * 0.5
	var back := def.bounds.position.z
	var front := def.bed_front + 0.5
	for sg: float in [-1.0, 1.0]:
		_box(self, Vector3(sg * (hx + 0.7), 9.0, (back + front) * 0.5), Vector3(0.6, 14.0, (front - back) * 0.5 + 0.4), stage.material("shell"))
		_box(self, Vector3(sg * (hx + 0.7), 9.0, front + 0.5), Vector3(0.12, 13.6, 0.1), stage.material("glow"))
		_box(self, Vector3(sg * (hx + 0.08), 5.0, (back + front) * 0.5), Vector3(0.03, 0.08, (front - back) * 0.5), stage.material("glow2"))
	_box(self, Vector3(0, 9.0, back - 0.6), Vector3(hx + 1.3, 14.0, 0.6), stage.material("shell"))
	_box(self, Vector3(0, 25.0, -8.0), Vector3(hx + 1.3, 2.6, 13.0), stage.material("shell"))
	_box(self, Vector3(0, 25.0, 5.2), Vector3(hx + 1.3, 2.6, 0.3), stage.material("gate"))
	_text("MEGA PUSHER", Vector3(0, 25.0, 5.6), 0.024, Color(1.9, 1.5, 0.8))
	_box(self, Vector3(0, -1.3, front + 0.12), Vector3(hx, 0.10, 0.10), stage.material("glow2"))
	# Body, and a base under the chute. The gap between them is where fallen coins slide back inside.
	_box(self, Vector3(0, (def.ground_y - 2.0) * 0.5, (back + front) * 0.5 - 5.0), Vector3(hx + 1.3, (-2.0 - def.ground_y) * 0.5, (front - back) * 0.5 - 4.0), stage.material("void"))
	_box(self, Vector3(0, (def.ground_y - 11.6) * 0.5, front + 2.9), Vector3(hx + 1.2, (-11.6 - def.ground_y) * 0.5, 8.3), stage.material("shell"))
	for sg: float in [-1.0, 1.0]:
		_box(self, Vector3(sg * (hx + 0.7), (def.ground_y - 3.4) * 0.5, front * 0.5 + 0.3), Vector3(0.6, (-3.4 - def.ground_y) * 0.5, (front - back) * 0.5 + 6.0), stage.material("shell"))
		_box(self, Vector3(sg * (hx + 0.7), -3.35, front + 5.8), Vector3(0.68, 0.1, 5.8), stage.material("rim"))
	_box(self, Vector3(0, -4.25, front + 10.75), Vector3(hx + 1.38, 0.1, 0.45), stage.material("rim"))
	_box(self, Vector3(0, -6.9, front + 0.42), Vector3(hx + 0.1, 0.07, 0.07), stage.material("glow"))
	_text("COINS WIN HERE", Vector3(0, -4.4, front + 0.46), 0.0135, Color(1.9, 1.5, 0.8))

func _text(t: String, pos: Vector3, px: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = t
	l.font = load("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
	l.font_size = 160
	l.pixel_size = px
	l.outline_size = 0
	l.modulate = col
	l.position = pos
	add_child(l)
	return l

func _mesh(m: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	add_child(mi)
	return mi
