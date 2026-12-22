class_name MeshKit
extends RefCounted
## Procedural meshes shared by marbles, coins and scenery.

## Unit icosphere. Vertices sit slightly outside the unit sphere so the average surface does not shrink at low detail.
static func icosphere(subdiv: int) -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = []
	for p: Array in [[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
			[t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]]:
		v.append(Vector3(p[0], p[1], p[2]).normalized())
	var f := PackedInt32Array([0,11,5, 0,5,1, 0,1,7, 0,7,10, 0,10,11, 1,5,9, 5,11,4, 11,10,2, 10,7,6, 7,1,8,
		3,9,4, 3,4,2, 3,2,6, 3,6,8, 3,8,9, 4,9,5, 2,4,11, 6,2,10, 8,6,7, 9,8,1])
	for s in subdiv:
		var mid := {}
		var nf := PackedInt32Array()
		for i in range(0, f.size(), 3):
			var m := PackedInt32Array()
			for e in 3:
				var a := f[i + e]; var b := f[i + (e + 1) % 3]
				var key := mini(a, b) * 100000 + maxi(a, b)
				if not mid.has(key):
					mid[key] = v.size()
					v.append((v[a] + v[b]).normalized())
				m.append(mid[key])
			nf.append_array([f[i], m[0], m[2], f[i + 1], m[1], m[0], f[i + 2], m[2], m[1], m[0], m[1], m[2]])
		f = nf
	var face_r := ((v[f[0]] + v[f[1]] + v[f[2]]) / 3.0).length()
	var grow := 2.0 / (1.0 + face_r)
	var pos := PackedVector3Array(); var nor := PackedVector3Array()
	for p in v:
		pos.append(p * grow); nor.append(p)
	# Godot treats clockwise triangles as front facing.
	for i in range(0, f.size(), 3):
		var tmp := f[i + 1]; f[i + 1] = f[i + 2]; f[i + 2] = tmp
	return _mesh(pos, nor, PackedVector2Array(), f)

static func _mesh(pos: PackedVector3Array, nor: PackedVector3Array, uv: PackedVector2Array, idx: PackedInt32Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = pos
	a[Mesh.ARRAY_NORMAL] = nor
	if not uv.is_empty():
		a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

## Surface of revolution about Y. `profile` runs from the top axis to the bottom axis as (radius, y).
static func lathe(profile: PackedVector2Array, sides: int, smooth_deg := 50.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := profile.size()
	var seg_n: Array[Vector2] = []
	for i in n - 1:
		var d := profile[i + 1] - profile[i]
		seg_n.append(Vector2(-d.y, d.x).normalized())
	for i in n - 1:
		var na := seg_n[i]; var nb := seg_n[i]
		if i > 0 and absf(rad_to_deg(seg_n[i - 1].angle_to(seg_n[i]))) < smooth_deg:
			na = (seg_n[i - 1] + seg_n[i]).normalized()
		if i < n - 2 and absf(rad_to_deg(seg_n[i + 1].angle_to(seg_n[i]))) < smooth_deg:
			nb = (seg_n[i + 1] + seg_n[i]).normalized()
		for s in sides:
			var a0 := TAU * s / sides; var a1 := TAU * (s + 1) / sides
			var quad := [[profile[i], na, a0], [profile[i], na, a1], [profile[i + 1], nb, a1], [profile[i + 1], nb, a0]]
			for k: int in [0, 2, 1, 0, 3, 2]:
				var p: Vector2 = quad[k][0]; var nn: Vector2 = quad[k][1]; var an: float = quad[k][2]
				st.set_normal(Vector3(cos(an) * nn.x, nn.y, sin(an) * nn.x))
				st.set_uv(Vector2(an / TAU * 4.0, p.y))
				st.add_vertex(Vector3(cos(an) * p.x, p.y, sin(an) * p.x))
	st.index()
	return st.commit()

static func rounded_cylinder(r: float, hh: float, rd: float, sides := 32) -> ArrayMesh:
	rd = minf(rd, minf(r, hh))
	var pr := PackedVector2Array([Vector2(0, hh)])
	var steps := 5
	for i in steps + 1:
		var a := PI * 0.5 * i / steps
		pr.append(Vector2(r - rd + sin(a) * rd, hh - rd + cos(a) * rd))
	for i in steps + 1:
		var a := PI * 0.5 * i / steps
		pr.append(Vector2(r - rd + cos(a) * rd, -hh + rd - sin(a) * rd))
	pr.append(Vector2(0, -hh))
	return lathe(pr, sides)

## Box with rounded edges and corners, built from a subdivided cube pushed out from its inner core.
static func rounded_box(half: Vector3, rd: float) -> ArrayMesh:
	rd = clampf(rd, 0.001, minf(half.x, minf(half.y, half.z)))
	var core := half - Vector3.ONE * rd
	var steps := 4
	var ticks := PackedFloat32Array()
	for i in steps + 1:
		ticks.append(-1.0 - tan(PI * 0.25 * (1.0 - float(i) / steps)))
	for i in steps + 1:
		ticks.append(1.0 + tan(PI * 0.25 * float(i) / steps))
	var pos := PackedVector3Array(); var nor := PackedVector3Array(); var idx := PackedInt32Array()
	var m := ticks.size()
	for axis in 3:
		for sg: float in [-1.0, 1.0]:
			var base := pos.size()
			var u := (axis + 1) % 3; var v := (axis + 2) % 3
			for j in m:
				for i in m:
					var d := Vector3.ZERO     # direction inside the corner region, |tick| - 1 in 0..1
					d[axis] = sg
					d[u] = signf(ticks[i]) * (absf(ticks[i]) - 1.0)
					d[v] = signf(ticks[j]) * (absf(ticks[j]) - 1.0)
					var c := Vector3.ZERO
					c[axis] = sg * core[axis]; c[u] = signf(ticks[i]) * core[u]; c[v] = signf(ticks[j]) * core[v]
					var nn := d.normalized()
					pos.append(c + nn * rd); nor.append(nn)
			for j in m - 1:
				for i in m - 1:
					var a := base + j * m + i
					if sg > 0.0:
						idx.append_array([a, a + m, a + 1, a + 1, a + m, a + m + 1])
					else:
						idx.append_array([a, a + 1, a + m, a + 1, a + m + 1, a + m])
	return _mesh(pos, nor, PackedVector2Array(), idx)

static func marble_lods() -> Array[Mesh]:
	var s := SphereMesh.new()
	s.radius = 1.0; s.height = 2.0; s.radial_segments = 48; s.rings = 24
	return [s, icosphere(2), icosphere(1), icosphere(0), icosphere(0)]

static func coin_lods(aspect: float) -> Array[Mesh]:
	var hi := lathe(PackedVector2Array([Vector2(0, aspect * 0.72), Vector2(0.78, aspect * 0.72), Vector2(0.82, aspect),
		Vector2(0.95, aspect), Vector2(1.0, aspect * 0.7), Vector2(1.0, -aspect * 0.7), Vector2(0.95, -aspect),
		Vector2(0.82, -aspect), Vector2(0.78, -aspect * 0.72), Vector2(0, -aspect * 0.72)]), 48, 25.0)
	var mid := lathe(PackedVector2Array([Vector2(0, aspect), Vector2(0.94, aspect), Vector2(1.0, aspect * 0.7),
		Vector2(1.0, -aspect * 0.7), Vector2(0.94, -aspect), Vector2(0, -aspect)]), 20, 25.0)
	var lo := lathe(PackedVector2Array([Vector2(0, aspect), Vector2(1.0, aspect), Vector2(1.0, -aspect), Vector2(0, -aspect)]), 10, 25.0)
	return [hi, mid, lo, lo, lo]
