shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never, cull_disabled;
// The icy water in the hole: dark and clear in the middle, green where light falls through the ice at the edge, with small waves,
// the sky in them, and slush along the ice. It lets a little of what swims in it show through.
#include "res://scripts/view/hole.gdshaderinc"
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;      // red: distance to the next crack, green: clouds
uniform float moment = 0.0;
uniform vec3 hole;
varying vec3 wp;

void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

float high(vec2 p) {
	return texture(cells, p * 0.085 + vec2(moment * 0.021, moment * 0.013)).g + texture(cells, p * 0.13 + vec2(-moment * 0.018, moment * 0.026) + 0.4).g
		+ 0.16 * texture(cells, p * 0.40 + vec2(moment * 0.03, -moment * 0.035)).g;
}

void fragment() {
	vec2 p = wp.xz - hole.xy;
	float l = length(p), e = l / hole_radius(atan(p.y, p.x), hole.z);
	float h = high(p);
	vec2 slope = vec2(high(p + vec2(0.07, 0.0)) - h, high(p + vec2(0.0, 0.07)) - h) / 0.07;
	vec3 n = normalize(vec3(-slope.x * 0.55, 1.0, -slope.y * 0.55));
	vec3 to = normalize(wp - CAMERA_POSITION_WORLD);

	float shore = smoothstep(0.45, 1.05, e + (h - 1.08) * 0.25);
	vec3 c = mix(vec3(0.012, 0.115, 0.225), vec3(0.06, 0.47, 0.60), shore);
	// Light that dances below the surface.
	vec2 w = p + slope * 0.25 + to.xz * 0.5;
	float net = min(texture(cells, w * 0.17 + moment * 0.012).r, texture(cells, w * 0.21 - vec2(moment * 0.015, 0.3)).r);
	c += vec3(0.05, 0.22, 0.25) * smoothstep(0.10, 0.0, net) * (0.25 + 0.75 * shore);
	// The sky, more of it where a wave leans away.
	vec3 back = reflect(to, n);
	float mirror = 0.07 + 0.93 * pow(1.0 - max(0.0, dot(-to, n)), 4.0);
	c = mix(c, vec3(0.62, 0.82, 0.93), clamp(mirror + smoothstep(0.15, 0.85, slope.x * 0.8 - slope.y * 0.8) * 0.30, 0.0, 0.85));
	c += vec3(1.0, 0.97, 0.88) * pow(max(0.0, dot(back, vec3(-0.2240, 0.8480, 0.4803))), 160.0) * 1.1;
	// Slush: crumbs of ice that the water pushes against the edge.
	float crumbs = texture(cells, p * 0.95 + vec2(sin(moment * 0.5), cos(moment * 0.4)) * 0.012).r;
	float slush = smoothstep(0.91, 1.01, e + (texture(cells, p * 0.18 + 0.2).g - 0.5) * 0.24);
	c = mix(c, mix(vec3(0.46, 0.76, 0.86), vec3(0.93, 0.985, 1.0), smoothstep(0.06, 0.22, crumbs)), slush * smoothstep(0.02, 0.10, crumbs) * 0.9);
	c = mix(c, vec3(0.90, 0.98, 1.0), smoothstep(0.018, 0.0, abs(e - 0.975 - 0.009 * sin(moment * 1.7 + l))) * 0.6);
	// Less light right under the edge that the sun comes over.
	c *= mix(1.0, 0.62, smoothstep(0.89, 1.0, e) * smoothstep(0.1, 0.9, dot(p / max(l, 0.01), vec2(-0.42, 0.90))));
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
	ALPHA = mix(0.80, 0.94, max(mirror, slush));
}
