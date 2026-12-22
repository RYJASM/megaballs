shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Every marble is shaded as a mathematically perfect sphere whatever mesh carries it: the fragment
// shader intersects the view ray with the unit sphere, so a 20-triangle LOD still lights smoothly.

uniform sampler2D env_map : filter_linear_mipmap, repeat_enable;
uniform float env_energy = 1.0;

varying flat vec4 v_col;
varying flat vec4 v_cus;     // pattern + how crowded, seed, hit points, 2 when highlighted + how buried
varying flat vec3 v_cam;     // camera in marble space
varying flat vec3 v_ax;      // marble axes in view space
varying flat vec3 v_ay;
varying flat vec3 v_az;
varying vec3 v_pos;

void vertex() {
	v_col = COLOR;
	v_cus = INSTANCE_CUSTOM;
	mat3 m = mat3(MODEL_MATRIX);
	float inv = 1.0 / max(dot(m[0], m[0]), 1e-8);
	vec3 rel = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	v_cam = (transpose(m) * rel) * inv;
	mat3 mv = mat3(VIEW_MATRIX) * m;
	v_ax = normalize(mv[0]); v_ay = normalize(mv[1]); v_az = normalize(mv[2]);
	v_pos = VERTEX;
}

float h1(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float vnoise(vec3 x) {
	vec3 i = floor(x), f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h1(i), h1(i + vec3(1,0,0)), f.x), mix(h1(i + vec3(0,1,0)), h1(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h1(i + vec3(0,0,1)), h1(i + vec3(1,0,1)), f.x), mix(h1(i + vec3(0,1,1)), h1(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) { return vnoise(p) * 0.55 + vnoise(p * 2.1 + 3.1) * 0.3 + vnoise(p * 4.3 + 7.7) * 0.15; }
vec3 hue(float h) { return clamp(abs(fract(h + vec3(0.0, 0.6667, 0.3333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0); }

vec3 env(vec3 dir_world, float lod) {
	vec2 uv = vec2(atan(dir_world.x, -dir_world.z) / TAU, acos(clamp(dir_world.y, -1.0, 1.0)) / PI);
	return min(textureLod(env_map, uv, lod).rgb, vec3(12.0)) * env_energy;
}

void fragment() {
	vec3 rd = normalize(v_pos - v_cam);
	float b = dot(v_pos, rd), c = dot(v_pos, v_pos) - 1.0;
	float disc = b * b - c;
	vec3 h = normalize(v_pos + rd * (-b - sqrt(max(disc, 0.0))));
	vec3 n = normalize(v_ax * h.x + v_ay * h.y + v_az * h.z);
	NORMAL = n;

	float seed = v_cus.y;
	int kind = int(v_cus.x);
	float crowd = fract(v_cus.x), lit = step(1.5, v_cus.w), buried = fract(v_cus.w) * (1.0 - lit);
	vec3 c1 = pow(v_col.rgb, vec3(2.2));
	float lum = dot(c1, vec3(0.3, 0.6, 0.1));
	vec3 c2 = mix(hue(fract(seed * 7.13)), vec3(0.95, 0.93, 0.88), step(0.45, fract(seed * 31.7)));
	c2 *= c2;
	float ndv = clamp(dot(n, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 5.0);
	float detail = clamp(1.4 - length(fwidth(h)) * 6.0, 0.0, 1.0);   // drop inner structure when tiny

	ALBEDO = c1; METALLIC = 0.0; ROUGHNESS = 0.08; SPECULAR = 0.6;
	vec3 glow = vec3(0.0);
	if (kind == 0) {          // opaque swirl
		float a = atan(h.z, h.x) + h.y * 2.6 + fbm(h * 2.0 + seed * 20.0) * 1.6;
		float s = mix(0.5, smoothstep(-0.15, 0.15, sin(a * floor(2.0 + seed * 3.0))), 0.35 + 0.65 * detail);
		ALBEDO = mix(c1, c2, s);
	} else if (kind == 1) {   // clear glass with coloured vanes; background is refracted from the sky map
		vec3 dir = refract(rd, h, 0.67);
		vec3 acc = vec3(0.0); float alpha = 0.0;
		if (detail > 0.05) {
			float len = -2.0 * dot(h, dir);
			for (int k = 1; k < 9; k++) {
				vec3 q = h + dir * len * float(k) / 9.0;
				float tw = q.y * 2.4 + seed * 6.28;
				vec2 r = mat2(vec2(cos(tw), sin(tw)), vec2(-sin(tw), cos(tw))) * q.xz;
				float cap = smoothstep(0.86, 0.6, length(q));
				float d = max(smoothstep(0.14, 0.03, abs(r.x)), smoothstep(0.14, 0.03, abs(r.y)) * step(0.4, fract(seed * 5.0))) * cap;
				vec3 vc = mix(c1, c2, step(0.0, r.x * r.y));
				acc += vc * d * (1.0 - alpha) * 0.8; alpha += d * (1.0 - alpha) * 0.8;
			}
		} else { alpha = 0.55; acc = c1 * 0.55; }
		vec3 outw = refract(dir, -normalize(h + dir * -2.0 * dot(h, dir)), 1.5);
		if (dot(outw, outw) < 0.01) outw = dir;
		vec3 vdir = v_ax * outw.x + v_ay * outw.y + v_az * outw.z;
		vec3 bg = env((INV_VIEW_MATRIX * vec4(vdir, 0.0)).xyz, 2.0);
		vec3 tint = mix(vec3(1.0), c1 / max(max(c1.r, c1.g), max(c1.b, 0.05)), 0.55);
		ALBEDO = acc;
		glow = bg * tint * (1.0 - alpha) * (1.0 - fres) * 0.75;
		ROUGHNESS = 0.03;
	} else if (kind == 2) {   // polished metal
		ALBEDO = mix(vec3(0.75), c1 * 1.3 + 0.08, 0.8);
		METALLIC = 1.0;
		ROUGHNESS = 0.14 + 0.16 * smoothstep(0.35, 0.65, fbm(h * 3.0 + seed * 9.0)) + 0.1 * step(0.93, abs(sin(h.y * 9.0)));
	} else if (kind == 3) {   // nebula: glowing dust under clear glass
		vec3 q = h * 0.75 + rd * 0.25;
		float f = fbm(q * 3.2 + seed * 40.0);
		ALBEDO = mix(vec3(0.01, 0.012, 0.03), c1 * 0.6, smoothstep(0.35, 0.8, f));
		glow = c1 * pow(smoothstep(0.42, 0.85, f), 2.0) * 1.8 + c2 * pow(smoothstep(0.5, 0.9, fbm(q * 5.0 - seed * 11.0)), 3.0) * 2.2;
		vec3 g = q * 20.0;
		glow += vec3(step(0.982, h1(floor(g) + seed)) * smoothstep(0.42, 0.12, length(fract(g) - 0.5))) * 2.6 * detail;
	} else if (kind == 4) {   // striped shooter
		float band = smoothstep(0.42, 0.38, abs(h.y));
		ALBEDO = mix(vec3(0.86, 0.84, 0.78), c1, band);
		ALBEDO = mix(ALBEDO, vec3(0.02), smoothstep(0.05, 0.035, abs(abs(h.y) - 0.47)));
	} else {                  // agate
		float f = fbm(h * 2.2 + seed * 30.0);
		float bands = 0.5 + 0.5 * sin((f * 9.0 + h.y * 2.0) * 3.0);
		ALBEDO = mix(c1 * 0.55, mix(c1, c2, 0.65), bands);
		ROUGHNESS = 0.12;
	}
	CLEARCOAT = 0.7; CLEARCOAT_ROUGHNESS = 0.02;
	// Tiny on screen, a mirror finish turns into random white sparks.
	ROUGHNESS = max(ROUGHNESS, 0.42 * (1.0 - detail)); CLEARCOAT *= 0.25 + 0.75 * detail;
	// Marbles packed around this one block the light: dark underneath and between them, so a heap reads as separate balls.
	float up = (INV_VIEW_MATRIX * vec4(n, 0.0)).y;
	float shade = mix(1.0, 0.06 + 0.94 * smoothstep(-0.65, 0.9, up), crowd * (1.0 - 0.6 * lit)) * (1.0 - 0.6 * buried);
	AO = shade; AO_LIGHT_AFFECT = 0.75; SPECULAR *= shade; CLEARCOAT *= shade; ALBEDO *= mix(1.0, shade, 0.45); glow *= mix(1.0, shade, 0.85);
	// Dark names in chat still need to be findable on a dark track.
	glow += c1 * 0.05 + fres * 0.10 * (c1 + 0.1);

	float hp = v_cus.z;
	if (hp < 0.999) {         // battle damage: molten cracks spread as hit points drop
		float cr = 1.0 - smoothstep(0.0, 0.05 + 0.06 * (1.0 - hp), abs(fbm(h * 3.0 + seed * 50.0) - 0.5));
		glow += vec3(2.6, 0.5, 0.05) * cr * (1.0 - hp);
		ALBEDO *= mix(0.5, 1.0, hp);
	}
	glow += (c1 + 0.05) * v_col.a * v_col.a * mix(0.7, 2.2, detail);
	glow += vec3(1.0, 0.85, 0.45) * lit * (0.12 + 1.6 * pow(1.0 - ndv, 2.5));
	EMISSION = glow;
}
