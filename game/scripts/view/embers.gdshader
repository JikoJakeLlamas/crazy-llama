shader_type spatial;
render_mode diffuse_lambert, specular_disabled, shadows_disabled;
// Sparks, splashes and smoke in one draw call. Their way through the air is a picture: one row for each, one column for each moment.
uniform sampler2D motion : filter_nearest, repeat_disable;
uniform float moment = 0.0;            // 0 to 1, then it starts again

void vertex() {
	ivec2 size = textureSize(motion, 0);
	float k = fract(moment) * float(size.x);
	int row = int(INSTANCE_CUSTOM.x + 0.5);
	vec4 a = texelFetch(motion, ivec2(int(k) % size.x, row), 0);
	vec4 b = texelFetch(motion, ivec2((int(k) + 1) % size.x, row), 0);
	vec4 q = distance(a.xyz, b.xyz) > 1.0 ? a : mix(a, b, fract(k));
	VERTEX = VERTEX * q.w + q.xyz;
}

void fragment() {
	vec3 c = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	ALBEDO = c * COLOR.a;
	EMISSION = c * (1.0 - COLOR.a);
}
