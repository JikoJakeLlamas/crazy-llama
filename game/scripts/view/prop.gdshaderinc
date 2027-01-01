#include "res://scripts/view/fade.gdshaderinc"
// Large things around an arena that come with a picture of their own.
uniform sampler2D picture : source_color, filter_linear_mipmap;
uniform float tone = 1.0;
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (in_the_way(wp, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) discard;
	ALBEDO = texture(picture, UV).rgb * tone;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
#ifdef LOW
	ALBEDO = lit(ALBEDO, EMISSION, NORMAL, VIEW, ROUGHNESS, INV_VIEW_MATRIX);
#endif
}
