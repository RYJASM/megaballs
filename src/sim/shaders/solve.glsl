#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// One Jacobi contact iteration per substep: body-body impulses are gathered from the frozen *_in
// state, then world contacts are applied sequentially so nothing can be pushed through scenery.

vec3 p, v, w;
float R;
float hit_body, hit_world;   // hardest impact this step against another body and against the scenery, for the sound
uint hit_other;              // the body it was
bool hit_kick, touching;
vec3 rest_n = vec3(0, 1, 0);   // the surface a coin lies on

void world_contact(vec3 n, float pen, vec3 vs, float e, float mu, float kick) {
	p += n * pen;
	float vn = dot(v - vs, n);
	float jn = 0.0;
	if (vn < 0.0) {
		jn = -(1.0 + (vn < -0.8 ? e : 0.0)) * vn;
		if (-vn > hit_world) { hit_world = -vn; hit_kick = kick > 0.0; }
		v += n * jn;
	}
	touching = true;
	if (n.y > 0.6) rest_n = n;
	if (kick > 0.0 && vn < 0.5) v += n * kick;
	if (mode == MODE_COINS) {   // coins slide, they do not roll
		vec3 vt = (v - vs) - n * dot(v - vs, n);
		float l = length(vt);
		if (l > 1e-5) v -= vt * min(mu * max(jn, 9.0 * pc.dt) / l, 1.0);
		return;
	}
	vec3 rc = -n * R;
	vec3 vr = v + cross(w, rc) - vs;
	vec3 vt = vr - n * dot(vr, n);
	float l = length(vt);
	if (l > 1e-5) {
		float jt = min(mu * (jn + 2.0 * pc.dt), l / 3.5);
		vec3 t = vt / l;
		v -= t * jt;
		w += cross(rc, -t * jt) / (0.4 * R * R);
	}
	w *= 1.0 - min(roll_drag * pc.dt, 0.5);
}

void collide_prim(uint id) {
	Prim pr = prims[id];
	PrimState ps = prim_state[id];
	vec3 lp = qrot_inv(ps.quat, p - ps.pos.xyz);
	int shape = int(pr.pos_shape.w);
	vec3 hx = pr.half_round.xyz;
	float rd = pr.half_round.w;
	vec3 n; float d;
	if (shape == PR_BOX || shape == PR_ZONE) {
		vec3 q = abs(lp) - (hx - rd);
		vec3 sg = vec3(lp.x < 0.0 ? -1.0 : 1.0, lp.y < 0.0 ? -1.0 : 1.0, lp.z < 0.0 ? -1.0 : 1.0);
		if (shape == PR_ZONE) {
			if (max(q.x, max(q.y, q.z)) < rd) v += pr.extra.xyz * pc.dt;
			return;
		}
		vec3 m = max(q, 0.0);
		float l = length(m);
		if (l > 1e-6) { n = sg * m / l; d = l - rd; }
		else if (q.x > q.y && q.x > q.z) { n = vec3(sg.x, 0, 0); d = q.x - rd; }
		else if (q.y > q.z) { n = vec3(0, sg.y, 0); d = q.y - rd; }
		else { n = vec3(0, 0, sg.z); d = q.z - rd; }
	} else if (shape == PR_CYL) {
		float lr = length(lp.xz);
		vec2 q = vec2(lr - (hx.x - rd), abs(lp.y) - (hx.y - rd));
		vec3 rn = lr > 1e-6 ? vec3(lp.x / lr, 0.0, lp.z / lr) : vec3(1, 0, 0);
		vec3 yn = vec3(0, lp.y < 0.0 ? -1.0 : 1.0, 0);
		vec2 m = max(q, 0.0);
		float l = length(m);
		if (l > 1e-6) { n = (rn * m.x + yn * m.y) / l; d = l - rd; }
		else if (q.x > q.y) { n = rn; d = q.x - rd; }
		else { n = yn; d = q.y - rd; }
	} else {
		float l = length(lp);
		n = l > 1e-6 ? lp / l : vec3(0, 1, 0);
		d = l - hx.x;
	}
	n = qrot(ps.quat, n);
	// A coin's reach depends on direction: thin along Y, wide sideways.
	float reach = mode == MODE_COINS ? mix(R, coin_half, smoothstep(0.35, 0.8, abs(n.y))) : R;
	if (d >= reach) return;
	vec3 vs = ps.vel.xyz + cross(ps.omega.xyz, p - n * d - ps.pos.xyz);
	world_contact(n, reach - d, vs, pr.surface.x, pr.surface.y, pr.surface.z);
}

