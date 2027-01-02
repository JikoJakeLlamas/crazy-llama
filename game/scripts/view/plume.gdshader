shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never, cull_back, skip_vertex_transform;
// Smoke, steam and mist that go on for ever. The graphics card alone moves them, see plumes.gd for what each number means.
#include "res://crazy_llama_vfx/puff.gdshaderinc"
uniform float moment = 0.0;
uniform float strength = 1.0;
varying vec3 at;
varying vec3 out_;
varying float bump;
varying vec4 tint;

float dice(float a, float b) { return fract(sin(a * 127.1 + b * 311.7) * 43758.5453); }

void vertex() {
	float phase = INSTANCE_CUSTOM.x, life = INSTANCE_CUSTOM.y, rise = INSTANCE_CUSTOM.z, size = INSTANCE_CUSTOM.w;
	float base = MODEL_MATRIX[0].x, spread = MODEL_MATRIX[1].y, hot = MODEL_MATRIX[2].z;
	float t = moment / life + phase;
	float age = fract(t), turn = floor(t);
	vec2 a = vec2(dice(phase, turn), dice(phase + 3.7, turn)), b = vec2(dice(phase + 7.1, turn), dice(phase + 9.3, turn));
	vec3 from = MODEL_MATRIX[3].xyz;
	from.xz += vec2(cos(a.x * 6.2832), sin(a.x * 6.2832)) * sqrt(a.y) * base;
	from.y += rise * (1.0 - pow(1.0 - age, 1.5));
	// Outwards, a little wind, and it wavers.
	from.xz += (b - 0.5) * 2.0 * spread * age + vec2(0.35, -0.22) * rise * age * age * 0.5;
	from.x += sin(age * 5.0 + phase * 20.0) * 0.12 * size;
	float s = size * mix(0.45, 1.30, sqrt(age)) * (0.8 + 0.4 * b.x);
	float r = a.x * 6.2832 + age * (b.y - 0.5) * 2.5, q = b.x * 6.2832;
	mat3 m = mat3(vec3(cos(r), 0.0, -sin(r)), vec3(0.0, 1.0, 0.0), vec3(sin(r), 0.0, cos(r))) * mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(q), sin(q)), vec3(0.0, -sin(q), cos(q)));
	at = VERTEX * 2.0;
	bump = lumps(at);
	out_ = m * NORMAL;
	// What hardly rises is mist: it lies flat and wide.
	vec3 flat_ = mix(vec3(1.5, 0.28, 1.5), vec3(1.0), smoothstep(0.9, 1.8, rise));
	VERTEX = (VIEW_MATRIX * vec4(from + m * (VERTEX + NORMAL * bump * 0.06) * s * flat_, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * out_);
	tint = COLOR;
	tint.rgb = mix(tint.rgb, mix(vec3(1.0, 0.72, 0.20), vec3(0.95, 0.34, 0.08), smoothstep(0.0, 0.22, age)), hot * smoothstep(0.42, 0.05, age));
	tint.a *= smoothstep(0.0, 0.10, age) * (1.0 - smoothstep(0.55, 1.0, age)) * strength;
}

void fragment() {
	// Thin smoke stays round and only gets more transparent; eaten away it would be nothing but specks.
	vec4 c = puff(vec4(tint.rgb, mix(tint.a, 1.0, 0.45)), clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), out_, bump, texture(cells, at.xy * 0.19 + at.zx * 0.11 + moment * 0.01).g);
	ALBEDO = OUTPUT_IS_SRGB ? c.rgb : pow(c.rgb, vec3(2.2));
	ALPHA = c.a * tint.a;
}
