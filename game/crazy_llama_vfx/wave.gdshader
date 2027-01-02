shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never, cull_disabled;
// Flat on the ground: a soft ring that runs outwards, or with `burnt` the dark mark of an explosion.
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
uniform bool burnt = false;

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float n = texture(cells, q * 0.21 + 0.3).g - 0.5;
	vec3 c = COLOR.rgb;
	if (burnt) {
		float f = smoothstep(1.0, 0.45, r + n * 0.8);
		ALPHA = clamp(f * COLOR.a * (0.85 + n), 0.0, 0.85);
	} else {
		float w = r + n * 0.05;
		ALPHA = (smoothstep(0.55, 0.93, w) * smoothstep(1.0, 0.95, w) + smoothstep(0.50, 0.66, w) * smoothstep(0.72, 0.66, w) * 0.28) * COLOR.a;
		c = mix(c, vec3(1.0), smoothstep(0.86, 0.94, w) * 0.45);
	}
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
}
