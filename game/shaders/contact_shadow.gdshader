// Soft contact shadow under the bike: an ellipse that darkens the road (multiply blend), densest
// under the tires. Grounds the rider in tree shade too, where the sun shadow is lost.
shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 shade : source_color = vec3(0.42, 0.44, 0.55);
uniform float strength = 0.75;

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float body = 1.0 - smoothstep(0.15, 1.0, length(q));
	float tires = (1.0 - smoothstep(0.0, 0.22, abs(q.x))) * (1.0 - smoothstep(0.75, 1.0, abs(q.y)));
	float a = clamp(body * 0.7 + tires * 0.5, 0.0, 1.0) * strength;
	ALBEDO = mix(vec3(1.0), shade, a);
}
