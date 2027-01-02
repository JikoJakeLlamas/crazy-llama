shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never, cull_back;
// The block of ice around somebody who did not get out in time. `grown` 0 to 1: it closes from below, `split` 0 to 1: before it bursts.
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
uniform float grown = 1.0;
uniform float split = 0.0;
varying vec3 at;
varying vec3 out_;

void vertex() { at = VERTEX; out_ = NORMAL; }

void fragment() {
	vec3 a = abs(out_);
	vec2 uv = a.y > max(a.x, a.z) ? at.xz : a.x > a.z ? at.zy : at.xy;
	float cloud = texture(cells, uv * 0.33 + 0.2).g;
	if (at.y > mix(-0.2, 2.3, grown) + (cloud - 0.5) * 1.1) discard;
	float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float sun = max(0.0, dot(n, vec3(-0.2240, 0.8480, 0.4803)));
	vec3 c = mix(vec3(0.16, 0.55, 0.85), vec3(0.70, 0.93, 1.0), sun * 0.75 + cloud * 0.35);
	float crack = texture(cells, uv * 0.16 + 0.1 + (cloud - 0.5) * 0.12).r;
	c = mix(c, vec3(1.0), smoothstep(0.03, 0.004, crack) * 0.65);
	float burst = smoothstep(0.02 + split * 0.10, 0.0, texture(cells, uv * 0.36 + 0.5).r) * step(0.01, split);
	c = mix(c, vec3(1.0), burst);
	// A sheen that runs over it once in a while.
	float sheen = smoothstep(0.12, 0.0, abs(fract(TIME * 0.45 + at.y * 0.22 + at.x * 0.16) - 0.5) - 0.02);
	float frost = smoothstep(0.52, 0.75, cloud);
	float edge = pow(1.0 - facing, 1.6);
	c = mix(c, vec3(0.90, 0.985, 1.0), edge * 0.7);
	c += vec3(0.35) * sheen * (1.0 - frost);
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
	ALPHA = clamp(0.25 + edge * 0.75 + frost * 0.18 + burst * 0.5 + sheen * 0.25, 0.0, 0.97);
}
