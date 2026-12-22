#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// Predict positions and count bodies per neighbour-grid cell.
void main() {
	uint i = gl_GlobalInvocationID.x;
	if (i >= body_count) return;
	uint st = S_in[i].x & 0xFFu;
	if (!is_solid(st)) { body_cell[i] = uvec2(END, 0u); return; }
	vec4 v = V_in[i];
	v.xyz += gravity * pc.dt;
	v.xyz *= 1.0 - min(air_drag * pc.dt, 0.5);
	if (mode == MODE_DEATHMATCH && running && st == ST_ACTIVE) {
		// Brawl drive: every marble charges in bursts, usually inwards, so fights keep happening.
		vec3 p = P_in[i].xyz;
		float beat = pc.time * 0.85 + hash_f(i) * 4.0;
		uint h = hash_u(i * 31u + uint(beat) * 7919u + seed_salt);
		float a = hash_f(h) * 6.2831853;
		vec2 dir = normalize(vec2(cos(a), sin(a)) - 0.9 * p.xz / max(storm_radius, 1.0));
		float burst = fract(beat) < 0.22 ? 3.2 : 0.45;
		v.xz += dir * brawl_accel * burst * pc.dt;
	}
	float sp = length(v.xyz);
	if (sp > max_speed) v.xyz *= max_speed / sp;
	V_in[i] = v;
	P_in[i].xyz += v.xyz * pc.dt;
	uint c = cell_index(cell_of(P_in[i].xyz));
	body_cell[i] = uvec2(c, atomicAdd(cell_start[c], 1u));
}