void collide_prims() {
	if (prim_count == 0u) return;
	ivec3 c = ivec3(floor((p - pgrid_origin) / pgrid_cell));
	if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, pgrid_dims))) return;
	uvec2 rng = prim_cells[c.x + pgrid_dims.x * (c.y + pgrid_dims.y * c.z)];
	for (uint k = 0u; k < min(rng.y, 48u); k++) collide_prim(prim_idx[rng.x + k]);
}

// Swept channel: flat floor, rounded lower corners, vertical walls, invisible lid. Returns distance along the track.
float collide_track(inout uint seg) {
	int k = clamp(int(seg), 0, track_samples - 2);
	float f = 0.0;
	for (int it = 0; it < 6; it++) {
		vec3 a = T[k * 3].xyz, b = T[k * 3 + 3].xyz;
		vec3 ab = b - a;
		f = dot(p - a, ab) / dot(ab, ab);
		if (f > 1.0 && k < track_samples - 2) k++;
		else if (f < 0.0 && k > 0) k--;
		else break;
	}
	seg = uint(k);
	float fc = clamp(f, 0.0, 1.0);
	vec4 a0 = mix(T[k * 3], T[k * 3 + 3], fc);
	vec4 a1 = mix(T[k * 3 + 1], T[k * 3 + 4], fc);
	vec4 a2 = mix(T[k * 3 + 2], T[k * 3 + 5], fc);
	vec3 right = normalize(a1.xyz), up = normalize(a2.xyz);
	float hw = a0.w, H = a1.w, rc = min(a2.w, hw);
	vec3 rel = p - a0.xyz;
	float x = dot(rel, right), y = dot(rel, up);
	float ax = abs(x), sx = x < 0.0 ? -1.0 : 1.0;
	if (ax > hw - rc && y < rc) {
		vec2 c = vec2(ax - (hw - rc), y - rc);
		float l = length(c);
		float d = rc - l;
		if (d < R && l > 1e-5) world_contact(-(right * sx * c.x + up * c.y) / l, R - d, vec3(0), restitution, friction, 0.0);
	} else {
		if (y < R) world_contact(up, R - y, vec3(0), restitution, friction, 0.0);
		if (hw - ax < R) world_contact(-right * sx, R - (hw - ax), vec3(0), restitution, friction * 0.5, 0.0);
	}
	if (H - y < R) world_contact(-up, R - (H - y), vec3(0), 0.1, 0.0, 0.0);
	if (k == 0 && f < 0.0) {   // back wall of the start box
		vec3 fw = normalize(T[3].xyz - T[0].xyz);
		float s0 = dot(p - T[0].xyz, fw);
		if (s0 < R) world_contact(fw, R - s0, vec3(0), 0.2, 0.2, 0.0);
	}
	return float(k) + f;
}

void collide_bounds() {
	vec3 lo = bounds_min, hi = bounds_max;
	float rx = R, ry = mode == MODE_COINS ? coin_half : R;
	if (p.x < lo.x + rx) world_contact(vec3(1, 0, 0), lo.x + rx - p.x, vec3(0), 0.4, 0.05, 0.0);
	if (p.x > hi.x - rx) world_contact(vec3(-1, 0, 0), p.x - hi.x + rx, vec3(0), 0.4, 0.05, 0.0);
	if (p.z < lo.z + rx) world_contact(vec3(0, 0, 1), lo.z + rx - p.z, vec3(0), 0.4, 0.05, 0.0);
	if (p.z > hi.z - rx) world_contact(vec3(0, 0, -1), p.z - hi.z + rx, vec3(0), 0.4, 0.05, 0.0);
	if (p.y > hi.y - ry) world_contact(vec3(0, -1, 0), p.y - hi.y + ry, vec3(0), 0.1, 0.0, 0.0);
}

void emit(uint kind, uint id, float frac, float data, uint killer) {
	uint e = atomicAdd(event_count, 1u);
	if (e >= MAX_BODIES) return;
	events[e].kind_id = (kind << 24) | id;
	events[e].step = pc.step;
	events[e].frac = frac;
	events[e].data = data;
	events[e].pos_killer = vec4(p, float(killer));
}

