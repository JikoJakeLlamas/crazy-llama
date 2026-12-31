shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;
// The picture behind the menus: a three-colour dusk, a soft light, slow diagonal bands and fading comic dots.
uniform vec3 top : source_color = vec3(0.2, 0.1, 0.45);
uniform vec3 mid : source_color = vec3(0.7, 0.2, 0.5);
uniform vec3 low : source_color = vec3(1.0, 0.55, 0.25);
uniform vec3 light : source_color = vec3(1.0, 0.8, 0.45);
uniform vec2 at = vec2(0.6, 0.45);
uniform float glow = 0.6;

void fragment() {
	vec2 uv = SCREEN_UV;
	float wide = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	vec2 p = vec2((uv.x - at.x) * wide, uv.y - at.y);
	vec3 c = mix(top, mid, smoothstep(0.0, 0.62, uv.y));
	c = mix(c, low, smoothstep(0.45, 1.0, uv.y));
	float d = (uv.x * wide + uv.y * 0.55) * 1.6 - TIME * 0.02;
	float band = smoothstep(0.0, 0.012, abs(fract(d) - 0.5) - 0.17);
	c *= 1.0 + (band - 0.5) * 0.09;
	c = mix(c, light, glow * exp(-dot(p, p) * 5.5));
	vec2 g = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * vec2(uv.x * wide, uv.y) * 34.0;
	float r = 0.36 * smoothstep(0.35, 1.05, length(p));
	c = mix(c, top * 0.75, 0.28 * (1.0 - smoothstep(r - 0.06, r, length(fract(g) - 0.5))) * step(0.02, r));
	ALBEDO = c;
}
