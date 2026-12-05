// The bay and ocean: depth-tinted from the terrain's own height grid (shallows are turquoise, the
// deep is blue-green), a thin animated foam line at the shore, and sparkle toward the sun.
// Emissive only, tessellated by the mesh (compatibility fog is per vertex).
shader_type spatial;
render_mode specular_disabled, fog_disabled;
global uniform float look_fog_density;
global uniform vec3 look_fog_color;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform vec4 height_rect;
uniform vec3 shallow_color : source_color = vec3(0.36, 0.70, 0.68);
uniform vec3 mid_color : source_color = vec3(0.20, 0.52, 0.64);
uniform vec3 deep_color : source_color = vec3(0.12, 0.38, 0.54);
uniform vec3 sky_color : source_color = vec3(0.70, 0.82, 0.92);
uniform vec3 sun_dir = vec3(0.5, 0.4, 0.3);
varying vec3 v_pos;

void vertex() {
	v_pos = VERTEX;
}

void fragment() {
	vec2 uv = (v_pos.xz - height_rect.xy) / height_rect.zw;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	vec2 over = max(max(-uv, uv - 1.0), 0.0) * height_rect.zw;  // meters outside the box
	float h = mix(-5.0 - length(over) * 0.02, texture(height_tex, clamp(uv, 0.0, 1.0)).r, inside);
	float depth = max(-h, 0.0);
	float n1 = texture(noise_tex, v_pos.xz / 53.0 + vec2(TIME * 0.004, 0.0)).r;
	float n2 = texture(noise_tex, v_pos.xz / 11.0 - vec2(0.0, TIME * 0.02)).r;
	vec3 col = mix(shallow_color, mid_color, smoothstep(0.2, 4.0, depth));
	col = mix(col, deep_color, smoothstep(5.5, 30.0, depth));
	col *= 0.9 + 0.2 * n1;
	// foam: a thin line where the water meets the land, wobbling with the swell
	float wobble = 0.22 + 0.18 * n2 + 0.10 * sin(TIME * 0.7 + n1 * 12.0);
	float foam = (1.0 - smoothstep(wobble * 0.5, wobble, depth)) * inside;
	foam += (1.0 - smoothstep(0.6, 1.1, abs(depth - (1.0 + 0.5 * sin(TIME * 0.5 + n1 * 9.0))))) * 0.28 * step(n2, 0.5) * inside;
	col = mix(col, vec3(0.92, 0.96, 0.98), clamp(foam, 0.0, 1.0));
	// sheen toward the horizon and sparkle toward the sun
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float grazing = pow(1.0 - clamp(view_world.y, 0.0, 1.0), 4.0);
	col = mix(col, sky_color, grazing * 0.55);
	vec3 refl = reflect(-view_world, normalize(vec3((n2 - 0.5) * 0.35, 1.0, (n1 - 0.5) * 0.35)));
	float glint = pow(max(dot(refl, normalize(sun_dir)), 0.0), 60.0);
	col += vec3(1.0, 0.82, 0.55) * glint * 0.9;
	// own haze: the sea runs to the horizon and must end in the same color as the sky
	float dist = length(VERTEX);
	float haze = 1.0 - exp(-dist * look_fog_density * 1.35);
	col = mix(col, look_fog_color, clamp(haze, 0.0, 1.0));
	ALBEDO = vec3(0.0);
	EMISSION = col;
}

void light() {
}