// Sound falls off with distance from the camera. Fractions are rounded at random so a distant crowd still adds up.
void hear(uint i) {
	float knock = max(hit_body, hit_world);
	bool roll = pc.arg0 == 1u && touching;
	if (knock < 1.2 && !roll) return;
	vec3 to = p - ear_pos;
	float d = max(length(to), 0.1);
	float near = 49.0 / (49.0 + d * d);
	float r0 = hash_f(i * 7u + pc.step * 131u), r1 = hash_f(i * 11u + pc.step * 137u + 5u);
	float edge = d * (0.8 + 0.4 * r0);   // no hard line between the bands
	uint band = edge < 14.0 ? 0u : (edge < 50.0 ? 1u : 2u);
	if (roll) atomicAdd(ear_roll[band], uint(min(dot(v, v), 900.0) * near * 4.0 * pc.farg + r1)   /* farg = steps this frame */);
	if (knock < 1.2) return;
	float e = min(knock * knock, 225.0) * near;
	uint q = uint(e * 64.0 + r1);
	atomicAdd(ear_knock[band], q);
	atomicAdd(ear_right[band], uint(float(q) * clamp(0.5 + 0.5 * dot(to, ear_side) / d, 0.0, 1.0) + r0));
	atomicAdd(ear_count[band], 1u);
	bool body = hit_body > hit_world;
	if (e > ear_gate && !(body && hit_other < i)) {   // both marbles feel the same knock; one reports it
		uint k = atomicAdd(ear_picks, 1u) % EAR_PICKS;
		picks[EAR_ROW + k] = vec4(p, min(knock, 40.0) + (body ? 0.0 : (hit_kick ? 200.0 : 100.0)));
	}
}

