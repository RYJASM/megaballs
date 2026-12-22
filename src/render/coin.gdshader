shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Coin pusher tokens. House coins are plain gold; player coins carry an enamel face in their colour.
varying flat vec4 v_col;
varying flat vec4 v_cus;
varying vec3 v_pos;
varying vec3 v_nrm;

void vertex() { v_col = COLOR; v_cus = INSTANCE_CUSTOM; v_pos = VERTEX; v_nrm = NORMAL; }

float star(vec2 p, float n, float m) {
	float a = atan(p.y, p.x), an = PI / n, en = PI / m;
	a = mod(a, 2.0 * an) - an;
	vec2 q = length(p) * vec2(cos(a), abs(sin(a)));
	q -= vec2(cos(an), sin(an)) * 0.36;
	q += vec2(cos(en), sin(en)) * clamp(-dot(q, vec2(cos(en), sin(en))), 0.0, 0.36 * sin(an) / sin(en));
	return length(q) * sign(q.x);
}

void fragment() {
	bool house = v_cus.x > 8.5;
	float r = length(v_pos.xz);
	float face = smoothstep(0.7, 0.9, abs(v_nrm.y));
	vec3 gold = vec3(1.0, 0.62, 0.17);
	vec3 metal = house ? gold : vec3(0.93, 0.90, 0.84);
	float ridge = smoothstep(0.80, 0.83, r) - smoothstep(0.93, 0.97, r) * 0.5;
	float emblem = smoothstep(0.02, -0.02, star(v_pos.xz * 0.92, 5.0, 3.0));
	float reed = 0.5 + 0.5 * sin(atan(v_pos.z, v_pos.x) * 90.0);
	vec3 col = pow(v_col.rgb, vec3(2.2));
	float enamel = house ? 0.0 : face * (1.0 - smoothstep(0.79, 0.81, r)) * (1.0 - emblem);
	ALBEDO = mix(metal * mix(0.72, 1.0, max(ridge, emblem) * face + (1.0 - face) * reed), col, enamel);
	METALLIC = 1.0 - enamel;
	ROUGHNESS = mix(house ? 0.24 : 0.18, 0.06, enamel);
	CLEARCOAT = enamel; CLEARCOAT_ROUGHNESS = 0.02;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	EMISSION = col * enamel * 0.22 + (col + 0.1) * v_col.a * 2.5 + vec3(1.0, 0.85, 0.4) * step(1.5, v_cus.w) * (0.25 + rim * 2.0);
}
