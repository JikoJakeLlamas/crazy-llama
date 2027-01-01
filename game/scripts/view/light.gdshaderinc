// The light of Low graphics. Without shadows a browser needs seconds to prepare each shader that Godot lights,
// and far less for one that is unshaded and does this little sum itself. Same sun and sky as in GameView._lights().
// A little stronger than there, because Godot adds its sun after the colours are encoded, which comes out brighter.
const vec3 TO_SUN = vec3(-0.2240, 0.8480, 0.4803);
const vec3 SUN = vec3(1.16, 1.07, 0.91);
const vec3 SKY = vec3(0.40, 0.45, 0.54);

vec3 lit(vec3 colour, vec3 glow, vec3 normal, vec3 view, float rough, mat4 to_world) {
	vec3 n = normalize(mat3(to_world) * normal);
	vec3 h = normalize(TO_SUN + mat3(to_world) * view);
	float shine = pow(max(dot(n, h), 0.0), mix(70.0, 6.0, rough)) * (1.0 - rough) * 0.20;
	return colour * (SKY + SUN * max(dot(n, TO_SUN), 0.0)) + SUN * shine + glow;
}
