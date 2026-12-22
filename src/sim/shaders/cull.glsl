#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// Frustum-cull bodies, choose a level of detail by on-screen size and write MultiMesh instances.
// arg0 = 0 build instances, arg0 = 1 publish counts to the indirect draw commands. farg = seconds to extrapolate.
layout(set = 1, binding = 0, std430) restrict writeonly buffer I0 { float inst0[]; };
layout(set = 1, binding = 1, std430) restrict writeonly buffer I1 { float inst1[]; };
layout(set = 1, binding = 2, std430) restrict writeonly buffer I2 { float inst2[]; };
layout(set = 1, binding = 3, std430) restrict writeonly buffer I3 { float inst3[]; };
layout(set = 1, binding = 4, std430) restrict writeonly buffer I4 { float inst4[]; };
layout(set = 1, binding = 5, std430) restrict buffer C0 { uint cmd0[]; };
layout(set = 1, binding = 6, std430) restrict buffer C1 { uint cmd1[]; };
layout(set = 1, binding = 7, std430) restrict buffer C2 { uint cmd2[]; };
layout(set = 1, binding = 8, std430) restrict buffer C3 { uint cmd3[]; };
layout(set = 1, binding = 9, std430) restrict buffer C4 { uint cmd4[]; };

#define cam_pos U[20].xyz
#define px_scale U[20].w       // projected pixels of a 1 m radius at 1 m
#define plane(i) U[21 + (i)]
#define shadow_range U[27].x
#define lod_bias U[27].y
#define focus_id int(U[27].z)
#define tag_mask uint(U[27].w)
#define watch_id(k) int(U[29 + (k) / 4][(k) % 4])   // marbles whose name is on screen; always reported, wherever they are
#define WATCH_ROW 1186

const uint CAP[5] = uint[5](6144u, 40960u, 131072u, 262144u, 131072u);

#define WRITE(buf) for (int k = 0; k < 20; k++) buf[o + uint(k)] = d[k];

void main() {
	if (pc.arg0 == 1u) {
		if (gl_GlobalInvocationID.x != 0u) return;
		cmd0[1] = min(lod_count[0], CAP[0]); cmd1[1] = min(lod_count[1], CAP[1]);
		cmd2[1] = min(lod_count[2], CAP[2]); cmd3[1] = min(lod_count[3], CAP[3]);
		cmd4[1] = min(lod_count[4], CAP[4]);
		spare0 = tag_mask;
		for (int k = 0; k < 16; k++) {
			int id = watch_id(k);
			bool ok = id >= 0 && id < int(body_count);
			picks[WATCH_ROW + k * 2] = ok ? vec4(P_in[id].xyz, float(id)) : vec4(0, 0, 0, -1);
			picks[WATCH_ROW + 1 + k * 2] = ok ? vec4(V_in[id].xyz, float(S_in[id].x & 0xFFu)) : vec4(0);
		}
		return;
	}
	uint i = gl_GlobalInvocationID.x;
	if (i >= body_count) return;
	uint st = S_in[i].x & 0xFFu;
	if (int(i) == focus_id) {   // the spotlighted player is reported wherever they are in the field
		picks[1024] = vec4(P_in[i].xyz, float(st));
		picks[1025] = vec4(V_in[i].xyz, P_in[i].w);
	}
	if (st == ST_EMPTY || st == ST_GONE) return;
	vec3 vel = V_in[i].xyz;
	vec3 pos = P_in[i].xyz + (st == ST_DYING ? vec3(0) : vel * pc.farg);
	float r = radius;
	float fx = uintBitsToFloat(S_in[i].w);
	if (st == ST_DYING) {   // swell, flash, vanish
		float t = W_in[i].w / 0.4;
		r *= t < 0.3 ? 1.0 + t * 1.6 : max(1.48 * (1.0 - (t - 0.3) / 0.7), 0.0);
		fx = 2.0;
	}
	float dist = distance(pos, cam_pos);
	bool vis = true;
	for (int k = 0; k < 6; k++) if (dot(plane(k).xyz, pos) + plane(k).w > r) { vis = false; break; }

	vec4 q = Q_in[i];
	vec3 bx = qrot(q, vec3(r, 0, 0)), by = qrot(q, vec3(0, r, 0)), bz = qrot(q, vec3(0, 0, r));
	uvec4 lk = look[i];
	vec4 col = unpackUnorm4x8(lk.x);
	float hp = mode == MODE_DEATHMATCH ? clamp(V_in[i].w, 0.0, 1.0) : 1.0;
	float hl = int(i) == focus_id ? 1.0 : 0.0;
	float d[20] = float[20](bx.x, by.x, bz.x, pos.x, bx.y, by.y, bz.y, pos.y, bx.z, by.z, bz.z, pos.z,
		col.r, col.g, col.b, fx + shuffle_flash, float(lk.y) + float((S_in[i].x >> 16) & 0xFFu) / 256.0,
		float(lk.z & 0xFFFFu) / 65535.0, hp, hl * 2.0 + float(S_in[i].x >> 24) / 256.0);   // see marble.gdshader for the packing

	if (dist < shadow_range) {   // shadow casters may sit just outside the view
		uint k = atomicAdd(lod_count[4], 1u);
		if (k < CAP[4]) { uint o = k * 20u; WRITE(inst4) }
	}
	if (!vis) return;
	float px = r * px_scale / max(dist, 0.05) * lod_bias;
	// Close enough to read a name tag on. In a crowd only every so many marbles qualify, by a fixed lottery, so it is
	// the same ones from frame to frame and names stay put.
	if (st == ST_ACTIVE && px > 9.0 * lod_bias && (hash_u(i * 2654435761u) & tag_mask) == 0u) {
		uint k = atomicAdd(lod_count[6], 1u);
		if (k < 48u) { picks[1026u + k * 2u] = vec4(P_in[i].xyz, float(i)); picks[1027u + k * 2u] = vec4(vel, px); }
	}
	if (px > 26.0) {
		uint k = atomicAdd(lod_count[0], 1u);
		if (k < CAP[0]) { uint o = k * 20u; WRITE(inst0) return; }
	}
	if (px > 8.0) {
		uint k = atomicAdd(lod_count[1], 1u);
		if (k < CAP[1]) { uint o = k * 20u; WRITE(inst1) return; }
	}
	if (px > 3.0) {
		uint k = atomicAdd(lod_count[2], 1u);
		if (k < CAP[2]) { uint o = k * 20u; WRITE(inst2) return; }
	}
	uint k = atomicAdd(lod_count[3], 1u);
	if (k < CAP[3]) { uint o = k * 20u; WRITE(inst3) }
}
