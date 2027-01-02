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
uniform vec3 hole = vec3(0.0);     // Frozen Kingdom: middle x and z and radius of the hole in the ice. Radius 0: no ice here at all.
#include "res://scripts/view/hole.gdshaderinc"
const float ROUGH[16] = {0.7, 0.46, 0.44, 0.55, 0.9, 0.38, 0.72, 0.85, 1.0, 0.95, 0.25, 0.95, 0.85, 1.0, 0.85, 1.0};
varying vec3 wp;
varying float facing_up;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing_up = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
}

vec3 linear(vec3 c) { return OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2)); }

// Thick clear ice, looked into: a polished top with scratches and frost, white cracks below it, trapped air. Low graphics go without
// the scratches, the air and the sky: every look at a picture counts there.
vec3 lake_ice(vec3 to, out float gloss) {
	vec2 p = wp.xz;
	vec2 in_ = to.xz / max(0.35, -to.y);          // how far one looks sideways for every metre down
	float away = length(p - hole.xy) - hole.z;
	float wide = texture(clouds, p / 31.0 + 0.2).g;
	float deep = texture(clouds, (p + in_ * 1.6) / 17.0).g;
	vec3 c = mix(vec3(0.13, 0.43, 0.64), vec3(0.42, 0.74, 0.87), smoothstep(0.36, 0.66, deep * 0.4 + wide * 0.6));
	// Cracks: some run on for metres, most fade away. Each has a bright edge above and a sheet of light going down.
	vec2 bend = texture(clouds, p / 5.0).gr - 0.5;
	float some = smoothstep(0.47, 0.60, texture(clouds, p / 23.0 + 0.6).g + 0.22 * smoothstep(2.6, 0.0, away));
	float top = texture(clouds, (p + bend * 0.28) / 12.0).r;
	float low = texture(clouds, (p + bend * 0.28 + in_ * 0.34) / 12.0).r;
	c = mix(c, vec3(0.64, 0.89, 0.97), smoothstep(0.060, 0.0, low) * 0.60 * some);
	c = mix(c, vec3(0.93, 0.985, 1.0), smoothstep(0.016, 0.004, top) * (0.05 + 0.93 * some));
#ifndef LOW
	// Strings of air bubbles.
	vec2 b = (p + in_ * 0.45) * 2.3;
	vec2 cell = floor(b);
	vec2 dice = fract(sin(vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)))) * 43758.5453);
	float r = 0.05 + 0.13 * dice.x * dice.y;
	float d = length(fract(b) - 0.25 - 0.5 * dice);
	float air = step(0.62, fract(dice.x * 7.3 + dice.y * 3.1)) * smoothstep(0.35, 0.60, texture(clouds, p / 19.0 + 0.8).g);
	c = mix(c, vec3(0.86, 0.96, 1.0), air * (smoothstep(0.045, 0.0, abs(d - r)) * 0.55 + smoothstep(r, 0.0, d) * 0.22));
	// Skates have been here.
	vec2 s1 = vec2(length(p - vec2(4.0, 71.0)), length(p - vec2(66.0, 2.0)));
	vec2 line = abs(fract(s1 * vec2(0.83, 0.61) + bend.x * 0.10) - 0.5);
	float skate = max(smoothstep(0.022, 0.0, line.x) * smoothstep(0.53, 0.66, texture(clouds, p / 15.0).g), smoothstep(0.018, 0.0, line.y) * smoothstep(0.53, 0.66, texture(clouds, p / 15.0 + 0.5).g));
	c += vec3(0.30, 0.36, 0.38) * skate * 0.55;
#endif
	// Frost and blown snow in patches, thick around the hole.
	vec4 snow = texture(surfaces, vec3(p / 4.0, 9.0));
	float fine = texture(clouds, p / 3.1).g;
	float frost = smoothstep(0.56, 0.80, wide * 0.62 + fine * 0.30 + (snow.b - 0.5) * 0.35 + 0.08);
	float rim = smoothstep(1.5, 0.0, away + (fine - 0.5) * 1.9);
	float cover_ = clamp(frost * 0.75 + rim * 0.95, 0.0, 1.0);
#ifndef LOW
	// The sky in the polish: broad streaks that wander when the camera moves.
	float sky = smoothstep(0.47, 0.70, texture(clouds, p / 43.0 + to.xz * 0.45 + vec2(0.1, 0.3)).g);
	c += vec3(0.30, 0.37, 0.40) * sky * 0.55 * (1.0 - cover_);
#endif
	c = mix(c, vec3(0.90, 0.965, 1.0) * (0.72 + snow.b * 0.55), cover_ * 0.88);
	gloss = 1.0 - cover_;
	return c;
}

// Crystals that flash up one after the other.
float glitter(vec2 p) {
	vec2 cell = floor(p * 5.0);
	float dice = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
	float d = length(fract(p * 5.0) - 0.5);
	return step(0.93, dice) * smoothstep(0.20, 0.0, d) * pow(max(0.0, sin(TIME * (0.8 + dice) + dice * 900.0)), 12.0);
}

void fragment() {
	if (hole.z > 0.0 && wp.y < 0.3) {
		if (in_hole(wp.xz - hole.xy, hole.z)) discard;
		// Two of the snowflakes that lie on the ice would be cut in half.
		if (!can_fade && wp.y > 0.07 && length(wp.xz - hole.xy) < hole.z + 3.6) discard;
	}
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
	float polish = 0.0;
	if (hole.z > 0.0 && facing_up > 0.55 && kind == 0 && COLOR.r < COLOR.b * 1.2) {
		// Everything but the signs here is ice or snow: no grey, no brown. The dark places are blue, the bright ones white.
		float grey = dot(col, vec3(0.30, 0.45, 0.25));
		vec3 cold = mix(linear(vec3(0.20, 0.47, 0.70)), linear(vec3(0.70, 0.87, 0.97)), smoothstep(0.05, 0.42, grey));
		col = mix(cold, vec3(0.93, 0.97, 1.0), smoothstep(0.42, 0.95, grey));
		// Blown clear in places: there the paving shines.
		polish = smoothstep(0.52, 0.34, cloud + (t.b - 0.5) * 0.25);
		col = mix(col, col * linear(vec3(0.80, 0.93, 1.0)), polish);
		rough = mix(rough, 0.22, polish);
	}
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
		float gloss;
		col = linear(lake_ice(normalize(wp - CAMERA_POSITION_WORLD), gloss)) * light;
		rough = mix(0.9, 0.10, gloss);
		ROUGHNESS = rough;
		SPECULAR = mix(0.15, 0.6, gloss);
		t.rg = vec2(0.5) + (texture(surfaces, vec3(wp.xz / 4.0, 9.0)).rg - 0.5) * (1.0 - gloss) * 0.7;      // smooth but for the frost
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
	if (hole.z > 0.0 && facing_up > 0.55) EMISSION += vec3(0.75, 0.9, 1.0) * glitter(wp.xz);
	ALBEDO = col * tone;
#ifdef LOW
	ALBEDO = lit(ALBEDO, EMISSION, NORMAL, VIEW, ROUGHNESS, INV_VIEW_MATRIX);
#endif
}
