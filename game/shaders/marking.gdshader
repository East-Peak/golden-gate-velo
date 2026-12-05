// Lane markings: thin ribbons just above the road, pulled toward the camera along the view ray
// so they never z-fight the ground (the road itself is painted in the terrain shader). Paint is
// worn in patches, and a line thinner than a pixel fades toward the asphalt instead of shimmering.
shader_type spatial;
render_mode specular_disabled, cull_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform float pull = 0.0025;
uniform float line_width_m = 0.10;
uniform vec3 asphalt : source_color = vec3(0.40, 0.40, 0.41);
uniform float wear = 0.35;
varying vec4 v_color;
varying vec3 v_world;

void vertex() {
	v_color = vec4(to_linear(COLOR.rgb), COLOR.a);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world = world;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 shifted = world + (cam - world) * pull + vec3(0.0, 0.015, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(shifted, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float worn = vnoise(v_world.xz * 0.9) * 0.6 + vnoise(v_world.xz * 7.0) * 0.4;
	float pixel_m = length(fwidth(v_world.xz));
	float coverage = clamp(line_width_m / max(pixel_m, 0.0001), 0.0, 1.0);
	float fade = smoothstep(0.35, 0.75, worn) * wear + (1.0 - coverage) * 0.6;
	ALBEDO = mix(v_color.rgb, to_linear(asphalt), clamp(fade, 0.0, 0.85));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;  // no sky reflection: fresnel at grazing angles would wash the horizon
}

void light() {
	DIFFUSE_LIGHT += toon_diffuse(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, VIEW, 0.10, 1.0);
}
