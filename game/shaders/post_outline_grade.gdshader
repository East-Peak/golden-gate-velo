// Full-screen post on a quad under the camera: depth + luminance edge lines (terrain ridges,
// building faces) fading with distance, then the color grade. Reads the screen, so it renders in
// the transparent pass and the outline hulls draw after it, ungraded.
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;
global uniform float look_outline_strength;
global uniform float look_saturation;
global uniform float look_contrast;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec4 line_color : source_color = vec4(0.08, 0.07, 0.11, 1.0);
uniform float line_px = 1.0;
uniform float depth_threshold = 0.12;
uniform float luma_threshold = 0.20;
uniform float luma_weight = 0.55;
uniform float fade_start = 40.0;
uniform float fade_end = 300.0;
uniform float exposure = 1.04;
uniform vec3 shadow_cool = vec3(0.485, 0.50, 0.535);
uniform vec3 highlight_warm = vec3(0.565, 0.51, 0.44);
uniform float split_strength = 0.35;
uniform float vignette = 0.22;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec3 ndc = vec3(uv, d) * 2.0 - 1.0;
	vec4 v = inv_proj * vec4(ndc, 1.0);
	return -v.z / v.w;
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec2 px = line_px / VIEWPORT_SIZE;
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	if (look_outline_strength > 0.0) {
		float dc = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
		// Edges are where 1/depth stops being locally linear (planes, however steep, are linear in
		// 1/depth), so a flat road running to the horizon draws no line and a silhouette does.
		float inv_c = 1.0 / max(dc, 0.01);
		float inv_n = 1.0 / max(view_depth(SCREEN_UV + vec2(0.0, -px.y), INV_PROJECTION_MATRIX), 0.01);
		float inv_s = 1.0 / max(view_depth(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX), 0.01);
		float inv_e = 1.0 / max(view_depth(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX), 0.01);
		float inv_w = 1.0 / max(view_depth(SCREEN_UV + vec2(-px.x, 0.0), INV_PROJECTION_MATRIX), 0.01);
		float curve = max(abs(inv_n + inv_s - 2.0 * inv_c), abs(inv_e + inv_w - 2.0 * inv_c)) / inv_c;
		float depth_edge = smoothstep(depth_threshold, depth_threshold * 2.0, curve);
		float ln = luma(texture(screen_tex, SCREEN_UV + vec2(0.0, -px.y)).rgb);
		float ls = luma(texture(screen_tex, SCREEN_UV + vec2(0.0, px.y)).rgb);
		float le = luma(texture(screen_tex, SCREEN_UV + vec2(px.x, 0.0)).rgb);
		float lw = luma(texture(screen_tex, SCREEN_UV + vec2(-px.x, 0.0)).rgb);
		float l_edge = smoothstep(luma_threshold, luma_threshold * 1.6, length(vec2(le - lw, ln - ls))) * luma_weight;
		float fade = 1.0 - smoothstep(fade_start, fade_end, dc);
		float edge = max(depth_edge, l_edge) * fade * look_outline_strength;
		col = mix(col, line_color.rgb, edge);
	}
	col *= exposure;
	float l = luma(col);
	col = mix(vec3(l), col, look_saturation);
	col = (col - 0.5) * look_contrast + 0.5;
	vec3 sh = (shadow_cool - 0.5) * 2.0 * split_strength;
	vec3 hi = (highlight_warm - 0.5) * 2.0 * split_strength;
	float lm = clamp(luma(col), 0.0, 1.0);
	col += sh * (1.0 - lm) * (1.0 - lm) + hi * lm * lm;
	vec2 q = SCREEN_UV - 0.5;
	col *= 1.0 - vignette * dot(q, q) * 1.6;
	ALBEDO = clamp(col, 0.0, 1.0);
}
