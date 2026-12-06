// Rule-dressed building faces (see game/world/facade_geometry.gd for the vertex layout). The window
// rhythm, trim, sills, glass, doors and storefront glazing are drawn here; bays, cornices and
// recesses are real geometry. Styles: 0 plain, 1 double-hung, 2 picture, 3 punched, 4 ribbon,
// 5 curtain wall, 6 garage door, 7 entry door, 8 storefront, 9 lobby glass, 10 roof tile.
// Glass is dark and varies window to window (blinds, curtains, a faint sky near the top). Fine detail
// (sashes, sills, belts) fades with distance; the window grid itself stays until a window is a few
// pixels, then gives way to its average, so far walls still read as windowed without shimmering.
// Masonry gets a darker stone base with rustication and a top band.
shader_type spatial;
render_mode specular_disabled;
#include "res://game/shaders/look_common.gdshaderinc"

uniform float fade_near = 110.0;
uniform float fade_far = 320.0;
varying vec4 v_color;
varying vec4 v_p1;
varying vec4 v_p2;
varying vec4 v_p3;

vec3 unpack_rgb(float f) {
	f = floor(f + 0.5);
	float r = floor(f / 65536.0);
	float g = floor((f - r * 65536.0) / 256.0);
	float b = f - r * 65536.0 - g * 256.0;
	return to_linear(vec3(r, g, b) / 255.0);
}

float box(vec2 p, vec2 half_size) {
	vec2 q = step(abs(p), half_size);
	return q.x * q.y;
}

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	v_color = vec4(to_linear(COLOR.rgb), COLOR.a);
	v_p1 = CUSTOM1;
	v_p2 = CUSTOM2;
	v_p3 = CUSTOM3;
	VERTEX.y += (look_exag - 1.0) * UV2.x;
}

// Curtain-wall glass: its own tint, a faint sky reflection rising up each floor.
vec3 glass_at(vec3 tint, float rise) {
	return mix(tint * 0.85, tint + to_linear(vec3(0.55, 0.62, 0.70)) * 0.06, smoothstep(0.0, 1.0, rise));
}

// A house or office window seen from the street: a dark neutral, a little sky near the top, and per
// window (seed) its own brightness, pale blinds drawn part way, or curtains at the sides.
// rise: 0 at the sill, 1 at the head; across: -1..1 side to side.
vec3 pane(float rise, float across, float seed) {
	vec3 g = to_linear(vec3(0.20, 0.21, 0.22)) * (0.75 + 0.5 * fract(seed * 13.7));
	g += to_linear(vec3(0.50, 0.56, 0.62)) * 0.10 * smoothstep(0.55, 1.0, rise);
	if (seed < 0.32) {
		float drop = 0.25 + 0.55 * fract(seed * 7.3);
		float slat = 0.85 + 0.15 * step(0.5, fract(rise * 18.0));
		g = mix(g, to_linear(vec3(0.74, 0.71, 0.64)) * 0.55 * slat, step(1.0 - drop, rise) * 0.9);
	} else if (seed < 0.48) {
		g = mix(g, to_linear(vec3(0.78, 0.72, 0.60)) * 0.45, smoothstep(0.55, 0.62, abs(across)) * 0.85);
	}
	return g;
}

// A rectangle's coverage, antialiased over the pixel's footprint fw.
float aa_box(vec2 p, vec2 half_size, vec2 fw) {
	vec2 q = clamp((half_size - abs(p)) / max(fw, vec2(1e-4)) + 0.5, 0.0, 1.0);
	return q.x * q.y;
}

