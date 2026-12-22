class_name WorldDef
extends RefCounted
## Everything the GPU solver needs to know about a level, and the single source of truth for its
## visuals: scenery meshes are generated from the same primitives the marbles collide with.

enum Mode { RACE, DEATHMATCH, PLINKO, KNOCKOUT, COINS }
enum Shape { BOX, CYL, SPHERE, ZONE }
enum Motion { STATIC, SPIN, SLIDE, SWING, GATE }

const PRIM_FLOATS := 28
const MAX_PRIMS := 8192
## Largest body radius any mode uses; obstacles are inflated by this in the broad phase.
const MAX_RADIUS := 1.3

class Prim:
	var shape: int = Shape.BOX
	var pos := Vector3.ZERO
	var quat := Quaternion.IDENTITY
	var half := Vector3.ONE        ## box half extents | cyl (radius, half height, -) | sphere radius
	var rounding := 0.05
	var axis := Vector3.UP
	var motion: int = Motion.STATIC
	var speed := 0.0
	var amp := 0.0
	var phase := 0.0
	var pivot := 0.0
	var restitution := 0.35
	var friction := 0.3
	var kick := 0.0
	var accel := Vector3.ZERO
	var mat := "peg"               ## theme material slot; "" = invisible
	var arm := 0.0                 ## visual pendulum arm length

	func xform_at(t: float) -> Transform3D:
		t = maxf(t, 0.0)
		# Must mirror prims.glsl exactly.
		match motion:
			Motion.SPIN:
				return Transform3D(Basis(Quaternion(axis, speed * t + phase) * quat), pos)
			Motion.SLIDE:
				return Transform3D(Basis(quat), pos + axis * amp * sin(speed * t + phase))
			Motion.SWING:
				var dq := Quaternion(axis, amp * sin(speed * t + phase))
				var pv := pos + quat * Vector3(0, pivot, 0)
				return Transform3D(Basis(dq * quat), pv + dq * (pos - pv))
			Motion.GATE:
				var f := clampf((t - phase) * speed, 0.0, 1.0)
				return Transform3D(Basis(quat), pos + axis * amp * f * f * (3.0 - 2.0 * f))
		return Transform3D(Basis(quat), pos)

	func extents() -> Vector3:
		match shape:
			Shape.CYL: return Vector3(half.x, half.y, half.x)
			Shape.SPHERE: return Vector3.ONE * half.x
		return half

	## World-space box covering every pose the primitive can take.
	func swept_aabb() -> AABB:
		var e := extents()
		var b := Basis(quat)
		var ext := Vector3.ZERO
		if motion == Motion.STATIC or motion == Motion.SLIDE or motion == Motion.GATE:
			for k in 3:
				ext[k] = absf(b.x[k]) * e.x + absf(b.y[k]) * e.y + absf(b.z[k]) * e.z
			var box := AABB(pos - ext, ext * 2.0)
			if motion == Motion.SLIDE:
				return box.merge(AABB(box.position + axis * amp, box.size)).merge(AABB(box.position - axis * amp, box.size))
			if motion == Motion.GATE:
				return box.merge(AABB(box.position + axis * amp, box.size))
			return box
		var c := pos
		var r := e.length()
		if motion == Motion.SWING:
			c = pos + quat * Vector3(0, pivot, 0)
			r += absf(pivot)
			return AABB(c - Vector3.ONE * r, Vector3.ONE * 2.0 * r)
		# Spinners are flat along their axis: keep the box tight so few cells list them.
		var along := 0.0
		for k in 3:
			var col: Vector3 = b[k]
			along += absf(col.dot(axis)) * e[k]
		for k in 3:
			ext[k] = r * sqrt(maxf(1.0 - axis[k] * axis[k], 0.0)) + along * absf(axis[k])
		return AABB(c - ext, ext * 2.0)

var mode: int = Mode.RACE
var seed_value := 0
var prims: Array[Prim] = []
var bounds := AABB(Vector3(-60, -20, -60), Vector3(120, 140, 120))

# Swept track, one sample per metre. Empty for arena-style modes.
var track_pos := PackedVector3Array()
var track_right := PackedVector3Array()
var track_up := PackedVector3Array()
var track_hw := PackedFloat32Array()      ## half width
var track_lid := PackedFloat32Array()     ## physical height (invisible lid)
var track_wall := PackedFloat32Array()    ## visible wall height
var track_rc := PackedFloat32Array()      ## corner radius
var finish_s := 0.0
var end_s := 0.0
var gates := PackedFloat32Array()
var sections: Array[Dictionary] = []      ## {name, s0, s1}, for the HUD and camera

var spawn_center := Vector3(0, 10, 0)
var spawn_half := Vector3(5, 3, 5)
var spawn_basis := Basis.IDENTITY

var fill_volume := 1800.0                 ## m³ of packed marbles the start area is built for
var max_radius := 0.7
var min_radius := 0.1

var gravity := Vector3(0, -36.0, 0)
var restitution := 0.45
var friction := 0.35
var roll_drag := 0.25
var air_drag := 0.15
var max_speed := 42.0

var arena_radius := 0.0
var arena_y := 0.0
var arena_curve := 0.0
var brawl_accel := 0.0
var kill_y := -1000.0

var slot_y := -1000.0
var slot_scores: Array[int] = []