void main() {
	uint self = gl_GlobalInvocationID.x;   // work in cell order: nearby threads touch nearby memory
	if (self >= cell_start[GRID_CELLS]) return;
	uint i = floatBitsToUint(sort_p[self].w);
	uvec4 s = S_in[i];
	uint st = s.x & 0xFFu;
	R = radius;
	p = sort_p[self].xyz; v = sort_v[self].xyz; w = sort_w[self].xyz;
	float hp = sort_v[self].w, stuck = sort_w[self].w;
	float fx = uintBitsToFloat(s.w);
	uint hitter = s.z;
	hit_body = 0.0; hit_world = 0.0; hit_other = 0u; hit_kick = false; touching = false;

	// --- body-body contacts -------------------------------------------------------------------
	vec3 dp = vec3(0), dv = vec3(0), dw = vec3(0);
	float contacts = 0.0, support = 0.0, above = 0.0;
	ivec3 base = cell_of(p);
	bool coins = mode == MODE_COINS;
	bool brawl = mode == MODE_DEATHMATCH && running && pc.time > 1.5;
	vec3 inv_cell = 1.0 / cell_size();
	vec3 lift = mode == MODE_RACE || mode == MODE_KNOCKOUT ? normalize(T[min(s.y, uint(track_samples - 2)) * 3u + 2u].xyz) : vec3(0, 1, 0);
	for (int row = 0; row < 9; row++) {
		int ry = base.y + row % 3 - 1, rz = base.z + row / 3 - 1;
		uint b0 = (row_hash(ry, rz) + uint(base.x - 1)) & (GRID_CELLS - 1u);
		// The three-cell row normally is one range; split it if it wraps past the end of the table.
		uint wrap = b0 + 3u > GRID_CELLS ? b0 + 3u - GRID_CELLS : 0u;
		for (int part = 0; part < (wrap > 0u ? 2 : 1); part++) {
		uint m = part == 0 ? cell_start[b0] : cell_start[0];
		uint m_end = part == 0 ? cell_start[b0 + 3u - wrap] : cell_start[wrap];
		// Far too many to check them all: look at a different handful each step, or a crushed cluster never comes apart.
		if (m_end - m > 40u) { m += hash_u(i * 31u + pc.step * 7919u + uint(row)) % (m_end - m - 39u); m_end = m + 40u; }
		for (; m < m_end; m++) {
			if (m == self) continue;
			vec4 pjr = sort_p[m];
			vec3 pj = pjr.xyz;
			vec3 d = p - pj;
			if (dot(d, d) >= 4.0 * R * R * (coins ? 1.1 : 1.0)) continue;
			if (int(floor(pj.y * inv_cell.y)) != ry || int(floor(pj.z * inv_cell.z)) != rz) continue;   // other row, same hash
			uint j = floatBitsToUint(pjr.w);
			vec3 vj = sort_v[m].xyz;
			if (coins) {
				float dh = length(d.xz), th = 2.0 * coin_half;
				if (dh >= 2.0 * R || abs(d.y) >= th) continue;
				float ph = 2.0 * R - dh, pv = th - abs(d.y);
				vec3 rv = v - vj;
				// Resting on another coin needs its centre of mass over it; otherwise slide off sideways.
				if (pv < 0.65 * th && dh < 1.25 * R) {
					float sg = d.y >= 0.0 ? 1.0 : -1.0;
					dp.y += sg * pv * 0.5;
					if (rv.y * sg < 0.0) {
						dv.y -= rv.y * 0.5;
						if (abs(rv.y) > hit_body) { hit_body = abs(rv.y); hit_other = j; }
					}
					float l = length(rv.xz);
					if (l > 1e-5) dv.xz -= rv.xz * min(0.35 * 18.0 * pc.dt / l + 0.02, 0.5);
					support += 1.0;
				} else {
					vec3 n = dh > 1e-5 ? vec3(d.x, 0, d.z) / dh : vec3(cos(float(i)), 0, sin(float(i)));
					dp += n * min(ph, 0.25 * R) * 0.5;
					float vn = dot(rv, n);
					if (vn < 0.0) {
						dv -= n * vn * 0.55;
						if (-vn > hit_body) { hit_body = -vn; hit_other = j; }
					}
					// Pinned into a corner, sideways pushes cancel out and coins would merge into one point: stack them instead.
					if (dh < 0.8 * R) dp.y += (abs(d.y) > 0.05 * th ? sign(d.y) : (i < j ? -1.0 : 1.0)) * pv * 0.5;
				}
				contacts += 1.0;
				continue;
			}
			float dist = length(d);
			vec3 n = dist > 1e-5 ? d / dist : normalize(vec3(hash_f(i), hash_f(i + j), hash_f(j)) - 0.5);
			// Marbles squeezed together in one layer only push each other sideways, and would end up inside one another.
			// Tip the push up for one and down for the other, so they climb into a pile instead.
			float squash = 1.0 - dist / (1.75 * R);
			if (squash > 0.0) n = normalize(n + vec3(0.0, (abs(d.y) > 0.04 * R ? sign(d.y) : (i > j ? 1.0 : -1.0)) * squash * 1.5, 0.0));
			// In a pile the marble underneath gives way least. Sharing the push equally lets every layer sink a little into
			// the next, which adds up until a deep pile is crushed flat.
			float share = 0.5 + 0.4 * clamp(dot(n, lift) * 1.6, -1.0, 1.0);
			dp += n * (2.0 * R - dist) * share;
			if (dot(n, lift) < -0.35) above += 1.0;
			vec3 wj = sort_w[m].xyz;
			float vn = dot(v - vj, n);
			float jn = 0.0;
			if (vn < 0.0) {
				jn = -(1.0 + (vn < -0.8 ? restitution : 0.0)) * vn * mix(share, 0.5, smoothstep(1.0, 3.0, -vn));
				dv += n * jn;
				if (-vn > hit_body) { hit_body = -vn; hit_other = j; }
				if (brawl && vn < -2.5) {
					// The faster marble deals the damage; the slower one takes most of it.
					float mine = max(dot(v, -n), 0.0), theirs = max(dot(vj, n), 0.0);
					float share = (theirs + 0.15) / (mine + theirs + 0.3);
					hp -= (-vn - 2.5) * 0.035 * damage_mult * share;
					hitter = j + 1u;
					fx = max(fx, 0.55);
				}
			}
			vec3 vr = (v - vj) - cross(w + wj, n) * R;
			vec3 vt = vr - n * dot(vr, n);
			float l = length(vt);
			if (l > 1e-5) {
				float jt = min(friction * 0.6 * (jn + 0.5 * pc.dt), l / 7.0);
				vec3 t = vt / l;
				dv -= t * jt;
				dw += cross(n, t) * jt / (0.4 * R);
			}
			contacts += 1.0;
		}
		}
	}
	if (contacts > 0.0) {
		float k = 1.0 / (1.0 + 0.32 * (contacts - 1.0));
		float lim = 0.35 * R;
		vec3 corr = dp * min(k * 1.25, 1.0);
		float cl = length(corr);
		if (cl > lim) corr *= lim / cl;
		p += corr;
		v += dv * k;
		// Being pushed up out of the pile also stops the sinking that caused it. Only along the push itself, so a marble
		// on the side of a heap still rolls down it.
		cl = length(corr);
		if (!coins && cl > 1e-7 && dot(corr, lift) > 0.0) {
			vec3 cn = corr / cl;
			v -= cn * max(min(dot(v, cn), 0.0), -cl / pc.dt);
		}
		w += dw * k;
	}

	// --- scenery ------------------------------------------------------------------------------
	uint seg = s.y;
	float along = 0.0;
	bool on_track = mode == MODE_RACE || mode == MODE_KNOCKOUT;
	collide_prims();
	if (on_track) along = collide_track(seg);
	else collide_bounds();
	if (mode == MODE_DEATHMATCH) {
		float r = length(p.xz);
		if (r < arena_radius) {
			float slope = 2.0 * arena_curve * r;
			vec3 n = normalize(vec3(-slope * p.x / max(r, 1e-4), 1.0, -slope * p.z / max(r, 1e-4)));
			float d = (p.y - (arena_y + arena_curve * r * r)) * n.y;
			if (d < R && d > -4.0) world_contact(n, R - d, vec3(0), restitution, friction, 0.0);
		}
	}

	hear(i);
	fx = max(fx - pc.dt * 3.0, 0.0);

	// --- rules --------------------------------------------------------------------------------
	uint gate = (s.x >> 8) & 0xFFu;
	bool die = false;
	float die_data = 0.0;
	if (on_track && running) {
		float spd = dot(v, normalize(T[seg * 3u + 3u].xyz - T[seg * 3u].xyz));
		if (st == ST_ACTIVE) {
			// Nudge anything that stops making progress, harder the longer it has been stuck.
			stuck = spd < 1.2 ? stuck + pc.dt : max(stuck - 3.0 * pc.dt, 0.0);
			if (stuck > 1.2) {
				vec3 fw = normalize(T[seg * 3u + 3u].xyz - T[seg * 3u].xyz);
				float side = hash_f(i * 13u + pc.step / 90u) * 2.0 - 1.0;
				v += (fw * 7.0 + cross(fw, vec3(0, 1, 0)) * side * 9.0 + vec3(0, 3.5, 0)) * pc.dt * min(stuck, 4.0);
			}
			if (mode == MODE_KNOCKOUT) {
				int g = int(gate);
				if (g < gate_total && along >= gate_s(g)) {
					if (gate_closed[g] != 0u) { die = true; die_data = along; }
					else { atomicAdd(gate_count[g], 1u); gate++; }
				}
				// A shut gate sends a wave back up the track that takes out everyone who missed it.
				if (!die && int(gate) < gate_total && gate_closed[gate] != 0u) {
					float reach = float(pc.step - gate_closed[gate]) * pc.dt * wave_speed;
					if (gate_s(int(gate)) - along < reach) { die = true; die_data = along; }
				}
			}
			if (!die && along >= finish_s) {
				float ds = max(spd * pc.dt, 1e-4);
				emit(EV_FINISH, i, clamp(1.0 - (along - finish_s) / ds, 0.0, 1.0), along, 0u);
				st = ST_FINISHED;
				fx = 1.0;
			}
		}
		if (along >= track_end_s) st = ST_GONE;
	} else if (mode == MODE_DEATHMATCH && running && st == ST_ACTIVE) {
		if (length(p.xz) > storm_radius) { hp -= pc.dt * 2.2; fx = max(fx, 0.8); }
		hp = min(hp + pc.dt * 0.004, 1.0);
		if (hp <= 0.0 || p.y < kill_y) die = true;
	} else if (mode == MODE_PLINKO && running && st == ST_ACTIVE) {
		// A marble balanced on a peg gets a hop every half second, harder each time, until it falls clear.
		stuck = length(v) < 0.9 ? stuck + pc.dt : max(stuck - 0.5 * pc.dt, 0.0);
		if (stuck > 0.5 && (pc.step + i) % 120u == 0u)
			v += (vec3(hash_f(i + pc.step), 0.55, hash_f(i * 3u + pc.step)) - vec3(0.5, 0, 0.5)) * vec3(9.0, 6.0, 3.0) * min(1.0 + stuck, 4.0);
		if (p.y < slot_y) {
			float u = clamp((p.x - bounds_min.x) / (bounds_max.x - bounds_min.x), 0.0, 0.99999);
			float ds = max(-v.y * pc.dt, 1e-4);
			emit(EV_FINISH, i, clamp(1.0 - (slot_y - p.y) / ds, 0.0, 1.0), floor(u * slot_count), 0u);
			st = ST_FINISHED;
			fx = 1.0;
		}
	}
	if (mode == MODE_PLINKO) {
		// Nobody drops out unscored: a player who slips past the closed hopper goes back in at the top.
		if (st == ST_ACTIVE && (p.y < kill_y || (!running && p.y < spawn_pos.y - 31.0))) {
			uint h = hash_u(i * 2654435761u + pc.step);
			p = spawn_pos + (vec3(hash_f(h), hash_f(h + 1u), hash_f(h + 2u)) * 2.0 - 1.0) * spawn_half;
			v = vec3(0, -1, 0);
			atomicAdd(rescued, 1u);
		} else if (p.y < kill_y) st = ST_GONE;
	}
	if (coins && running && st == ST_ACTIVE && p.y < -1.6 && p.z > bed_front) {   // over the front edge
		emit(EV_FINISH, i, clamp(1.0 - (-1.6 - p.y) / max(-v.y * pc.dt, 1e-4), 0.0, 1.0), 1.0, 0u);
		st = ST_FINISHED;
		fx = 1.0;
	}
	if (coins && p.y < kill_y) {
		// House coins are recycled so the pile never runs dry. A player coin only scores over the front edge;
		// one squeezed out anywhere else goes back on the shelf.
		if (st == ST_HOUSE || st == ST_ACTIVE) {
			uint h = hash_u(i * 2654435761u + pc.step);
			vec3 r = vec3(hash_f(h), hash_f(h + 1u), hash_f(h + 2u)) * 2.0 - 1.0;
			p = spawn_pos + r * spawn_half;
			v = vec3(0, -1, 0);
		} else st = ST_GONE;
	}
	if (die) {
		uint k = hitter;
		if (k > 0u) atomicAdd(kills[k - 1u], 1u);
		emit(EV_ELIM, i, 0.0, die_data, k);
		st = ST_DYING;
		stuck = 0.0;
		fx = 1.0;
	}
	// Safety net: a body that ever becomes invalid is put back at the spawn point, never lost.
	if (any(isnan(p)) || any(isnan(v)) || any(greaterThan(abs(p), vec3(20000.0)))) {
		uint h = hash_u(i * 2654435761u + pc.step);
		p = spawn_pos + qrot(spawn_quat, (vec3(hash_f(h), hash_f(h + 1u), hash_f(h + 2u)) * 2.0 - 1.0) * spawn_half);
		v = vec3(0); w = vec3(0); seg = 0u; hp = 1.0;
		atomicAdd(rescued, 1u);
	}

	vec4 q = Q_in[i];
	float wl = length(w);
	if (wl > 80.0) { w *= 80.0 / wl; wl = 80.0; }
	if (coins) {   // spin flat on the pile, tumble in free fall
		bool falling = v.y < -4.0;
		vec3 ax = falling ? normalize(vec3(hash_f(i) - 0.5, 0.1, hash_f(i + 9u) - 0.5)) : vec3(0, 1, 0);
		if (falling) q = normalize(qmul(qaxis(ax, 9.0 * pc.dt), q));
		else {   // ease back to lying flat
			vec3 up = qrot(q, vec3(0, 1, 0));
			if (up.y < 0.0) up = -up;
			vec3 tilt = vec3(hash_f(i * 5u) - 0.5, 0.0, hash_f(i * 5u + 1u) - 0.5) * 0.10;
			vec3 tq = cross(up, normalize(rest_n + tilt));
			q = normalize(vec4(tq * 0.06, 0.0) * q.w + q + vec4(cross(tq * 0.06, q.xyz), -dot(tq * 0.06, q.xyz)));
		}
	} else if (wl > 1e-4) q = normalize(qmul(qaxis(w / wl, wl * pc.dt), q));

	P_out[i] = vec4(p, along);
	V_out[i] = vec4(v, hp);
	Q_out[i] = q;
	W_out[i] = vec4(w, stuck);
	// How crowded and how buried it is, eased over a few steps; only used to shade the pile.
	ivec2 was = ivec2((s.x >> 16) & 0xFFu, s.x >> 24);
	ivec2 now = ivec2(clamp(vec2(contacts / 6.0, above / 3.0), 0.0, 1.0) * 255.0);
	uvec2 shade = uvec2(was + (now - was) / 8 + sign(now - was));
	S_out[i] = uvec4(st | (gate << 8) | (shade.x << 16) | (shade.y << 24), seg, hitter, floatBitsToUint(fx));
}
