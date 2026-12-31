shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
// One material for the whole arena. COLOR.a says what it is: 0 plain, 1/8 ice, 2/8 lava, 3/8 glowing.
uniform bool can_fade = false;
uniform float tone = 0.88;
uniform bool molten = false;       // the lava arena: its two channels light the floor around them
global uniform vec3 focus_pos;
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float bayer(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	int m[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
	return (float(m[i.y * 4 + i.x]) + 0.5) / 16.0;
}

void fragment() {
	vec3 col = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	float kind = COLOR.a * 8.0;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	if (kind > 2.5) {
		EMISSION = col * 0.45;
	} else if (kind > 1.5) {
		float a = sin(wp.x * 1.3 + TIME * 0.7) + sin(wp.z * 1.7 - TIME * 0.9) + sin((wp.x + wp.z) * 2.1 + TIME * 0.5);
		col = mix(col * 0.6, col * 1.1 + vec3(0.2, 0.2, 0.0), smoothstep(-0.6, 1.6, a));
		EMISSION = col * 0.8;
	} else if (kind > 0.5) {
		float s = sin(wp.x * 1.7 + wp.z * 2.9) * sin(wp.x * 3.1 - wp.z * 1.3);
		col = mix(col, vec3(1.0), 0.25 + smoothstep(0.55, 0.6, s) * 0.35);
		ROUGHNESS = 0.15;
		SPECULAR = 0.7;
	}
	if (can_fade) {
		vec3 d = focus_pos - CAMERA_POSITION_WORLD;
		float l = length(d);
		d /= l;
		vec3 q = wp - CAMERA_POSITION_WORLD;
		float along = dot(q, d);
		float off = length(q - d * along);
		if (along < l - 0.6 && wp.y > focus_pos.y + 0.55 && mix(0.12, 1.0, smoothstep(2.2, 3.4, off)) < bayer(FRAGCOORD.xy)) discard;
	}
	if (molten && kind < 0.5) {
		vec2 away = max(abs(vec2(wp.x - 30.0, abs(wp.z - 30.0) - 11.5)) - vec2(4.0, 8.5), 0.0);
		EMISSION = vec3(0.42, 0.12, 0.02) * exp(-length(away) * 0.75) * smoothstep(3.0, 0.0, wp.y) * (0.9 + 0.1 * sin(TIME * 1.3 + wp.z * 0.3));
	}
	ALBEDO = col * tone;
}
