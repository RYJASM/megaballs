#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 64) in;
// Counting sort of bodies by cell. arg0: 0 sum blocks of cells, 1 prefix the blocks, 2 finish per-cell
// offsets, 3 scatter solid bodies into cell order and carry everything else over unchanged.
void main() {
	uint i = gl_GlobalInvocationID.x;
	const uint blocks = GRID_CELLS / GRID_BLOCK;
	if (pc.arg0 == 0u) {
		if (i >= blocks) return;
		uint sum = 0u;
		for (uint k = 0u; k < GRID_BLOCK; k++) sum += cell_start[i * GRID_BLOCK + k];
		block_sum[i] = sum;
	} else if (pc.arg0 == 1u) {
		if (i != 0u) return;
		uint acc = 0u;
		for (uint k = 0u; k < blocks; k++) { uint c = block_sum[k]; block_sum[k] = acc; acc += c; }
		cell_start[GRID_CELLS] = acc;
	} else if (pc.arg0 == 2u) {
		if (i >= blocks) return;
		uint acc = block_sum[i];
		for (uint k = 0u; k < GRID_BLOCK; k++) {
			uint c = cell_start[i * GRID_BLOCK + k];
			cell_start[i * GRID_BLOCK + k] = acc;
			acc += c;
		}
	} else {
		if (i >= body_count) return;
		uvec2 bc = body_cell[i];
		if (bc.x != END) {
			uint d = cell_start[bc.x] + bc.y;
			sort_p[d] = vec4(P_in[i].xyz, uintBitsToFloat(i));
			sort_v[d] = V_in[i];
			sort_w[d] = W_in[i];
			return;
		}
		uvec4 s = S_in[i];
		vec4 wi = W_in[i];
		if ((s.x & 0xFFu) == ST_DYING) { wi.w += pc.dt; if (wi.w > 0.4) s.x = ST_GONE; }
		P_out[i] = P_in[i]; V_out[i] = V_in[i]; Q_out[i] = Q_in[i]; W_out[i] = wi; S_out[i] = s;
	}
}
