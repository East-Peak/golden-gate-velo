// Inverted-hull outline for use as `next_pass` of a toon material.
// Width is constant in screen pixels (grown in clip space) and thins to nothing between
// fade_start and fade_end (meters from camera). Hard-edged meshes should store a smoothed
// normal in CUSTOM0.xyz and set use_smooth_normal = true, otherwise corners split open.
shader_type spatial;
render_mode unshaded, cull_front, blend_mix, depth_draw_never;

uniform vec4 outline_color : source_color = vec4(0.10, 0.09, 0.14, 1.0);
uniform float outline_strength : hint_range(0.0, 1.0) = 0.75; // 0 = invisible, 1 = opaque
uniform float width_px : hint_range(0.0, 8.0) = 1.25;
uniform float fade_start : hint_range(0.0, 2000.0) = 60.0;
uniform float fade_end : hint_range(0.0, 3000.0) = 450.0;
uniform float min_width_px : hint_range(0.0, 2.0) = 0.45;
uniform bool use_smooth_normal = false;

void vertex() {
	vec3 n = use_smooth_normal ? CUSTOM0.xyz : NORMAL;
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float dist = -view_pos.z;
	float w = width_px * (1.0 - smoothstep(fade_start, fade_end, dist));
	vec4 clip = PROJECTION_MATRIX * view_pos;
	// Below min_width the hull stops growing (back faces hide behind the mesh), never
	// collapse single vertices: that stretches triangles across the whole screen.
	w = (w < min_width_px || clip.w < 0.5) ? 0.0 : w;
	vec3 nv = normalize(MODELVIEW_NORMAL_MATRIX * n);
	vec2 dir = (PROJECTION_MATRIX * vec4(nv, 0.0)).xy;
	dir = dir / max(length(dir), 0.0001);
	clip.xy += dir * (w * 2.0 / VIEWPORT_SIZE) * clip.w;
	POSITION = outline_strength <= 0.0 ? vec4(2.0, 2.0, 2.0, 1.0) : clip;
}

void fragment() {
	ALBEDO = outline_color.rgb;
	ALPHA = outline_strength;
}
