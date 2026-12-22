shader_type sky;
// The photographed environment. Lighting uses it untouched; the visible backdrop has its highlights rolled off
// so windows, signs and the low sun stay bright without burning out behind the text on screen.
uniform sampler2D panorama : source_color, filter_linear, hint_default_black;
uniform float energy = 1.0;
uniform float peak = 2.0;       // brightest value the backdrop may reach

void sky() {
	vec3 c = texture(panorama, SKY_COORDS).rgb * energy;
	if (!AT_CUBEMAP_PASS) {
		const float KNEE = 0.45;
		float l = max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
		float over = max(l - KNEE, 0.0);
		c *= (min(l, KNEE) + over / (1.0 + over / (peak - KNEE))) / l;
	}
	COLOR = c;
}
