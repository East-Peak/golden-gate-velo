// Inverted-hull outline as next_pass of a lit material. Closed meshes only. Constant pixel
// width grown in clip space, fading to nothing with distance. Smoothed normals live in CUSTOM0.
shader_type spatial;
render_mode unshaded, cull_front, blend_mix, depth_draw_never;
global uniform float look_exag;
global uniform float look_outline_strength;
global uniform float look_outline_width;

uniform vec4 outline_color : source_color = vec4(0.08, 0.07, 0.11, 1.0);
uniform float fade_start = 50.0;
uniform float fade_end = 380.0;
uniform float min_width_px = 0.45;
uniform bool use_smooth_normal = false;
uniform int exag_mode = 0;

void vertex() {
	if (exag_mode == 1) {
		float s = max(length(MODEL_MATRIX[1].xyz), 0.0001);
		VERTEX.y += (look_exag - 1.0) * MODEL_MATRIX[3].y / s;
	} else if (exag_mode == 2) {
		VERTEX.y += (look_exag - 1.0) * UV2.x;
	}
	vec3 n = use_smooth_normal ? CUSTOM0.xyz : NORMAL;
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float dist = -view_pos.z;
	float w = look_outline_width * (1.0 - smoothstep(fade_start, fade_end, dist));
	vec4 clip = PROJECTION_MATRIX * view_pos;
	w = (w < min_width_px || clip.w < 0.5) ? 0.0 : w;
	vec3 nv = normalize(MODELVIEW_NORMAL_MATRIX * n);
	vec2 dir = (PROJECTION_MATRIX * vec4(nv, 0.0)).xy;
	dir = dir / max(length(dir), 0.0001);
	clip.xy += dir * (w * 2.0 / VIEWPORT_SIZE) * clip.w;
	POSITION = look_outline_strength <= 0.0 ? vec4(2.0, 2.0, 2.0, 1.0) : clip;
}

void fragment() {
	ALBEDO = outline_color.rgb;
	ALPHA = look_outline_strength;
}
