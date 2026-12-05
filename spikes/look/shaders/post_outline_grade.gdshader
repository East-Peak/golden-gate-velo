// Full-screen post: depth + luminance edge lines with distance fade, then a color grade.
// Put on a 2x2 QuadMesh child of the Camera3D (extra_cull_margin large). It reads
// hint_screen_texture, so it renders in the transparent pass: transparent objects and
// 2D/UI are not in the screen copy and are not graded or outlined.
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;

group_uniforms edges;
uniform bool edges_on = true;
uniform vec4 line_color : source_color = vec4(0.10, 0.09, 0.14, 1.0);
uniform float edge_strength : hint_range(0.0, 1.0) = 0.7; // 0 = none, 1 = full line color
uniform float line_px : hint_range(0.5, 4.0) = 1.0;
uniform float depth_threshold : hint_range(0.001, 0.5) = 0.15; // relative depth jump
uniform float luma_threshold : hint_range(0.0, 1.0) = 0.22;
uniform float luma_weight : hint_range(0.0, 1.0) = 0.6;
uniform float fade_start : hint_range(0.0, 2000.0) = 50.0;
uniform float fade_end : hint_range(0.0, 3000.0) = 400.0;

group_uniforms grade;
uniform bool grade_on = true;
uniform float saturation : hint_range(0.0, 2.0) = 1.12;
uniform float contrast : hint_range(0.5, 1.8) = 1.04;
uniform float exposure : hint_range(0.5, 1.8) = 1.05;
uniform vec3 lift : source_color = vec3(0.50, 0.50, 0.50);   // 0.5 = neutral
uniform vec3 gain : source_color = vec3(0.50, 0.50, 0.50);   // 0.5 = neutral
uniform vec3 shadow_cool : source_color = vec3(0.485, 0.50, 0.53);
uniform vec3 highlight_warm : source_color = vec3(0.56, 0.51, 0.45);
uniform float split_strength : hint_range(0.0, 1.0) = 0.5;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

// Compatibility: the depth texture holds 0..1 window depth; rebuild NDC with z remapped
// (the Forward+/Mobile recipe maps only xy). Returns positive view distance.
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

	if (edges_on) {
		float dc = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
		float dn = view_depth(SCREEN_UV + vec2(0.0, -px.y), INV_PROJECTION_MATRIX);
		float ds = view_depth(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX);
		float de = view_depth(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
		float dw = view_depth(SCREEN_UV + vec2(-px.x, 0.0), INV_PROJECTION_MATRIX);
		float dmax = max(max(abs(dn - dc), abs(ds - dc)), max(abs(de - dc), abs(dw - dc)));
		float depth_edge = smoothstep(depth_threshold, depth_threshold * 2.0, dmax / max(dc, 0.01) * 10.0);

		float ln = luma(texture(screen_tex, SCREEN_UV + vec2(0.0, -px.y)).rgb);
		float ls = luma(texture(screen_tex, SCREEN_UV + vec2(0.0, px.y)).rgb);
		float le = luma(texture(screen_tex, SCREEN_UV + vec2(px.x, 0.0)).rgb);
		float lw = luma(texture(screen_tex, SCREEN_UV + vec2(-px.x, 0.0)).rgb);
		float l_edge = smoothstep(luma_threshold, luma_threshold * 1.6, length(vec2(le - lw, ln - ls))) * luma_weight;

		float fade = 1.0 - smoothstep(fade_start, fade_end, dc);
		float edge = max(depth_edge, l_edge) * fade * edge_strength;
		col = mix(col, line_color.rgb, edge);
	}

	if (grade_on) {
		col *= exposure;
		float l = luma(col);
		col = mix(vec3(l), col, saturation);
		col = (col - 0.5) * contrast + 0.5;
		// Split toning: cool shadows, warm highlights (0.5 = neutral per channel).
		vec3 sh = (shadow_cool - 0.5) * 2.0 * split_strength;
		vec3 hi = (highlight_warm - 0.5) * 2.0 * split_strength;
		float lm = clamp(luma(col), 0.0, 1.0);
		col += sh * (1.0 - lm) * (1.0 - lm) + hi * lm * lm;
		col = col * (gain * 2.0) + (lift - 0.5) * 0.2 + 0.015;
		col = clamp(col, 0.0, 1.0);
	}
	ALBEDO = col;
}
