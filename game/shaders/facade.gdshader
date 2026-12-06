// Rule-dressed building faces (see game/world/facade_geometry.gd for the vertex layout). The window
// rhythm, trim, sills, glass, doors and storefront glazing are drawn here; bays, cornices and
// recesses are real geometry. Styles: 0 plain, 1 double-hung, 2 picture, 3 punched, 4 ribbon,
// 5 curtain wall, 6 garage door, 7 entry door, 8 storefront, 9 lobby glass, 10 roof tile.
// Detail fades to an even window tone with distance, so far walls do not shimmer.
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

// Glass: dark, with the sky's reflection brighter toward the top of each pane.
vec3 glass_at(vec3 tint, float rise) {
	return mix(tint * 0.75, mix(tint, to_linear(vec3(0.62, 0.70, 0.78)), 0.45), smoothstep(0.0, 1.0, rise));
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
	vec3 col = wall;
	// a faint, large-scale unevenness so a long stucco wall is not one flat swatch
	col *= 0.97 + 0.06 * hash12(floor(uv * vec2(1.0, 0.5)));
	if (material > 1.5 && material < 2.5) {  // brick: coursing, fading out with distance
		float course = step(0.88, fract(uv.y / 0.30)) * detail;
		col *= 1.0 - 0.10 * course;
	}

	if (style >= 1.0 && style <= 5.0) {
		float cell = (fract(uv.x) - 0.5) * pitch;
		float above = uv.y - ground_h;
		float fl = floor(above / floor_h);
		float y = above - fl * floor_h;
		float in_floors = step(0.0, above) * step(uv.y, top);
		// belt at each floor line and a frieze band in the roof zone
		float belt = (1.0 - smoothstep(0.0, 0.10, abs(y - 0.0))) * in_floors * step(0.5, fl);
		col = mix(col, mix(col, trim, 0.35), belt * 0.4 * detail);
		float frieze = step(top, uv.y) * (1.0 - step(top + 0.45, uv.y));
		col = mix(col, mix(col, trim, 0.5), frieze * detail);
		// a darker plinth at the foot of the wall
		col *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.35, uv.y)) * step(-2.0, uv.y);
		vec3 wcol = col;
		float has = 0.0;
		float ww = share * pitch;
		if (style == 5.0) {  // curtain wall: glass between mullions, spandrels at the slabs
			float spandrel = step(win_h, y);
			float mullion = step(abs(cell), 0.04) + step(pitch * 0.5 - 0.04, abs(cell));
			wcol = mix(glass_at(tint, y / max(win_h, 0.1)), wall, spandrel);
			wcol = mix(wcol, trim, clamp(mullion, 0.0, 1.0));
			has = step(0.0, above) * step(uv.y, top + 0.0001);
			has = max(has, step(0.0, above) * step(above, top - ground_h + floor_h));
		} else if (style == 4.0) {  // ribbon windows
			float band = step(sill, y) * step(y, sill + win_h);
			float mullion = step(pitch * 0.5 - 0.035, abs(cell));
			wcol = mix(glass_at(tint, (y - sill) / win_h), trim, mullion);
			has = band * in_floors;
		} else {
			vec2 p = vec2(cell, y - sill - win_h * 0.5);
			float frame = 0.11;
			float outer = box(p, vec2(ww * 0.5 + frame, win_h * 0.5 + frame));
			float glass = box(p, vec2(ww * 0.5, win_h * 0.5));
			float rise = (y - sill) / win_h;
			vec3 g = glass_at(tint, rise);
			// the pane sits in a reveal: its top and one side are in shadow
			float reveal = (1.0 - smoothstep(0.0, 0.12, win_h * 0.5 - p.y)) + (1.0 - smoothstep(0.0, 0.08, p.x + ww * 0.5));
			g *= 1.0 - 0.45 * clamp(reveal, 0.0, 1.0);
			float rail = 0.0;
			if (style == 1.0) {  // double-hung: meeting rail; wide panes get a mullion
				rail = step(abs(p.y - 0.06), 0.035) + step(abs(p.x), 0.03) * step(1.2, ww);
			} else if (style == 2.0) {  // picture window with narrow side lights
				rail = step(abs(abs(p.x) - ww * 0.30), 0.03);
			} else {  // punched office window: a center mullion and a transom
				rail = step(abs(p.x), 0.035) + step(abs(p.y - win_h * 0.25), 0.03);
			}
			vec3 t = style == 3.0 ? mix(trim, col, 0.5) : trim;
			wcol = mix(t, mix(g, trim, clamp(rail, 0.0, 1.0)), glass);
			float sill_band = box(vec2(cell, y - sill + frame + 0.05), vec2(ww * 0.5 + 0.18, 0.06));
			wcol = mix(wcol, trim * 0.9, sill_band * (1.0 - outer));
			has = clamp(outer + sill_band, 0.0, 1.0) * in_floors;
		}
		col = mix(col, wcol, has * detail);
		// far away the windows become their average: the wall's glass coverage in a dark glass tone
		float coverage = style == 5.0 ? 0.85 : share * min(win_h / floor_h, 1.0);
		col = mix(col, glass_at(tint, 0.5) * 0.8, coverage * in_floors * (1.0 - detail));
	} else if (style == 6.0) {  // garage door: panels
		float panel = step(0.86, fract(uv.y / 0.53));
		col = wall * (1.0 - 0.18 * panel * detail);
	} else if (style == 7.0) {  // entry: a dark door with a glazed upper panel
		float u = fract(uv.x);
		float door = box(vec2(u - 0.5, uv.y - 1.05), vec2(0.40, 1.05));
		float lite = box(vec2(u - 0.5, uv.y - 1.55), vec2(0.26, 0.40));
		col = mix(wall * 0.55, wall, door);
		col = mix(col, glass_at(to_linear(vec3(0.15, 0.18, 0.22)), 0.6), lite * detail);
	} else if (style == 8.0 || style == 9.0) {  // storefront or lobby glazing
		float u = uv.x * pitch;
		float bay = style == 8.0 ? 1.6 : 1.5;
		float mullion = step(bay * 0.5 - 0.05, abs(fract(u / bay) - 0.5) * bay);
		float kick = 1.0 - step(0.45, uv.y);
		float transom = step(abs(uv.y - 2.55), 0.05) * step(8.0, style) * (1.0 - step(9.0, style));
		vec3 g = glass_at(to_linear(vec3(0.20, 0.24, 0.27)), uv.y / 3.5);
		col = mix(g, wall, clamp(mullion + kick + transom, 0.0, 1.0));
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
