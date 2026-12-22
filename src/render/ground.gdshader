shader_type spatial;
render_mode fog_disabled;
// Textured floor near the action that dissolves into the photographed environment further out, so there is no horizon seam.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D env_map : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float uv_scale = 0.05;
uniform float rough = 0.6;
uniform float metal = 0.0;
uniform float env_energy = 1.0;
uniform float peak = 2.0;
uniform float fade_near = 70.0;
uniform float fade_far = 420.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	vec2 uv = wpos.xz * uv_scale;
	vec3 d = wpos - CAMERA_POSITION_WORLD;
	float t = smoothstep(fade_near, fade_far, length(d));
	vec3 dir = normalize(d);
	vec2 suv = vec2(atan(dir.x, -dir.z) / TAU, acos(clamp(dir.y, -1.0, 1.0)) / PI);
	vec3 arm = texture(arm_tex, uv).rgb;
	ALBEDO = texture(albedo_tex, uv).rgb * tint * (1.0 - t);
	AO = arm.r; ROUGHNESS = mix(clamp(arm.g * rough * 1.6, 0.04, 1.0), 1.0, t); METALLIC = metal * (1.0 - t);
	SPECULAR = 0.5 * (1.0 - t);
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = 0.5 * (1.0 - t);
	vec3 e = textureLod(env_map, suv, 0.0).rgb * env_energy;   // same highlight roll-off as sky.gdshader
	float l = max(dot(e, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
	float over = max(l - 0.45, 0.0);
	EMISSION = e * (min(l, 0.45) + over / (1.0 + over / (peak - 0.45))) / l * t;
}
