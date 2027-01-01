// Rocks around the lava arena: their orange cracks glow and beat, and the sea of lava lights them from below.
uniform sampler2D picture : source_color, filter_linear_mipmap;
varying float high;

void vertex() {
	high = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec3 c = texture(picture, UV).rgb;
	vec3 l = OUTPUT_IS_SRGB ? pow(c, vec3(2.2)) : c;
	float hot = clamp((l.r - l.b - 0.10) / 0.45, 0.0, 1.0);
	ALBEDO = c;
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
	EMISSION = c * hot * (0.75 + 0.35 * sin(TIME * 1.7 + high * 0.8)) + vec3(0.36, 0.08, 0.01) * smoothstep(0.6, -2.2, high);
#ifdef LOW
	ALBEDO = lit(ALBEDO, EMISSION, NORMAL, VIEW, ROUGHNESS, INV_VIEW_MATRIX);
#endif
}
