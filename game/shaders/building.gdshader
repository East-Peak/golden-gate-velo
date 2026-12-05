// Walls with a procedural window grid so scale reads at a glance. Mesh UV carries wall
// coordinates: x = bays along the wall (integer at bay boundaries), y = floors above the base
// course (negative inside the base course and skirt). UV2 = (base height m, wall top in floors).
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform float bay_width_m = 2.8;
uniform float floor_height_m = 3.2;
uniform float fade_near = 90.0;
uniform float fade_far = 260.0;
varying vec4 v_color;
varying float v_dist;

void vertex() {
	v_color = vec4(to_linear(COLOR.rgb), COLOR.a);
	VERTEX.y += (look_exag - 1.0) * UV2.x;
}

void fragment() {
	vec3 wall = v_color.rgb;
	float dist = -VERTEX.z;
	vec2 cell = vec2(fract(UV.x), fract(UV.y));
	float top = UV2.y;
	float floors = max(floor(top - 0.16), step(0.72, top));  // a one-story wall still gets its row of windows
	vec3 col = wall;
	float detail = 1.0 - smoothstep(fade_near, fade_far, dist);
	// base course
	float base = 1.0 - smoothstep(-0.02, 0.0, UV.y);
	col = mix(col, mix(wall * 0.55, to_linear(vec3(0.42, 0.40, 0.38)), 0.5), base);
	// belt course between floors and cornice at the top
	float belt = (1.0 - smoothstep(0.03, 0.06, cell.y)) * step(0.0, UV.y) * step(UV.y, floors - 0.5);
	col *= 1.0 - 0.10 * belt * detail;
	float cornice = smoothstep(top - 0.14, top - 0.10, UV.y);
	col = mix(col, wall * 0.78 + 0.08, cornice * 0.8 * detail);
	// windows
	float in_floors = step(0.0, UV.y) * step(UV.y, floors) * (1.0 - cornice);
	vec2 w = vec2((cell.x - 0.5) * bay_width_m, (cell.y - 0.5) * floor_height_m);
	float wy = w.y + 0.18;
	float win = step(abs(w.x), 0.70) * step(abs(wy), 0.88);
	float inner = step(abs(w.x), 0.60) * step(abs(wy), 0.78);
	float mullion = step(abs(w.x), 0.035) + step(abs(wy - 0.1), 0.035);
	vec3 trim = to_linear(vec3(0.93, 0.92, 0.88));
	vec3 glass = mix(to_linear(vec3(0.10, 0.15, 0.21)), to_linear(vec3(0.34, 0.44, 0.54)), smoothstep(-0.8, 0.8, wy) * 0.55);
	vec3 win_col = mix(trim, mix(glass, trim, clamp(mullion, 0.0, 1.0)), inner);
	float sill = step(abs(w.x), 0.80) * step(abs(wy + 0.96), 0.07);
	win_col = mix(win_col, trim * 0.92, sill * (1.0 - win));
	float has = clamp(win + sill * (1.0 - win), 0.0, 1.0) * in_floors;
	vec3 avg = mix(wall, glass, 0.18);
	col = mix(col, win_col, has * detail);
	col = mix(col, avg, in_floors * (1.0 - detail) * 0.35);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;  // no sky reflection: fresnel at grazing angles would wash the horizon
}

void light() {
	DIFFUSE_LIGHT += toon_diffuse(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, VIEW, 0.10, 1.0);
}
