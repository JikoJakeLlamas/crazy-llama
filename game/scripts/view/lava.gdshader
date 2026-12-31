shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// Glowing plates of magma that drift and melt into each other. One small picture holds the cracks, so it is cheap on phones.
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
uniform float heat = 1.0;              // 1 fresh lava, 0 the darker sea around the island
uniform bool falling = false;          // flows down along the picture instead of drifting on the ground
varying vec2 at;

void vertex() {
	at = falling ? UV * vec2(3.2, 7.0) : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = at / 18.5;
	vec2 flow = falling ? vec2(0.0, -0.10) : vec2(0.004, 0.010);
	vec2 cloud = vec2(texture(cells, p * 0.7 + TIME * 0.005).g, texture(cells, p * 0.7 + vec2(0.37, 0.71) - TIME * 0.006).g) - 0.5;
	// Large bends, and small ones that make the cracks ragged.
	float rough = texture(cells, p * 2.7 - TIME * 0.007).g - 0.5;
	float d = texture(cells, p + cloud * 0.12 + vec2(rough, -rough) * 0.035 + flow * TIME).r * 0.7;
	float large = texture(cells, p * 0.37 + vec2(0.3, 0.6) - cloud * 0.05 - flow * TIME * 0.5).r;
	d = d * (0.75 + 0.5 * large) + (1.0 - heat) * 0.045 * large;
	vec3 c = mix(vec3(1.0, 0.82, 0.30), vec3(1.0, 0.60, 0.07), smoothstep(0.015, 0.06, d));
	c = mix(c, vec3(0.95, 0.30, 0.02), smoothstep(0.05, 0.14, d));
	c = mix(c, mix(vec3(0.52, 0.09, 0.02), vec3(0.80, 0.17, 0.01), heat), smoothstep(0.12, mix(0.22, 0.30, heat), d));
	c = mix(c, mix(vec3(0.20, 0.04, 0.03), vec3(0.60, 0.08, 0.01), heat), smoothstep(mix(0.18, 0.26, heat), mix(0.38, 0.55, heat), d));
	c *= mix(0.86, 1.0, heat);
	c *= 0.95 + 0.07 * sin(TIME * 0.9 + (at.x + at.y) * 0.25);
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
}
