// The broken edge of the hole in the ice: a circle with small bites. ArenaView._lake() builds the walls along the same line.
float hole_radius(float way, float r) {
	return r + 3.4 * (0.022 * sin(way * 5.0 + 1.0) + 0.018 * sin(way * 9.0 + 2.0) + 0.012 * sin(way * 17.0) + 0.008 * sin(way * 31.0 + 0.5));
}

bool in_hole(vec2 d, float r) {
	float l = length(d);
	if (l > r * 1.07) return false;
	return l < r * 0.93 || l < hole_radius(atan(d.y, d.x), r);
}
