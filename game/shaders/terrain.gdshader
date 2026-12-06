// Ground, painted from data only: the cover codes (GroundMask, 1.5 m: lawn, wild grass, scrub, forest
// floor, sand, paving, marsh, bare ground, inland water) and the baked road raster (asphalt with a
// lighter worn edge, paths) so roads are part of the ground and cannot z-fight. Where no source says
// what covers the ground it stays one plain neutral tone, never decorated. Classes meet in a clean
// band about a meter wide: the four nearest codes are blended by hand, then sharpened.
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform sampler2D cover_codes : filter_nearest, repeat_disable;  // R: GroundMask.Cover code / 255
uniform vec3 cover_grid;  // first node x, z and the spacing in meters
uniform sampler2D road_tex : filter_linear, repeat_disable;    // R edge distance, G class
uniform sampler2D noise_tex : filter_linear, repeat_enable;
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

int cover_code(ivec2 ij, ivec2 size) {
	return int(texelFetch(cover_codes, clamp(ij, ivec2(0), size - ivec2(1)), 0).r * 255.0 + 0.5);
}

// Adds weight k of one code to the class weights: a = lawn, grass, scrub, forest floor;
// b = sand, paved, marsh, bare; w = water.
void add_code(int c, float k, inout vec4 a, inout vec4 b, inout float w) {
	if (c >= 1 && c <= 4) { a[c - 1] += k; }
	else if (c >= 5 && c <= 8) { b[c - 5] += k; }
	else if (c == 9) { w += k; }
}

// A clean edge about a meter wide from a coverage blended across one 1.5 m cell.
float edge_band(float v) {
	return smoothstep(0.1, 0.9, v);
}

void fragment() {
	vec2 p = v_pos.xz;
	float n1 = tn(p, 83.0);
	float n2 = tn(p + 17.0, 23.0);
	float n3 = tn(p + 41.0, 5.3);
	float n4 = tn(p + 7.0, 1.7);
	ivec2 size = textureSize(cover_codes, 0);
	vec2 t = (p - cover_grid.xy) / cover_grid.z;
	ivec2 i0 = ivec2(floor(t));
	vec2 f = t - floor(t);
	vec4 a = vec4(0.0);
	vec4 b = vec4(0.0);
	float wet = 0.0;
	add_code(cover_code(i0, size), (1.0 - f.x) * (1.0 - f.y), a, b, wet);
	add_code(cover_code(i0 + ivec2(1, 0), size), f.x * (1.0 - f.y), a, b, wet);
	add_code(cover_code(i0 + ivec2(0, 1), size), (1.0 - f.x) * f.y, a, b, wet);
	add_code(cover_code(i0 + ivec2(1, 1), size), f.x * f.y, a, b, wet);
	a = vec4(edge_band(a.r), edge_band(a.g), edge_band(a.b), edge_band(a.a));
	b = vec4(edge_band(b.r), edge_band(b.g), edge_band(b.b), edge_band(b.a));
	wet = edge_band(wet);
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
