#include "res://scripts/view/fade.gdshaderinc"
// One material for the whole arena. COLOR is the colour of the file; COLOR.a * 255 is 4 x the surface + 0 plain, 1 ice, 2 lava, 3 glowing.
// The surfaces are drawn by tools/make_surfaces.py. Red and green: slope, blue: brightness, alpha: how worn.
uniform sampler2DArray surfaces : filter_linear_mipmap, repeat_enable;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform sampler2D shade : filter_linear, repeat_disable;     // how much light reaches the ground next to walls and under decks
uniform bool can_fade = false;
uniform float tone = 0.88;
uniform bool molten = false;       // the lava arena: its two channels light the floor around them
// What has gathered on the floor: snow, moss, oil, ash. Alpha: how much of it. Things that move have none.
uniform vec4 cover : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform int cover_surface = 9;
uniform float wear = 0.5;
uniform vec3 worn : source_color = vec3(0.5);
const float ROUGH[16] = {0.7, 0.46, 0.44, 0.55, 0.9, 0.38, 0.72, 0.85, 1.0, 0.95, 0.25, 0.95, 0.85, 1.0, 0.85, 1.0};
varying vec3 wp;
varying float facing_up;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing_up = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
}

vec3 linear(vec3 c) { return OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2)); }

void fragment() {
	if (can_fade && in_the_way(wp, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) discard;
	vec3 col = linear(COLOR.rgb);
	int code = int(COLOR.a * 255.0 + 0.5);
	int kind = code & 3;
	int what = clamp(code >> 2, 0, 15);
	vec4 t = texture(surfaces, vec3(UV, float(what)));
	float cloud = texture(clouds, wp.xz / 37.0).g;
	float light = mix(1.0, texture(shade, wp.xz / 60.0).r, smoothstep(1.7, 1.1, wp.y) * step(0.5, facing_up));
	float rough = ROUGH[what];
	col = mix(col, col * worn * 2.0, t.a * wear);
	// Never on what one has to recognise: ice, quicksand, warnings, the trampolines.
	if (cover.a > 0.0 && facing_up > 0.55 && kind == 0 && what != 15 && what != 7 && what != 3) {
		vec4 u = texture(surfaces, vec3(wp.xz / 4.0, float(cover_surface)));
		float some = smoothstep(0.0, 0.10, cloud + (t.a - 0.5) * 0.16 + (u.b - 0.5) * 0.30 + (1.0 - light) * 0.35 - 1.0 + cover.a);
		t = mix(t, u, some);
		col = mix(col, cover.rgb, some);
		rough = mix(rough, ROUGH[cover_surface], some);
	}
	col *= t.b * 2.0;
	col *= 0.90 + cloud * 0.20;
	col *= light;
	if (facing_up < 0.5) col *= mix(0.70, 1.0, smoothstep(-2.8, 1.3, wp.y));
	ROUGHNESS = rough;
	SPECULAR = mix(0.45, 0.15, rough);
	if (kind == 3) {
		EMISSION = col * 0.45;
	} else if (kind == 2) {
		float a = sin(wp.x * 1.3 + TIME * 0.7) + sin(wp.z * 1.7 - TIME * 0.9) + sin((wp.x + wp.z) * 2.1 + TIME * 0.5);
		col = mix(col * 0.6, col * 1.1 + vec3(0.2, 0.2, 0.0), smoothstep(-0.6, 1.6, a));
		EMISSION = col * 0.8;
	} else if (kind == 1) {
		// Here and there the shine of polished ice.
		float s = sin(wp.x * 0.62 + wp.z * 1.05 + sin(wp.z * 0.23) * 1.4);
		float some = smoothstep(-0.1, 0.5, sin(wp.x * 0.37 - wp.z * 0.21));
		col = mix(col, vec3(1.0), 0.10 + smoothstep(0.90, 0.93, s) * some * 0.22);
	}
	// The slope of the surface, turned into the plane of this face.
	vec2 n = (t.rg * 2.0 - 1.0);
	vec3 px = dFdx(VERTEX), py = dFdy(VERTEX);
	vec2 ux = dFdx(UV), uy = dFdy(UV);
	vec3 a = cross(py, NORMAL), b = cross(NORMAL, px);
	vec3 along = a * ux.x + b * uy.x, down = a * ux.y + b * uy.y;
	float size = max(dot(along, along), dot(down, down));
	if (size > 1e-14) NORMAL = normalize(NORMAL * sqrt(max(0.05, 1.0 - dot(n, n))) + (along * n.x + down * n.y) * inversesqrt(size) * sign(dot(px, a)));
	if (molten && kind == 0) {
		vec2 away = max(abs(vec2(wp.x - 30.0, abs(wp.z - 30.0) - 11.5)) - vec2(4.0, 8.5), 0.0);
		float near = exp(-length(away) * 0.75);
		EMISSION = vec3(0.42, 0.12, 0.02) * (0.55 + t.b * 0.9) * near * smoothstep(3.0, 0.0, wp.y) * (0.9 + 0.1 * sin(TIME * 1.3 + wp.z * 0.3));
		// Embers glow in the cracks of the rock, most of them near the lava.
		if (what == 12) EMISSION += vec3(1.0, 0.27, 0.03) * smoothstep(0.47, 0.35, t.b) * smoothstep(0.48, 0.66, cloud + near * 0.5) * (0.55 + 0.35 * sin(TIME * 1.1 + cloud * 30.0));
	}
	ALBEDO = col * tone;
#ifdef LOW
	ALBEDO = lit(ALBEDO, EMISSION, NORMAL, VIEW, ROUGHNESS, INV_VIEW_MATRIX);
#endif
}
