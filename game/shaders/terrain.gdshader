// Ground, painted from data only: the cover raster (GroundMask: lawn, wild grass, scrub, forest
// floor, sand, paving, marsh, bare ground, inland water) and the baked road raster (asphalt with a lighter worn
// edge, paths) so roads are part of the ground and cannot z-fight. Where no source says what covers
// the ground it stays one plain neutral tone, never decorated. Fine world-space grain only.
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform sampler2D cover_a : filter_linear, repeat_disable;  // R lawn, G grass, B scrub, A forest floor
uniform sampler2D cover_b : filter_linear, repeat_disable;  // R sand, G paved, B wetland, A bare
uniform sampler2D cover_water : filter_linear, repeat_disable;  // R inland water above the sea plane
uniform sampler2D road_tex : filter_linear, repeat_disable;    // R edge distance, G class
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform vec4 ground_rect;  // x0, z0, width, height in meters
uniform vec4 road_rect;
uniform float road_range = 6.0;

varying vec3 v_pos;
varying float v_apron;

void vertex() {
	v_pos = VERTEX;
	v_apron = 1.0 - COLOR.r;  // chunks have no color array (white); the apron paints black
}

float tn(vec2 p, float scale) {
	return texture(noise_tex, p / scale).r;
}

// A crisp, slightly ragged boundary for a 0..1 coverage sampled from a coarse grid: threshold at
// one half after a noise jitter, antialiased over one pixel.
float crisp(float v, float jitter) {
	float x = v + jitter;
	float w = max(fwidth(x), 0.01);
	return smoothstep(0.5 - w, 0.5 + w, x);
}

void fragment() {
	vec2 p = v_pos.xz;
	float n1 = tn(p, 83.0);
	float n2 = tn(p + 17.0, 23.0);
	float n3 = tn(p + 41.0, 5.3);
	float n4 = tn(p + 7.0, 1.7);
	vec2 gu = (p - ground_rect.xy) / ground_rect.zw;
	float ragged = (n2 - 0.5) * 0.30 + (n4 - 0.5) * 0.14;
	vec4 a = texture(cover_a, gu);
	vec4 b = texture(cover_b, gu);
	a = vec4(crisp(a.r, ragged * 0.5), crisp(a.g, ragged), crisp(a.b, ragged), crisp(a.a, ragged));
	b = vec4(crisp(b.r, ragged), crisp(b.g, ragged * 0.4), crisp(b.b, ragged), crisp(b.a, ragged));
	float wet = crisp(texture(cover_water, gu).r, ragged * 0.3);
	float h = v_pos.y;
	float grain = 0.95 + 0.1 * n4;

	vec3 plain = to_linear(vec3(0.55, 0.53, 0.47));  // no data: one neutral tone
	vec3 lawn = mix(to_linear(vec3(0.30, 0.50, 0.20)), to_linear(vec3(0.35, 0.55, 0.23)), n3) * grain;
	vec3 grass = mix(to_linear(vec3(0.56, 0.53, 0.33)), to_linear(vec3(0.48, 0.50, 0.29)), n2) * grain;
	vec3 scrub = mix(to_linear(vec3(0.30, 0.37, 0.20)), to_linear(vec3(0.36, 0.40, 0.22)), n3) * (0.88 + 0.24 * n4);
	vec3 floor_ = mix(to_linear(vec3(0.25, 0.27, 0.17)), to_linear(vec3(0.31, 0.29, 0.20)), n2) * grain;
	vec3 sand = mix(to_linear(vec3(0.84, 0.76, 0.56)), to_linear(vec3(0.90, 0.83, 0.66)), n3) * grain;
	vec3 paved = to_linear(vec3(0.33, 0.33, 0.34)) * (0.94 + 0.1 * n3);
	vec3 marsh = mix(to_linear(vec3(0.38, 0.43, 0.30)), to_linear(vec3(0.45, 0.42, 0.30)), n2) * grain;
	vec3 pond = mix(to_linear(vec3(0.16, 0.25, 0.24)), to_linear(vec3(0.19, 0.29, 0.27)), n1);
	vec3 bare = mix(to_linear(vec3(0.58, 0.50, 0.38)), to_linear(vec3(0.52, 0.47, 0.40)), n2) * grain;

	vec3 col = plain;
	col = mix(col, lawn, a.r);
	col = mix(col, grass, a.g);
	col = mix(col, scrub, a.b);
	col = mix(col, floor_, a.a);
	col = mix(col, sand, b.r);
	col = mix(col, paved, b.g);
	col = mix(col, marsh, b.b);
	col = mix(col, bare, b.a);
	col = mix(col, pond, wet);
	// wet sand at the waterline
	col *= 1.0 - 0.3 * (1.0 - smoothstep(0.1, 1.4, h)) * b.r;

	// roads from the baked raster
	vec2 ru = (p - road_rect.xy) / road_rect.zw;
	vec4 rd = texture(road_tex, ru);
	float edge = (rd.r * 2.0 - 1.0) * road_range;
	float is_path = step(rd.g, 0.75) * step(0.1, rd.g);
	float aa = max(fwidth(edge) * 0.8, 0.02);
	float on_road = 1.0 - smoothstep(-aa, aa, edge);
	// asphalt: mid-gray with grain, darker patched repairs, a sun-bleached worn edge
	vec3 pave = mix(to_linear(vec3(0.40, 0.40, 0.41)), to_linear(vec3(0.46, 0.46, 0.46)), n3) * (0.95 + 0.1 * n4);
	float patch = step(0.70, tn(p + 91.0, 9.0)) * step(0.45, n1);
	pave = mix(pave, to_linear(vec3(0.36, 0.36, 0.37)), patch * 0.5);
	pave = mix(pave, to_linear(vec3(0.54, 0.53, 0.51)), smoothstep(-1.1, -0.2, edge) * 0.75);
	vec3 path_col = mix(to_linear(vec3(0.62, 0.58, 0.50)), to_linear(vec3(0.55, 0.52, 0.47)), n3);
	pave = mix(pave, path_col, is_path);
	float verge = (1.0 - smoothstep(0.0, 0.9, edge)) * (1.0 - on_road) * (1.0 - is_path);
	col = mix(col, col * 0.62 + to_linear(vec3(0.26, 0.23, 0.18)) * 0.38, verge * 0.55);
	col = mix(col, pave, on_road * step(rd.g, 1.1) * step(0.01, rd.g));

	// outside the data box: a hazy urban apron with a hint of a street grid
	vec2 blk = fract(p / vec2(95.0, 130.0));
	float street = 1.0 - smoothstep(0.0, 0.06, min(min(blk.x, 1.0 - blk.x), min(blk.y, 1.0 - blk.y)));
	vec3 urban = mix(to_linear(vec3(0.60, 0.55, 0.49)), to_linear(vec3(0.50, 0.50, 0.50)), n2);
	urban = mix(urban, to_linear(vec3(0.25, 0.25, 0.27)), street * 0.8);
	col = mix(col, urban, v_apron);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;  // no sky reflection: fresnel at grazing angles would wash the horizon
}

void light() {
	DIFFUSE_LIGHT += toon_diffuse(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, VIEW, 0.10, 1.0);
}
