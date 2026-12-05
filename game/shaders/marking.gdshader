// Lane markings: thin ribbons just above the road, pulled toward the camera along the view ray
// so they never z-fight the ground (the road itself is painted in the terrain shader).
shader_type spatial;
render_mode specular_disabled, cull_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform float pull = 0.0025;
varying vec4 v_color;

void vertex() {
	v_color = vec4(S(COLOR.rgb), COLOR.a);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 shifted = world + (cam - world) * pull + vec3(0.0, 0.015, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(shifted, 1.0)).xyz;
}

void fragment() {
	ALBEDO = v_color.rgb;
	ROUGHNESS = 1.0;
	EMISSION = ALBEDO * look_fill;
	SPECULAR = 0.0;  // no sky reflection: fresnel at grazing angles would wash the horizon
}

void light() {
	DIFFUSE_LIGHT += toon_diffuse(ALBEDO, NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, VIEW);
}
