shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never, cull_disabled, blend_add;
// Light: a bright point with a soft halo and faint rays that always faces the camera.
void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_MATRIX[3].z += size * 0.35;        // before what it lights, not half inside it
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float turn = atan(q.y, q.x);
	float rays = 0.5 + 0.5 * sin(turn * 7.0 + 1.3) * sin(turn * 4.0 - 0.7);
	float f = pow(max(0.0, 1.0 - r), 2.4) + rays * pow(max(0.0, 1.0 - r), 1.5) * 0.35;
	vec3 c = mix(COLOR.rgb, vec3(1.0), smoothstep(0.5, 1.0, f) * 0.7);
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
	ALPHA = clamp(f * COLOR.a, 0.0, 1.0);
}
