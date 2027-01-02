shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// Lava: a glowing stream with a dark skin that cools, tears open and drifts away. One small picture holds clouds and cracks, so it
// is cheap on phones. In the channels of the arena bubbles swell and burst, see eruption.gdshaderinc.
#include "res://scripts/view/eruption.gdshaderinc"
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;      // red: distance to the next crack, green: clouds
uniform float moment = 0.0;
uniform float heat = 1.0;              // 1 fresh lava, 0 the cooler sea around the island
uniform bool falling = false;          // flows down along the picture instead of drifting on the ground
uniform bool bubbles = false;
varying vec2 at;

void vertex() {
	at = falling ? UV * vec2(3.2, 4.0) : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float cloud(vec2 p) { return texture(cells, p).g; }

void fragment() {
	vec2 flow = falling ? vec2(0.0, -moment * 0.9) : vec2(moment * 0.10, moment * 0.16);
	vec2 p = at + flow;
	// The stream bends and curls.
	vec2 curl = vec2(cloud(p * 0.045 + moment * 0.004), cloud(p * 0.045 + vec2(0.37, 0.71) - moment * 0.005)) - 0.5;
	p += curl * (falling ? 1.2 : 2.6);
	float large = cloud(p * 0.050);
	float small = cloud(p * 0.155 + curl * 0.2);
	float grain = cloud(p * 0.47 + 0.3);
	float field = large * 0.55 + small * 0.32 + grain * 0.13;
	float crack = texture(cells, p * 0.085 + curl * 0.05).r + (grain - 0.5) * 0.10;

	// The glow: deep red, orange, yellow, nearly white where it is hottest.
	float hot = clamp((0.50 - field) * 1.35 + 0.34 + heat * 0.08 + (small - 0.5) * 0.5 + 0.06 * sin(moment * 0.9 + at.x * 0.3 + at.y * 0.2), 0.0, 1.0);
	hot = max(hot, smoothstep(0.11, 0.0, crack) * 0.90);
	vec3 c = mix(vec3(0.60, 0.055, 0.01), vec3(0.95, 0.25, 0.015), smoothstep(0.05, 0.38, hot));
	c = mix(c, vec3(1.0, 0.56, 0.06), smoothstep(0.35, 0.66, hot));
	c = mix(c, vec3(1.0, 0.88, 0.40), smoothstep(0.66, 0.98, hot));

	// The skin: plates between the cracks, where the stream is coolest. Its rim still glows.
	float skin = smoothstep(mix(0.36, 0.45, heat), mix(0.45, 0.54, heat), field + (grain - 0.5) * 0.16) * smoothstep(0.05, 0.14, crack);
	if (falling) skin *= 0.55;
	float relief = (grain - cloud(p * 0.47 + 0.3 + vec2(-0.012, -0.026))) * 2.6;
	vec3 stone = mix(vec3(0.115, 0.055, 0.060), vec3(0.235, 0.125, 0.115), clamp(grain * 1.1 + relief, 0.0, 1.0));
	stone += vec3(0.55, 0.10, 0.01) * smoothstep(0.30, 0.10, crack) * 0.55;
	c = mix(c, stone, smoothstep(0.25, 0.85, skin));
	c += vec3(0.75, 0.16, 0.0) * smoothstep(0.0, 0.35, skin) * smoothstep(0.75, 0.35, skin) * 0.45;

	if (bubbles) {
		for (int i = 0; i < 6; i++) {
			float seconds;
			vec4 e = eruption(i, moment, seconds);
			vec2 d = at - e.xz;
			float r = length(d);
			if (r > 3.0) continue;
			// It gets hot around, a dome swells, then a wave runs out.
			c = mix(c, vec3(1.0, 0.60, 0.10), smoothstep(1.5, 0.2, r) * smoothstep(0.1, BURST, e.w) * smoothstep(1.0, 0.7, e.w) * 0.8);
			if (e.w < BURST) {
				float size = 0.75 * smoothstep(0.25, BURST, e.w) + 0.001;
				vec2 q = d / size;
				float in_ = smoothstep(1.0, 0.90, length(q));
				float up = clamp(dot(q, vec2(-0.42, -0.90)) * 0.5 + 0.55, 0.0, 1.0);
				c = mix(c, mix(vec3(0.72, 0.11, 0.01), vec3(1.0, 0.72, 0.20), up), in_);
				c += vec3(0.5, 0.5, 0.35) * smoothstep(0.34, 0.10, length(q - vec2(-0.20, -0.42)));
			} else {
				float o = (e.w - BURST) / (1.0 - BURST);
				c = mix(c, vec3(1.0, 0.93, 0.58), smoothstep(0.30, 0.0, abs(r - 0.35 - o * 2.3)) * (1.0 - o) * (1.0 - o));
				c = mix(c, vec3(0.50, 0.06, 0.01), smoothstep(0.7, 0.2, r) * (1.0 - o) * 0.6);
			}
		}
	}
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
}
