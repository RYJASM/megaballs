#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// Finds the leading and trailing bodies without reading 200k rows back to the CPU:
// arg0 = 0 histogram the ranking key, 1 pick thresholds, 2 collect bodies beyond them.
#define PICKS 64u

float key_of(uint i) {
	if (mode == MODE_RACE || mode == MODE_KNOCKOUT) return P_in[i].w;
	if (mode == MODE_DEATHMATCH) return float(min(kills[i], 60u)) + clamp(V_in[i].w, 0.0, 1.0) * 0.9;
	if (mode == MODE_PLINKO) return -P_in[i].y;
	return P_in[i].z;
}
void main() {
	uint i = gl_GlobalInvocationID.x;
	if (pc.arg0 == 1u) {
		if (i != 0u) return;
		uint acc = 0u, hi = 0u, lo = 2047u;
		for (int b = 2047; b >= 0; b--) { acc += hist[b]; hi = uint(b); if (acc >= PICKS) break; }
		acc = 0u;
		for (int b = 0; b < 2048; b++) { acc += hist[b]; lo = uint(b); if (acc >= PICKS) break; }
		thresh_hi = hi; thresh_lo = lo;
		acc = 0u;
		uint mid = 0u;   // where the middle of the field is, for the pack camera
		for (int b = 0; b < 2048; b++) { acc += hist[b]; mid = uint(b); if (acc * 2u >= alive_count) break; }
		lod_count[7] = mid;
		return;
	}
	if (i >= body_count || (S_in[i].x & 0xFFu) != ST_ACTIVE) return;
	float key = key_of(i);
	uint b = uint(clamp((key - key_min) / max(key_max - key_min, 1e-4), 0.0, 1.0) * 2047.0);
	if (pc.arg0 == 0u) {
		atomicAdd(hist[b], 1u);
		atomicAdd(alive_count, 1u);
		return;
	}
	if (b >= thresh_hi) {
		uint k = atomicAdd(leader_count, 1u);
		if (k < 256u) { picks[k * 2u] = vec4(P_in[i].xyz, float(i)); picks[k * 2u + 1u] = vec4(V_in[i].xyz, key); }
	}
	if (b <= thresh_lo) {
		uint k = atomicAdd(trailer_count, 1u);
		if (k < 256u) { picks[512u + k * 2u] = vec4(P_in[i].xyz, float(i)); picks[513u + k * 2u] = vec4(V_in[i].xyz, key); }
	}
}
