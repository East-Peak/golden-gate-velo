// Banded toon light. Works with vertex colors (COLOR), per-instance MultiMesh colors
// (also COLOR) and a uniform albedo; the final albedo is albedo * COLOR.
// Light comes only from light(); keep the Environment ambient low and let shadow_tint
// stand in for ambient (tinted shadows, never black).
shader_type spatial;
render_mode specular_disabled;

uniform vec4 albedo : source_color = vec4(1.0);
// band_count 0 or 1 = smooth (continuous) lighting; 2..8 = banded. Softness is the
// fraction of each band's width used for the blend (0.5 = nearly smooth, 0 = hard).
uniform int band_count : hint_range(0, 8) = 5;
uniform float band_softness : hint_range(0.0, 0.5) = 0.3;
uniform float band_bias : hint_range(-0.5, 0.5) = 0.0;
uniform vec4 shadow_tint : source_color = vec4(0.58, 0.60, 0.76, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.92, 0.75, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.12;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;

// Mesh and MultiMesh colors are authored as sRGB-looking values; Godot treats COLOR as linear.
uniform bool color_is_srgb = true;

varying vec4 v_color;

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	v_color = vec4(color_is_srgb ? srgb_to_linear(COLOR.rgb) : COLOR.rgb, COLOR.a);
}

void fragment() {
	ALBEDO = albedo.rgb * v_color.rgb;
	ROUGHNESS = 1.0;
}

void light() {
	float n = float(max(band_count, 2));
	// Light amount in 0..1, shadow map folded in so shadow edges quantize too.
	float x = clamp(dot(NORMAL, LIGHT) + band_bias, 0.0, 0.9999) * ATTENUATION;
	float t = x * n;
	float step_pos = floor(t) + smoothstep(0.0, max(band_softness * n, 0.0001), fract(t));
	float level = min(step_pos / (n - 1.0), 1.0);
	level = (x <= 0.0) ? 0.0 : level;
	level = band_count < 2 ? x : level;
	vec3 shade = mix(shadow_tint.rgb, vec3(1.0), level);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR / PI * shade;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power) * level;
	DIFFUSE_LIGHT += rim_color.rgb * rim * rim_strength * LIGHT_COLOR / PI;
}
