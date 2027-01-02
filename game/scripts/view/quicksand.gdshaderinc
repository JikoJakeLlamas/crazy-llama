// The quicksand of the Wild Jungle: wet, heavy sand that creeps and sags, with water standing in the hollows, a crust of dried
// mud cracking at the shore, and dry sand blown over the paving around it. Nothing in it is round.
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;              // red: distance to the next crack, green: clouds
uniform sampler2DArray surfaces : filter_linear_mipmap, repeat_enable;      // of make_surfaces.py, 15 is sand
uniform float moment = 0.0;
uniform vec4 pit;                  // middle x and z, half the width and half the depth
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float cloud(vec2 p) { return texture(cells, p).g - 0.5; }

// How high the wet sand lies, in about metres. The small lumps creep towards the middle; two pictures take turns, so none stretches.
float high(vec2 p) {
	float a = fract(moment * 0.035), b = fract(moment * 0.035 + 0.5);
	float small = mix(cloud(p * (0.110 + a * 0.022) + 0.13), cloud(p * (0.110 + b * 0.022) + 0.61), abs(a * 2.0 - 1.0));
	return cloud(p * 0.031 + vec2(0.20, 0.70)) * 0.95 + small * 0.34;
}

vec3 linear(vec3 c) { return OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2)); }

void fragment() {
	vec2 p = wp.xz - pit.xy;
	float e = length(p / pit.zw);
	// The shore: bays and tongues instead of an oval.
	float shore = e + cloud(p * 0.040 + 0.31) * 0.30 + cloud(p * 0.125 + 0.77) * 0.13;
	float wet = smoothstep(1.03, 0.97, shore);
	vec4 grain = texture(surfaces, vec3(wp.xz * 0.36, 15.0));
	float h = high(p);
	const float D = 0.14;
	vec2 slope = vec2(high(p + vec2(D, 0.0)) - h, high(p + vec2(0.0, D)) - h) / D;

	// Dry sand around it, in drifts, over the paving.
	float drift = cloud(wp.xz * 0.07 + 0.4);
	vec3 dry = mix(vec3(0.66, 0.55, 0.38), vec3(0.78, 0.67, 0.48), clamp(drift * 1.6 + 0.5, 0.0, 1.0));
	float crack = texture(cells, p * 0.16 + 0.05 + cloud(p * 0.2) * 0.03).r;
	float crust = smoothstep(1.20, 1.07, shore) * (1.0 - wet);
	dry = mix(dry, vec3(0.58, 0.46, 0.31), crust * 0.85);
	float split = smoothstep(0.075, 0.02, crack) * crust;
	dry *= 1.0 - 0.55 * split;

	// The wet sand is darker the deeper it is.
	float deep = smoothstep(1.0, 0.25, shore + h * 0.35);
	vec3 mud = mix(vec3(0.49, 0.37, 0.235), vec3(0.285, 0.205, 0.125), deep);
	mud *= 1.0 + h * 0.9;
	// A dark edge of soaked sand below the broken crust.
	mud *= mix(0.62, 1.0, smoothstep(1.02, 0.90, shore));
	// Water in the hollows.
	float water = smoothstep(0.025, -0.045, h * 0.55 + cloud(p * 0.095 + 0.52) * 0.75 + (1.0 - deep) * 0.14 + 0.055) * smoothstep(0.96, 0.84, shore);
	mud = mix(mud, mud * vec3(0.62, 0.70, 0.74), water);

	vec3 c = mix(dry, mud, wet);
	c *= mix(1.0, grain.b * 2.0, mix(0.85, 0.50 * (1.0 - water), wet));
	vec2 tilt = mix((grain.rg * 2.0 - 1.0) * 0.5 + split * 0.25, -slope * 1.9 + (grain.rg * 2.0 - 1.0) * 0.22, wet);
	// The crust breaks off downwards: bright where it faces the sun, dark where it does not.
	vec2 in_ = -normalize(p + 0.001);
	tilt += in_ * smoothstep(0.045, 0.0, abs(shore - 1.02)) * 0.75;
	vec2 wave = vec2(cloud(p * 0.21 + vec2(moment * 0.011, 0.0)), cloud(p * 0.21 + vec2(0.4, -moment * 0.009)));
	tilt = mix(tilt, wave * 0.28, water);

	// Slow bubbles of gas: they swell under a skin of mud, burst and leave a dent.
	for (int i = 0; i < 5; i++) {
		float t = moment * (0.17 + 0.03 * float(i)) + float(i) * 0.37;
		float k = floor(t), f = fract(t);
		vec2 dice = fract(sin(vec2(k * 12.9 + float(i) * 78.2, k * 39.3 + float(i) * 11.1)) * 43758.5);
		vec2 at = vec2(cos(dice.x * 6.283), sin(dice.x * 6.283)) * (0.1 + 0.6 * dice.y) * pit.zw;
		float size = 0.10 + 0.13 * fract(dice.x * 7.0);
		vec2 d = (p - at) / size;
		float r = length(d);
		float up = smoothstep(0.0, 0.55, f) * step(f, 0.62);
		float dome = smoothstep(1.0, 0.8, r / max(up, 0.05)) * step(0.02, up);
		tilt = mix(tilt, d / max(up, 0.05) * 0.85, dome);
		c = mix(c, mud * 1.12, dome * 0.7);
		water = mix(water, 0.65, dome);
		float after = smoothstep(0.62, 0.66, f) * (1.0 - f) * 2.4;
		float rim = smoothstep(0.35, 0.0, abs(r - 0.9 - (f - 0.62) * 1.6));
		tilt += normalize(d + 0.001) * rim * after * 0.55;
		c *= 1.0 - 0.25 * after * smoothstep(1.0, 0.3, r);
	}

	vec3 n = normalize(vec3(tilt.x, 1.0, tilt.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	// The sky in the wet places.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float mirror = pow(1.0 - facing, 2.0) * 0.9 + 0.10;
	vec3 sky = mix(vec3(0.55, 0.66, 0.70), vec3(0.86, 0.92, 0.92), clamp(wave.x * 2.2 + 0.5, 0.0, 1.0));
	float shine = wet * mix(0.20, 1.35, water) * mirror;
	ALBEDO = linear(c);
	EMISSION = linear(sky) * shine * 0.95;
	ROUGHNESS = mix(0.95, mix(0.46, 0.14, water), wet);
	SPECULAR = mix(0.1, 0.55, wet);
	// It covers the old rim completely and runs out over the stones.
	ALPHA = 1.0 - smoothstep(1.30, 1.62, e + cloud(wp.xz * 0.10) * 0.42 + (grain.b - 0.5) * 0.25);
	ALPHA = max(ALPHA, step(e, 1.27));
#ifdef LOW
	ALBEDO = lit(ALBEDO, EMISSION, NORMAL, VIEW, ROUGHNESS, INV_VIEW_MATRIX);
#endif
}
