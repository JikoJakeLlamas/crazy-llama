// What lies around the islands, up to the horizon: 0 factory floor, 1 meadow, 2 frozen sea, 3 river.
uniform int kind = 3;
uniform vec3 deep : source_color;
uniform vec3 light : source_color;
uniform vec3 horizon : source_color;
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;     // red: distance to the next line, green: clouds
uniform sampler2DArray surfaces : filter_linear_mipmap, repeat_enable;      // of make_surfaces.py
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wp.xz;
	float cloud = texture(cells, p / 46.0).g;
	vec3 c = mix(deep, light, cloud * 0.35);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	if (kind == 0) {
		vec2 g = abs(fract(p / 5.0) - 0.5);
		float line = smoothstep(0.478, 0.49, max(g.x, g.y));
		vec2 tile = floor(p / 5.0);
		c = mix(deep, light, 0.12 + 0.22 * fract(sin(dot(tile, vec2(12.9, 78.2))) * 437.5) + cloud * 0.1);
		c = mix(c, deep * 0.45, line);
		c *= mix(1.0, texture(surfaces, vec3(p / 5.0, 1.0)).b * 2.0, 0.8);
	} else if (kind == 1) {
		float tuft = texture(cells, p / 9.0).r;
		c = mix(deep, light, smoothstep(0.35, 0.65, cloud) * 0.7);
		c *= (0.96 + 0.06 * smoothstep(0.1, 0.5, tuft)) * mix(1.0, texture(surfaces, vec3(p / 5.0, 8.0)).b * 2.0, 0.75);
	} else if (kind == 2) {
		vec2 drift = vec2(TIME * 0.05, TIME * 0.03);
		float floe = texture(cells, (p + drift) / 34.0).r;
		float gap = 0.20 + 0.5 * smoothstep(0.3, 0.7, cloud);
		float wave = texture(cells, p / 15.0 + vec2(TIME * 0.012, -TIME * 0.009)).r;
		c = mix(deep, light, 0.10 + 0.22 * (1.0 - smoothstep(0.0, 0.10, wave)));
		float ice = smoothstep(gap, gap + 0.025, floe);
		c = mix(c, vec3(0.30, 0.50, 0.68), ice * 0.9);
		c = mix(c, vec3(0.44, 0.64, 0.79), smoothstep(gap + 0.05, gap + 0.07, floe));
		c *= mix(1.0, mix(texture(surfaces, vec3(p / 7.0, 10.0)).b, texture(surfaces, vec3((p + drift) / 4.0, 9.0)).b, ice) * 2.0, 0.8);
		ROUGHNESS = mix(0.35, 0.9, ice);
	} else {
		float a = texture(cells, p / 19.0 + vec2(TIME * 0.016, TIME * 0.011)).r;
		float b = texture(cells, p / 27.0 - vec2(TIME * 0.013, -TIME * 0.008) + cloud * 0.08).r;
		float foam = 1.0 - smoothstep(0.015, 0.085, min(a, b * 1.4));
		c = mix(c, light, foam * 0.3);
		ROUGHNESS = 0.3;
		SPECULAR = 0.3;
	}
	float far = smoothstep(46.0, 84.0, length(p - vec2(30.0)));
	ALBEDO = mix(c, horizon, far * 0.75);
#ifdef LOW
	ALBEDO = lit(ALBEDO, EMISSION, NORMAL, VIEW, ROUGHNESS, INV_VIEW_MATRIX);
#endif
}