void fragment() {
	vec3 wall = v_color.rgb;
	float style = floor(v_p1.w + 0.5);
	float ground_h = v_p1.x;
	float floor_h = v_p1.y;
	float top = v_p1.z;
	float share = v_p2.x;
	float win_h = v_p2.y;
	float sill = v_p2.z;
	float pitch = v_p2.w;
	vec3 trim = unpack_rgb(v_p3.x);
	vec3 tint = unpack_rgb(v_p3.y);
	float material = floor(v_p3.z + 0.5);
	float dist = -VERTEX.z;
	float detail = 1.0 - smoothstep(fade_near, fade_far, dist);
	vec2 uv = UV;
	vec2 fw_uv = fwidth(UV);
	vec3 col = wall;
	// a faint, large-scale unevenness so a long stucco wall is not one flat swatch
	col *= 0.97 + 0.06 * hash12(floor(uv * vec2(1.0, 0.5)));
	if (material > 1.5 && material < 2.5) {  // brick: coursing, fading out with distance
		float course = step(0.88, fract(uv.y / 0.30)) * detail;
		col *= 1.0 - 0.10 * course;
	}

	float base_top = v_p3.w;
	if (base_top > 0.0 && uv.y < base_top && style != 8.0 && style != 9.0 && style != 7.0 && style != 6.0) {
		// masonry base: a darker stone with rusticated joints
		col = mix(trim, vec3(dot(trim, vec3(0.33))), 0.4) * 0.62;
		col *= 1.0 - 0.22 * step(0.86, fract(uv.y / 0.62)) * detail;
	}

	if (style >= 1.0 && style <= 5.0) {
		float cell = (fract(uv.x) - 0.5) * pitch;
		float above = uv.y - ground_h;
		float fl = floor(above / floor_h);
		float y = above - fl * floor_h;
		float in_floors = step(0.0, above) * step(uv.y, top);
		float masonry = step(1.5, material) * step(material, 4.5);
		// belt at each floor line and a frieze band in the roof zone (strong on masonry: the top band)
		float belt = (1.0 - smoothstep(0.0, 0.10, abs(y - 0.0))) * in_floors * step(0.5, fl);
		col = mix(col, mix(col, trim, 0.35), belt * 0.4 * detail);
		float frieze = step(top, uv.y) * (1.0 - step(top + 0.45 + 0.35 * masonry, uv.y));
		col = mix(col, mix(col, trim, 0.5 + 0.4 * masonry), frieze);
		float course = masonry * step(top - floor_h, uv.y) * (1.0 - step(top - floor_h + 0.25, uv.y)) * step(base_top + 0.5, uv.y);
		col = mix(col, trim * 0.9, course);
		// a darker plinth at the foot of the wall
		col *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.35, uv.y)) * step(-2.0, uv.y);
		vec3 wcol = col;
		float has = 0.0;
		float ww = share * pitch;
		float wh = win_h;
		if (base_top > 0.0 && uv.y < base_top) {   // base floors: larger openings
			ww = min(ww * 1.4, pitch - 0.5);
			wh = min(win_h * 1.15, floor_h - 0.6);
		}
		float seed = hash12(vec2(floor(uv.x) + fract(v_p3.x * 0.000137) * 101.0, fl * 7.0 + fract(v_p3.y * 0.000071) * 53.0));
		vec2 fw = vec2(fw_uv.x * pitch, fw_uv.y);
		// windows resolve while a window spans a few pixels; past that the wall shows their average
		float resolve = 1.0 - smoothstep(0.25, 0.6, max(fw.x / max(ww, 0.3), fw.y / max(wh, 0.3)) * 2.0);
		vec3 avg_glass = style == 5.0 ? glass_at(tint, 0.5) : to_linear(vec3(0.22, 0.23, 0.24));
		float coverage = style == 5.0 ? 0.85 : (ww / pitch) * min(wh / floor_h, 1.0);
		if (style == 5.0) {  // curtain wall: glass between mullions, spandrels at the slabs
			float spandrel = step(win_h, y);
			float mullion = step(abs(cell), 0.04) + step(pitch * 0.5 - 0.04, abs(cell));
			vec3 g = glass_at(tint, y / max(win_h, 0.1)) * (0.92 + 0.16 * seed);
			wcol = mix(g, wall, spandrel);
			wcol = mix(wcol, trim, clamp(mullion, 0.0, 1.0) * detail);
			has = step(0.0, above) * step(uv.y, top + 0.0001);
			has = max(has, step(0.0, above) * step(above, top - ground_h + floor_h));
		} else if (style == 4.0) {  // ribbon windows
			float band = aa_box(vec2(0.0, y - sill - wh * 0.5), vec2(1.0, wh * 0.5), fw);
			float mullion = step(pitch * 0.5 - 0.035, abs(cell)) * detail;
			wcol = mix(pane((y - sill) / wh, cell / (pitch * 0.5), seed), trim, mullion);
			has = band * in_floors;
		} else {
			vec2 p = vec2(cell, y - sill - wh * 0.5);
			float frame = 0.10;
			float outer = aa_box(p, vec2(ww * 0.5 + frame, wh * 0.5 + frame), fw);
			float glass = aa_box(p, vec2(ww * 0.5, wh * 0.5), fw);
			float rise = (y - sill) / wh;
			vec3 g = pane(rise, p.x / (ww * 0.5), seed);
			// the pane sits in a reveal: its top and one side in shadow (deeper in masonry)
			float rv = 0.12 + 0.14 * masonry;
			float reveal = (1.0 - smoothstep(0.0, rv, wh * 0.5 - p.y)) + (1.0 - smoothstep(0.0, rv * 0.7, p.x + ww * 0.5));
			g *= 1.0 - (0.45 + 0.2 * masonry) * clamp(reveal, 0.0, 1.0);
			float rail = 0.0;
			if (style == 1.0) {  // double-hung: meeting rail; wide panes get a mullion
				rail = step(abs(p.y - 0.06), 0.035) + step(abs(p.x), 0.03) * step(1.2, ww);
			} else if (style == 2.0) {  // picture window with narrow side lights
				rail = step(abs(abs(p.x) - ww * 0.30), 0.03);
			} else {  // punched office window: a center mullion and a transom
				rail = step(abs(p.x), 0.035) + step(abs(p.y - wh * 0.25), 0.03);
			}
			vec3 t = masonry > 0.5 ? trim * 0.55 : (style == 3.0 ? mix(trim, col, 0.5) : trim);
			wcol = mix(t, mix(g, t, clamp(rail, 0.0, 1.0) * detail), glass);
			float sill_band = box(vec2(cell, y - sill + frame + 0.05), vec2(ww * 0.5 + 0.18, 0.06)) * detail;
			wcol = mix(wcol, trim * 0.9, sill_band * (1.0 - outer));
			has = clamp(outer + sill_band, 0.0, 1.0) * in_floors;
		}
		vec3 near_col = mix(col, wcol, has);
		vec3 far_col = mix(col, avg_glass, coverage * in_floors);
		col = mix(far_col, near_col, resolve);
	} else if (style == 6.0) {  // garage door: panels
		float panel = step(0.86, fract(uv.y / 0.53));
		col = wall * (1.0 - 0.18 * panel * detail);
	} else if (style == 7.0) {  // entry: a dark door with a glazed upper panel
		float u = fract(uv.x);
		float door = box(vec2(u - 0.5, uv.y - 1.05), vec2(0.40, 1.05));
		float lite = box(vec2(u - 0.5, uv.y - 1.55), vec2(0.26, 0.40));
		col = mix(wall * 0.55, wall, door);
		col = mix(col, to_linear(vec3(0.16, 0.17, 0.18)), lite * detail);
	} else if (style == 8.0 || style == 9.0) {  // storefront or lobby glazing
		float u = uv.x * pitch;
		float bay = style == 8.0 ? 1.6 : 1.5;
		float mullion = step(bay * 0.5 - 0.05, abs(fract(u / bay) - 0.5) * bay);
		float kick = 1.0 - step(0.45, uv.y);
		float transom = step(abs(uv.y - 2.55), 0.05) * step(8.0, style) * (1.0 - step(9.0, style));
		float sseed = hash12(vec2(floor(u / bay), fract(v_p3.x * 0.000137) * 31.0));
		vec3 g = to_linear(vec3(0.15, 0.15, 0.16)) * (0.8 + 0.4 * sseed);
		g += to_linear(vec3(0.55, 0.60, 0.66)) * 0.14 * smoothstep(1.0, 3.2, uv.y);
		g += to_linear(vec3(0.70, 0.60, 0.45)) * 0.10 * step(0.45, sseed) * (1.0 - smoothstep(0.6, 2.2, uv.y));
		col = mix(g, wall * 0.35, clamp(mullion + kick + transom, 0.0, 1.0));
	} else if (style == 10.0) {  // tile: rolls running down the slope
		float roll = abs(fract(uv.x) - 0.5) * 2.0;
		col = wall * mix(0.78, 1.05, smoothstep(0.0, 0.6, 1.0 - roll) * detail + (1.0 - detail) * 0.6);
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	DIFFUSE_LIGHT += toon_diffuse(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, VIEW, 0.10, 1.0);
}
