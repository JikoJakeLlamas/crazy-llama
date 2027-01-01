// What stands between the camera and the player becomes a fine grid that one can see through.
global uniform vec3 focus_pos;

float bayer(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	int m[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
	return (float(m[i.y * 4 + i.x]) + 0.5) / 16.0;
}

bool in_the_way(vec3 at, vec3 eye, vec2 pixel) {
	vec3 d = focus_pos - eye;
	float l = length(d);
	d /= l;
	vec3 q = at - eye;
	float along = dot(q, d);
	float off = length(q - d * along);
	return along < l - 0.6 && at.y > focus_pos.y + 0.55 && mix(0.12, 1.0, smoothstep(2.2, 3.4, off)) < bayer(pixel);
}
