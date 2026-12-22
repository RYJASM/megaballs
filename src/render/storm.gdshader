shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;
// The closing ring in Deathmatch.
uniform vec3 tint : source_color = vec3(1.0, 0.1, 0.4);
void fragment() {
	float h = 1.0 - UV.y * 2.0;           // 1 at the top of the wall
	float lines = pow(0.5 + 0.5 * sin(UV.x * 1400.0 + sin(UV.y * 9.0 + TIME * 2.0) * 2.0 + TIME * 3.0), 6.0);
	float sweep = pow(fract(UV.y * 2.0 + TIME * 0.6), 8.0);
	float fade = pow(clamp(UV.y * 2.0, 0.0, 1.0), 2.2);
	ALBEDO = tint * (0.18 + lines * 0.9 + sweep * 0.8);
	fade *= smoothstep(5.0, 24.0, length(VERTEX));   // see-through right in front of the camera
	ALPHA = fade * 0.55 * clamp(1.0 - h * 0.2, 0.0, 1.0);
}
