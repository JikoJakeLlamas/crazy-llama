shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never, cull_back;
// Every ball is turned another way, so no two look alike.
#include "res://crazy_llama_vfx/puff.gdshaderinc"
varying vec3 at;
varying vec3 out_;
varying float bump;

void vertex() {
	at = VERTEX * 2.0;
	bump = lumps(at);
	out_ = mat3(MODEL_MATRIX) * NORMAL;
	VERTEX += NORMAL * bump * 0.06;
}

void fragment() {
	vec4 c = puff(COLOR, clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), out_, bump, texture(cells, at.xy * 0.19 + at.zx * 0.11).g);
	ALBEDO = OUTPUT_IS_SRGB ? c.rgb : pow(c.rgb, vec3(2.2));
	ALPHA = c.a;
}
