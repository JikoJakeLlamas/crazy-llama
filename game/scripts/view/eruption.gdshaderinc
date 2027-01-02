// Where and when the lava throws up a bubble. The lava (lava.gdshader) and the drops (drops.gdshader) both ask here, so the drops
// fly from exactly the bubble that bursts. 0 to 5 are in the two channels, beside the rafts; 6 to 15 in the sea around the arena.
const float BURST = 0.62;       // of its time it swells, then it bursts

float hash(float a, float b) { return fract(sin(a * 127.1 + b * 311.7) * 43758.5453); }

// xyz: the place, w: how far along it is, 0 to 1.
vec4 eruption(int i, float moment, out float seconds) {
	float n = float(i);
	seconds = 3.1 + 1.3 * hash(n, 1.0);
	float t = moment / seconds + n * 0.37;
	float k = floor(t);
	vec2 d = vec2(hash(n, k), hash(n + 40.0, k));
	vec3 at;
	if (i < 6) at = vec3(mix(27.0, 33.0, d.x), -0.33, i % 2 == 0 ? mix(20.2, 26.2, d.y) : mix(33.8, 42.0, d.y));
	else {
		float way = mix(4.0, 56.0, d.x), out_ = 2.8 + 4.5 * d.y;
		int side = i % 4;
		at = side == 0 ? vec3(-out_, 0.0, way) : side == 1 ? vec3(60.0 + out_, 0.0, way) : side == 2 ? vec3(way, 0.0, 60.0 + out_) : vec3(way, 0.0, -out_);
		at.y = -2.35;
	}
	return vec4(at, fract(t));
}
