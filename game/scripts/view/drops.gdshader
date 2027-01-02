shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, skip_vertex_transform;
// Lava thrown up by a bubble that bursts. INSTANCE_CUSTOM: which eruption, two random numbers, size.
#include "res://scripts/view/eruption.gdshaderinc"
uniform float moment = 0.0;
varying float cooled;

void vertex() {
	int i = int(INSTANCE_CUSTOM.x + 0.5);
	float seconds;
	vec4 e = eruption(i, moment, seconds);
	float s = (e.w - BURST) * seconds;
	float big = i < 6 ? 1.0 : 1.7;
	float way = INSTANCE_CUSTOM.y * 6.2832;
	vec3 v = vec3(cos(way), 0.0, sin(way)) * mix(0.3, 1.9, INSTANCE_CUSTOM.z) + vec3(0.0, mix(7.2, 3.2, INSTANCE_CUSTOM.z * (0.6 + 0.4 * INSTANCE_CUSTOM.y)), 0.0);
	v *= sqrt(big);
	vec3 at = e.xyz + v * s + vec3(0.0, -4.9 * s * s, 0.0);
	vec3 along = normalize(v - vec3(0.0, 9.8 * s, 0.0));
	float size = INSTANCE_CUSTOM.w * big * step(0.0, s) * step(e.y - 0.3, at.y) * (1.0 - 0.3 * s);
	vec3 p = VERTEX + along * dot(VERTEX, along) * 0.9;
	cooled = s;
	VERTEX = (VIEW_MATRIX * vec4(at + p * size, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * NORMAL);
}

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	vec3 c = mix(vec3(1.0, 0.34, 0.03), vec3(1.0, 0.90, 0.42), smoothstep(0.35, 0.95, facing));
	c = mix(c, mix(vec3(0.32, 0.05, 0.03), vec3(0.96, 0.32, 0.04), facing), smoothstep(0.45, 1.3, cooled));
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
}
