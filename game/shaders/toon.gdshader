// The one general-purpose lit material: albedo * vertex/instance COLOR, banded light.
// exag_mode keeps objects on the exaggerated ground without stretching them:
//   0 none, 1 instance origin height (MultiMesh trees), 2 per-vertex base height in UV2.x.
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform int exag_mode = 0;
uniform bool use_vertex_color = true;
// MultiMesh instance color replaces vertex COLOR in the compatibility renderer, so instanced
// meshes carry their own color in UV (r, g) and UV2.x (b) and COLOR is only the instance tint.
uniform bool color_from_uv = false;
uniform float emission_boost = 0.0;
varying vec4 v_color;

void vertex() {
	vec3 c = use_vertex_color ? COLOR.rgb : vec3(1.0);
	if (color_from_uv) {
		c = vec3(UV, UV2.x) * COLOR.rgb;
	}
	v_color = vec4(S(c), COLOR.a);
	if (exag_mode == 1) {
		float s = max(length(MODEL_MATRIX[1].xyz), 0.0001);
		VERTEX.y += (look_exag - 1.0) * MODEL_MATRIX[3].y / s;
	} else if (exag_mode == 2) {
		VERTEX.y += (look_exag - 1.0) * UV2.x;
	}
}

void fragment() {
	ALBEDO = albedo.rgb * v_color.rgb;
	EMISSION = ALBEDO * (emission_boost + look_fill);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;  // no sky reflection: fresnel at grazing angles would wash the horizon
}

void light() {
	DIFFUSE_LIGHT += toon_diffuse(ALBEDO, NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, VIEW);
}
