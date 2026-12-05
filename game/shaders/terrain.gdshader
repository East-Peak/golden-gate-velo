// Ground, painted from data: the area raster (woods, sand, lawn, parking), slope (exposed earth
// and rock on steep ground), world-space noise so meadows are mottled, and the baked road raster
// (asphalt with a lighter worn edge, paths) so roads are part of the ground and cannot z-fight.
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform sampler2D ground_tex : filter_linear, repeat_disable;  // R wood, G sand, B parking, A lawn
uniform sampler2D grove_tex : filter_linear, repeat_disable;  // implied woodland, same grid
uniform sampler2D road_tex : filter_linear, repeat_disable;    // R edge distance, G class
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform vec4 ground_rect;  // x0, z0, width, height in meters
uniform vec4 road_rect;
uniform float road_range = 6.0;

varying vec3 v_pos;
varying vec3 v_nrm;
varying float v_apron;

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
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
	vec4 g = texture(ground_tex, gu);
	g = vec4(crisp(g.r, ragged), crisp(g.g, ragged), crisp(g.b, ragged * 0.4), crisp(g.a, ragged * 0.5));
	float slope = 1.0 - clamp(normalize(v_nrm).y, 0.0, 1.0);
	float h = v_pos.y;

	// meadow: dry California gold-green, mottled at three scales
	vec3 meadow = mix(to_linear(vec3(0.43, 0.50, 0.24)), to_linear(vec3(0.34, 0.45, 0.21)), smoothstep(0.35, 0.65, n1));
	meadow = mix(meadow, to_linear(vec3(0.66, 0.60, 0.34)), smoothstep(0.55, 0.85, n2 * 0.6 + n1 * 0.5) * 0.7);
	meadow *= 0.88 + 0.24 * n3;
	vec3 lawn = mix(to_linear(vec3(0.30, 0.50, 0.20)), to_linear(vec3(0.36, 0.56, 0.24)), n3) * (0.94 + 0.12 * n4);
	vec3 wood = mix(to_linear(vec3(0.20, 0.30, 0.15)), to_linear(vec3(0.30, 0.38, 0.18)), n2) * (0.85 + 0.3 * n4);
	vec3 sand = mix(to_linear(vec3(0.84, 0.76, 0.56)), to_linear(vec3(0.90, 0.83, 0.66)), n3) * (0.94 + 0.1 * n4);
	vec3 earth = mix(to_linear(vec3(0.55, 0.45, 0.32)), to_linear(vec3(0.46, 0.40, 0.33)), n2) * (0.9 + 0.2 * n3);
	vec3 asphalt_lot = to_linear(vec3(0.27, 0.27, 0.29)) * (0.92 + 0.14 * n3);

	float city = clamp(step(1330.0, p.x) + step(880.0, p.y) + step(p.x, -1600.0) * step(900.0, p.y), 0.0, 1.0);
	float grove = crisp(texture(grove_tex, gu).r, ragged) * (1.0 - g.g) * (1.0 - g.b) * (1.0 - g.a) * (1.0 - city) * step(2.0, h);
	float wood_amt = max(g.r, grove);
	vec3 col = meadow;
	col = mix(col, lawn, g.a);
	col = mix(col, wood, wood_amt);
	col = mix(col, sand, g.g);
	col = mix(col, asphalt_lot, g.b);
	// bluffs and cut banks: steep ground shows earth, very steep shows cold rock
	float steep = smoothstep(0.22, 0.42, slope + (n2 - 0.5) * 0.08);
	col = mix(col, earth, steep * (1.0 - g.g * 0.6));
	col = mix(col, to_linear(vec3(0.42, 0.40, 0.38)), smoothstep(0.50, 0.68, slope));
	// wet sand and the dark waterline
	col *= 1.0 - 0.35 * (1.0 - smoothstep(0.1, 1.4, h)) * (g.g + steep);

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
