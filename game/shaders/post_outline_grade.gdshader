// Full-screen post on a quad under the camera, and the one display transform of the picture:
// depth + luminance edge lines (terrain ridges, building faces) fading with distance, then
// exposure, a filmic shoulder, linear-to-sRGB and the color grade. Measured on this
// Compatibility setup (desktop and web alike), the 3D pass writes its linear values straight to
// the screen with neither the Environment tonemap nor the sRGB encode, which crushed every
// shadow to black; so the Environment tonemap stays linear and this pass does both. Reads the
// screen, so it renders in the transparent pass and the outline hulls draw after it.
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;
global uniform float look_outline_strength;
global uniform float look_saturation;
global uniform float look_contrast;
global uniform float look_exposure;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec3 line_color = vec3(0.08, 0.07, 0.11);  // display (sRGB) values: mixed after the transform
uniform float line_px = 1.0;
uniform float depth_threshold = 0.12;
uniform float luma_threshold = 0.20;
uniform float luma_weight = 0.55;
uniform float near_end = 6.0;  // closer than this, objects carry their own hull outlines
uniform float near_full = 12.0;
uniform float fade_start = 40.0;
uniform float fade_end = 300.0;
uniform vec3 shadow_cool = vec3(0.485, 0.50, 0.535);
uniform vec3 highlight_warm = vec3(0.565, 0.51, 0.44);
uniform float split_strength = 0.35;
uniform float vignette = 0.22;
uniform float white = 2.2;  // highlight shoulder: lit whites roll off instead of clipping

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec3 ndc = vec3(uv, d) * 2.0 - 1.0;
	vec4 v = inv_proj * vec4(ndc, 1.0);
	return -v.z / v.w;
}

vec3 encode_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

// Hable filmic curve, normalized so `white` lands on 1.0: a gentle toe and a long shoulder.
vec3 hable(vec3 x) {
	return ((x * (0.15 * x + 0.05) + 0.004) / (x * (0.15 * x + 0.50) + 0.06)) - 0.0667;
}

// The curve runs on luminance and scales the color by it, so a lit red jersey stays red instead of
// bleaching to pink the way a per-channel curve does.
vec3 display(vec3 linear) {
	vec3 c = linear * look_exposure * 2.0;
	float l = max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 0.0001);
	float mapped = hable(vec3(l)).x / hable(vec3(white)).x;
	return encode_srgb(c * (mapped / l));
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec2 px = line_px / VIEWPORT_SIZE;
	vec3 col = display(texture(screen_tex, SCREEN_UV).rgb);
	if (look_outline_strength > 0.0) {
		float dc = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
		// Edges are where 1/depth stops being locally linear (planes, however steep, are linear in
		// 1/depth), so a flat road running to the horizon draws no line and a silhouette does.
		float inv_c = 1.0 / max(dc, 0.01);
		float inv_n = 1.0 / max(view_depth(SCREEN_UV + vec2(0.0, -px.y), INV_PROJECTION_MATRIX), 0.01);
		float inv_s = 1.0 / max(view_depth(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX), 0.01);
		float inv_e = 1.0 / max(view_depth(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX), 0.01);
		float inv_w = 1.0 / max(view_depth(SCREEN_UV + vec2(-px.x, 0.0), INV_PROJECTION_MATRIX), 0.01);
		// fade by the farthest of the five taps: a ridge against the sky or a far hillside is not
		// a line (that would rule a hard stroke along every horizon); near objects carry hulls
		float d_far = 1.0 / min(min(min(inv_c, inv_n), min(inv_s, inv_e)), inv_w);
		float curve = max(abs(inv_n + inv_s - 2.0 * inv_c), abs(inv_e + inv_w - 2.0 * inv_c)) / inv_c;
		float depth_edge = smoothstep(depth_threshold, depth_threshold * 2.0, curve);
		float ln = luma(display(texture(screen_tex, SCREEN_UV + vec2(0.0, -px.y)).rgb));
		float ls = luma(display(texture(screen_tex, SCREEN_UV + vec2(0.0, px.y)).rgb));
		float le = luma(display(texture(screen_tex, SCREEN_UV + vec2(px.x, 0.0)).rgb));
		float lw = luma(display(texture(screen_tex, SCREEN_UV + vec2(-px.x, 0.0)).rgb));
		float l_edge = smoothstep(luma_threshold, luma_threshold * 1.6, length(vec2(le - lw, ln - ls))) * luma_weight;
		float fade = (1.0 - smoothstep(fade_start, fade_end, d_far)) * smoothstep(near_end, near_full, dc);
		float edge = max(depth_edge, l_edge) * fade * look_outline_strength;
		col = mix(col, line_color, edge);
	}
	float l = luma(col);
	col = clamp(mix(vec3(l), col, look_saturation), 0.0, 1.0);
	// contrast as a soft S-curve around mid-gray: deepens mids without clipping whites or blacks
	vec3 s_curve = col * col * (3.0 - 2.0 * col);
	col += (s_curve - col) * (look_contrast - 1.0) * 2.0;
	vec3 sh = (shadow_cool - 0.5) * 2.0 * split_strength;
	vec3 hi = (highlight_warm - 0.5) * 2.0 * split_strength;
	float lm = clamp(luma(col), 0.0, 1.0);
	col += sh * (1.0 - lm) * (1.0 - lm) + hi * lm * lm;
	vec2 q = SCREEN_UV - 0.5;
	col *= 1.0 - vignette * dot(q, q) * 1.6;
	ALBEDO = clamp(col, 0.0, 1.0);
}
