#[compute]
#version 450
#include "common.glslinc"
layout(local_size_x = 256) in;
// arg0 = 0: empty the neighbour grid. arg0 = 1: empty the ranking histogram and per-frame counters.
void main() {
	uint i = gl_GlobalInvocationID.x;
	if (pc.arg0 == 0u) {
		if (i <= GRID_CELLS) cell_start[i] = 0u;
	} else if (i < 2048u) {
		hist[i] = 0u;
		if (i == 0u) {
			alive_count = 0u; leader_count = 0u; trailer_count = 0u;
			for (int k = 0; k < 8; k++) if (k != 5) lod_count[k] = 0u;
		}
	}
}
