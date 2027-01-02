// How a lump of smoke, dust or fire looks. Used by puff.gdshader (single puffs of an effect) and plume.gdshader (smoke that never ends).
// A ball with bumps, lit by the sun, soft at its edge; it does not simply fade but is eaten away from the outside (alpha).
// Orange and yellow ones shine by themselves.
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
const vec3 TO_SUN = vec3(-0.2240, 0.8480, 0.4803);

float lumps(vec3 v) {
	return sin(v.x * 3.9 + 1.0) * sin(v.y * 3.5 + 2.0) * sin(v.z * 4.1 + 0.4) + 0.45 * sin(v.x * 6.3 + v.y * 4.0) * sin(v.z * 6.7 - v.y * 2.0);
}

vec4 puff(vec4 tint, float facing, vec3 out_, float bump, float fine) {
	float light = smoothstep(-0.55, 0.95, dot(normalize(out_), TO_SUN) + bump * 0.35 + (fine - 0.5) * 0.5);
	float hot = smoothstep(0.50, 0.68, tint.r - tint.b);
	vec3 cool = tint.rgb * mix(vec3(0.52, 0.50, 0.62), vec3(1.16, 1.13, 1.08), light);
	vec3 fire = mix(tint.rgb * vec3(1.0, 0.72, 0.6), tint.rgb + vec3(0.25, 0.30, 0.10), smoothstep(0.35, 0.95, facing + bump * 0.25 + (fine - 0.5) * 0.9));
	float gone = (1.0 - tint.a) * 1.05;
	float body = facing * facing + (fine - 0.5) * 0.95;
	return vec4(mix(cool, fire, hot), smoothstep(gone - 0.05, gone + 0.58, body) * min(1.0, tint.a * 1.5));
}
