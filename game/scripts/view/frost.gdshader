shader_type canvas_item;
// Ice that grows over your own view from its edges while you are in the cold water.
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;      // red: distance to the next crack, green: clouds
uniform float amount = 0.0;
uniform float aspect = 1.78;

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	vec2 d = abs(UV - 0.5) * 2.0;
	float edge = pow(pow(d.x, 4.0) + pow(d.y, 4.0), 0.25);
	float cloud = texture(cells, p * 0.55).g;
	float crack = texture(cells, p * 0.50 + (cloud - 0.5) * 0.25).r, fine = texture(cells, p * 1.35 + 0.3).r;
	float ferns = smoothstep(0.10, 0.0, crack) * 0.20 + smoothstep(0.12, 0.0, fine) * 0.12;
	float ice = smoothstep(0.0, 0.34, edge + ferns + (cloud - 0.5) * 0.5 - mix(1.35, 0.66, amount));
	vec3 c = mix(vec3(0.50, 0.79, 0.95), vec3(0.96, 0.995, 1.0), clamp(ferns * 3.2 + cloud * 0.35, 0.0, 1.0));
	COLOR = vec4(c, ice * (0.55 + ferns * 1.4) * smoothstep(0.0, 0.12, amount));
}