var bed_front := 0.0
var coins_split := false                  ## player coins and recycled coins now drop on the shelf at the back
var house_coins := 0
var coin_aspect := 0.14                   ## coin half thickness / radius

var key_min := 0.0
var key_max := 1.0

var ground_y := -40.0
var cam_hints := {}                       ## mode specific camera anchors

func is_track() -> bool:
	return mode == Mode.RACE or mode == Mode.KNOCKOUT

func radius_for(count: int) -> float:
	# Random packing of spheres fills about 60 % of space: solve N * 4/3 pi r^3 / 0.6 = volume.
	var r := pow(0.1432 * fill_volume / maxf(float(count), 1.0), 1.0 / 3.0)
	return clampf(r, min_radius, max_radius)

func track_xform(s: float) -> Transform3D:
	var n := track_pos.size()
	var k := clampi(int(s), 0, n - 2)
	var f := clampf(s - k, 0.0, 1.0)
	var up := track_up[k].lerp(track_up[k + 1], f).normalized()
	var fwd := (track_pos[k + 1] - track_pos[k]).normalized()
	var right := fwd.cross(up).normalized()
	return Transform3D(Basis(right, right.cross(fwd), -fwd), track_pos[k].lerp(track_pos[k + 1], f))

func pack_prims() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(maxi(prims.size(), 1) * PRIM_FLOATS)
	var o := 0
	for p in prims:
		var row := [p.pos.x, p.pos.y, p.pos.z, float(p.shape),
			p.quat.x, p.quat.y, p.quat.z, p.quat.w,
			p.half.x, p.half.y, p.half.z, minf(p.rounding, minf(p.half.x, p.half.y if p.shape != Shape.SPHERE else p.half.x)),
			p.axis.x, p.axis.y, p.axis.z, float(p.motion),
			p.speed, p.amp, p.phase, p.pivot,
			p.restitution, p.friction, p.kick, 0.0,
			p.accel.x, p.accel.y, p.accel.z, 0.0]
		for v: float in row:
			out[o] = v
			o += 1
	return out

func pack_track() -> PackedFloat32Array:
	var n := track_pos.size()
	var out := PackedFloat32Array()
	out.resize(maxi(n, 2) * 12)
	for k in n:
		var o := k * 12
		var a := track_pos[k]; var r := track_right[k]; var u := track_up[k]
		out[o] = a.x; out[o + 1] = a.y; out[o + 2] = a.z; out[o + 3] = track_hw[k]
		out[o + 4] = r.x; out[o + 5] = r.y; out[o + 6] = r.z; out[o + 7] = track_lid[k]
		out[o + 8] = u.x; out[o + 9] = u.y; out[o + 10] = u.z; out[o + 11] = track_rc[k]
	return out

## Uniform grid over all obstacles: {origin, cell, dims, cells, indices}.
func build_grid() -> Dictionary:
	if prims.is_empty():
		return {"origin": Vector3.ZERO, "cell": 1.0, "dims": Vector3i(1, 1, 1),
			"cells": PackedInt32Array([0, 0]), "indices": PackedInt32Array([0])}
	var boxes: Array[AABB] = []
	var total := prims[0].swept_aabb().grow(MAX_RADIUS)
	for p in prims:
		var b := p.swept_aabb().grow(MAX_RADIUS)
		boxes.append(b)
		total = total.merge(b)
	var cell := 4.0
	while (total.size.x / cell + 1.0) * (total.size.y / cell + 1.0) * (total.size.z / cell + 1.0) > 600000.0:
		cell *= 1.25
	var dims := Vector3i((total.size / cell).ceil()) + Vector3i.ONE
	var lists := {}
	for i in boxes.size():
		var lo := Vector3i(((boxes[i].position - total.position) / cell).floor())
		var hi := Vector3i(((boxes[i].end - total.position) / cell).floor())
		for z in range(lo.z, hi.z + 1):
			for y in range(lo.y, hi.y + 1):
				for x in range(lo.x, hi.x + 1):
					var c := x + dims.x * (y + dims.y * z)
					if not lists.has(c):
						lists[c] = PackedInt32Array()
					lists[c].append(i)
	var cells := PackedInt32Array()
	cells.resize(dims.x * dims.y * dims.z * 2)
	var idx := PackedInt32Array()
	for c: int in lists:
		cells[c * 2] = idx.size()
		cells[c * 2 + 1] = lists[c].size()
		idx.append_array(lists[c])
	return {"origin": total.position, "cell": cell, "dims": dims, "cells": cells, "indices": idx}

# --- helpers used by the level builders ------------------------------------------------------------

func add_box(center: Vector3, half_ext: Vector3, basis := Basis.IDENTITY, mat := "peg", rounding := 0.08) -> Prim:
	var p := Prim.new()
	p.shape = Shape.BOX
	p.pos = center
	p.half = half_ext
	p.quat = basis.get_rotation_quaternion()
	p.mat = mat
	p.rounding = rounding
	prims.append(p)
	return p

func add_cyl(center: Vector3, r: float, half_h: float, basis := Basis.IDENTITY, mat := "peg", rounding := 0.08) -> Prim:
	var p := add_box(center, Vector3(r, half_h, r), basis, mat, rounding)
	p.shape = Shape.CYL
	return p

func add_sphere(center: Vector3, r: float, mat := "peg") -> Prim:
	var p := add_box(center, Vector3(r, r, r), Basis.IDENTITY, mat, 0.0)
	p.shape = Shape.SPHERE
	return p
