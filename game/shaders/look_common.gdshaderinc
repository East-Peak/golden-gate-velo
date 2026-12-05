// Shared by every world shader: the live Look sliders (global uniforms, set once from Tuning),
// sRGB helpers, the banded toon light and the vertical-exaggeration vertex helpers.
global uniform float look_band_count;
global uniform float look_band_softness;
global uniform float look_exag;
global uniform vec3 look_shadow_tint;
global uniform vec3 look_fill;  // sky fill light, added to every surface so shadows stay colored, never black

vec3 S(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, vec3(lessThan(c, vec3(0.04045))));
}

// Banded toon light: band_count < 2 is smooth Lambert; 2..8 bands, softened. The shadow map is
// folded in so shadow edges quantize with the bands. Shadow tint stands in for ambient.
vec3 toon_diffuse(vec3 albedo, vec3 normal, vec3 light_dir, vec3 light_color, float atten, vec3 view_dir) {
	float n = max(look_band_count, 2.0);
	// wrapped Lambert: a low sun still lights flat ground, and the terminator is soft
	float x = clamp(dot(normal, light_dir) * 0.72 + 0.28, 0.0, 0.9999) * atten;
	float t = x * n;
	float pos = floor(t) + smoothstep(0.0, max(look_band_softness * n, 0.0001), fract(t));
	float level = min(pos / (n - 1.0), 1.0);
	level = (x <= 0.0) ? 0.0 : level;
	level = look_band_count < 2.0 ? x : level;
	vec3 shade = mix(look_shadow_tint, vec3(1.0), level);
	vec3 lit = albedo * light_color / 3.14159265 * shade;
	float rim = pow(1.0 - clamp(dot(normal, view_dir), 0.0, 1.0), 3.0) * level;
	return lit + vec3(1.0, 0.92, 0.75) * rim * 0.10 * light_color / 3.14159265;
}
