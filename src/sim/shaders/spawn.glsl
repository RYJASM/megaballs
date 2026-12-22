#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// Initialise bodies [arg0, arg1). arg2 = state to give them.
void main() {
	uint i = pc.arg0 + gl_GlobalInvocationID.x;
	if (i >= pc.arg1) return;
	uint h = hash_u(i * 7919u + seed_salt);
	vec3 r = vec3(hash_f(h), hash_f(h + 1u), hash_f(h + 2u)) * 2.0 - 1.0;
	vec3 p = spawn_pos + qrot(spawn_quat, r * spawn_half);
	vec3 v = vec3(hash_f(h + 3u) - 0.5, -2.0 * hash_f(h + 4u), hash_f(h + 5u) - 0.5) * 2.0;
	vec3 ax = normalize(vec3(hash_f(h + 6u), hash_f(h + 7u), hash_f(h + 8u)) - 0.499);
	vec4 q = mode == MODE_COINS ? qaxis(vec3(0, 1, 0), hash_f(h + 9u) * 6.28) : qaxis(ax, hash_f(h + 9u) * 6.28);
	P_in[i] = vec4(p, 1.0);
	V_in[i] = vec4(v, 1.0);
	Q_in[i] = q;
	W_in[i] = vec4(0.0);
	S_in[i] = uvec4(pc.arg2, 0u, 0u, 0u);
	kills[i] = 0u;
}
