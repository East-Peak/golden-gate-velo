// The one general-purpose lit material: albedo * vertex/instance COLOR, banded light.
// exag_mode keeps objects on the exaggerated ground without stretching them:
//   0 none, 1 instance origin height (MultiMesh trees), 2 per-vertex base height in UV2.x.
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform int exag_mode = 0;
uniform bool use_vertex_color = true;
// Landmark models: glTF vertex colors are linear already, and a generated model carries one albedo texture.
uniform bool vertex_color_linear = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_albedo_tex = false;
// MultiMesh instance color replaces vertex COLOR in the compatibility renderer, so instanced
// meshes carry their own color in UV (r, g) and UV2.x (b) and COLOR is only the instance tint.
uniform bool color_from_uv = false;
uniform float rim_strength = 0.10;
// Foliage: sun glowing through the canopy on its shaded side, weaker where other trees shade it.
uniform float translucency = 0.0;
// Sky fill multiplier on the side out of the sun, for dark bark and foliage.
uniform float shade_fill = 1.0;
varying vec4 v_color;
// The sun's share on this surface: vertex alpha (0 inside a tunnel's bore, where no shadow reaches).
varying float v_sun;

void vertex() {
	vec3 c = use_vertex_color ? COLOR.rgb : vec3(1.0);
	if (color_from_uv) {
		c = vec3(UV, UV2.x) * COLOR.rgb;
	}
	v_color = vec4(vertex_color_linear ? c : to_linear(c), COLOR.a);
	if (exag_mode == 1) {
		float s = max(length(MODEL_MATRIX[1].xyz), 0.0001);
		VERTEX.y += (look_exag - 1.0) * MODEL_MATRIX[3].y / s;
	} else if (exag_mode == 2) {
		VERTEX.y += (look_exag - 1.0) * UV2.x;
	}
}

void fragment() {
	ALBEDO = albedo.rgb * v_color.rgb * (use_albedo_tex ? texture(albedo_tex, UV).rgb : vec3(1.0));
	v_sun = use_vertex_color ? v_color.a : 1.0;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;  // no sky reflection: fresnel at grazing angles would wash the horizon
}

void light() {
	float atten = ATTENUATION * v_sun;
	DIFFUSE_LIGHT += toon_diffuse(NORMAL, LIGHT, LIGHT_COLOR, atten, VIEW, rim_strength, shade_fill);
	float through = max(-dot(NORMAL, LIGHT), 0.0) * mix(0.35, 1.0, atten);
	DIFFUSE_LIGHT += LIGHT_COLOR / 3.14159265 * translucency * through;
}
