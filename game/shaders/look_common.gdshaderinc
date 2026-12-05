// Shared by every world shader: the live Look sliders (global uniforms, set once from Tuning),
// sRGB helpers, the banded toon sun term and the vertical-exaggeration vertex helpers.
// The light model has three terms, each with its own slider:
//   sun        the DirectionalLight (warm color, sun_energy), banded here, shadow map folded in
//   sky fill   look_sky_fill (sky_fill_energy), even light on every surface, shadowed or not;
//              added here with the sun term, since the sun is the only light
//   shadow tint  the fill's hue (shadow_coolness): what a surface out of the sun turns toward
// A surface in shadow keeps exactly the sky fill, so it is never black. These return light, not
// color: the engine multiplies DIFFUSE_LIGHT by ALBEDO afterwards.
global uniform vec3 look_sky_fill;
global uniform float look_band_count;
global uniform float look_band_softness;
global uniform float look_exag;

// sRGB-authored color to linear. step(), not lessThan(): bvec3-to-vec3 came out wrong on the
// Compatibility renderer and turned mid-gray colors nearly black.
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// Banded sun: band_count < 2 is smooth wrapped Lambert; 2..8 soft bands. rim adds a warm edge
// on the sunlit side (the rider gets more than the world). shade_fill scales the sky fill on the
// side out of the sun (1 = as is): dark bark needs more than a pale ground to read as brown.
vec3 toon_diffuse(vec3 normal, vec3 light_dir, vec3 light_color, float atten, vec3 view_dir, float rim_strength, float shade_fill) {
	float n = max(look_band_count, 2.0);
	// wrapped Lambert: a low sun still lights flat ground, and the terminator is soft
	float x = clamp(dot(normal, light_dir) * 0.72 + 0.28, 0.0, 0.9999) * atten;
	float t = x * n;
	float pos = floor(t) + smoothstep(0.0, max(look_band_softness * n, 0.0001), fract(t));
	float level = min(pos / (n - 1.0), 1.0);
	level = (x <= 0.0) ? 0.0 : level;
	level = look_band_count < 2.0 ? x : level;
	vec3 sun = light_color / 3.14159265;
	float rim = pow(1.0 - clamp(dot(normal, view_dir), 0.0, 1.0), 3.0) * level * rim_strength;
	return sun * level + look_sky_fill * mix(shade_fill, 1.0, level) + vec3(1.0, 0.90, 0.72) * rim * sun;
}
