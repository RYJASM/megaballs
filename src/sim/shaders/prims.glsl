#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// Animate obstacles for this substep and shut knockout gates whose quota is full.
void main() {
	uint i = gl_GlobalInvocationID.x;
	if (i == 0u && mode == MODE_KNOCKOUT && running) {
		for (int g = 0; g < gate_total; g++)
			if (gate_closed[g] == 0u && float(gate_count[g]) >= gate_quota(g)) gate_closed[g] = pc.step;
	}
	if (i >= prim_count) return;
	Prim p = prims[i];
	PrimState s;
	s.pos = vec4(p.pos_shape.xyz, 0.0); s.quat = p.quat; s.vel = vec4(0.0); s.omega = vec4(0.0);
	int m = int(p.axis_motion.w);
	vec3 ax = p.axis_motion.xyz;
	float t = max(pc.time, 0.0);   // everything holds still until the gun, then moves off without a jump
	float w = p.motion.x, amp = p.motion.y, ph = p.motion.z;
	if (m == MO_SPIN) {
		s.quat = qmul(qaxis(ax, w * t + ph), p.quat);
		s.omega.xyz = ax * w;
	} else if (m == MO_SLIDE) {
		s.pos.xyz += ax * amp * sin(w * t + ph);
		s.vel.xyz = ax * amp * w * cos(w * t + ph);
	} else if (m == MO_SWING) {
		float a = amp * sin(w * t + ph);
		vec4 dq = qaxis(ax, a);
		vec3 pivot = p.pos_shape.xyz + qrot(p.quat, vec3(0.0, p.motion.w, 0.0));
		s.quat = qmul(dq, p.quat);
		s.pos.xyz = pivot + qrot(dq, p.pos_shape.xyz - pivot);
		s.omega.xyz = ax * amp * w * cos(w * t + ph);
		s.vel.xyz = cross(s.omega.xyz, s.pos.xyz - pivot);
	} else if (m == MO_GATE) {
		float f = clamp((pc.time - ph) * w, 0.0, 1.0);
		s.pos.xyz += ax * amp * f * f * (3.0 - 2.0 * f);
	}
	if (pc.time < 0.0) { s.vel = vec4(0.0); s.omega = vec4(0.0); }
	prim_state[i] = s;
}
