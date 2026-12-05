// Painted-looking sky: a soft marine gradient, a warm glow around the sun and soft layered
// clouds. Static (no TIME) so the radiance cubemap renders once, which matters on web.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.20, 0.42, 0.74);
uniform vec3 mid_color : source_color = vec3(0.45, 0.66, 0.88);
uniform vec3 horizon_color : source_color = vec3(0.80, 0.86, 0.90);
uniform vec3 glow_color : source_color = vec3(1.0, 0.72, 0.42);
uniform vec3 ground_color : source_color = vec3(0.62, 0.72, 0.80);
uniform vec3 cloud_light : source_color = vec3(1.0, 0.93, 0.82);
uniform vec3 cloud_dark : source_color = vec3(0.60, 0.67, 0.80);
uniform float cloud_coverage = 0.50;
uniform float cloud_scale = 2.2;
uniform float sun_size = 0.018;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + 11.7;
		a *= 0.5;
	}
	return s;
}

void sky() {
	vec3 dir = EYEDIR;
	float up = dir.y;
	vec3 sun_dir = normalize(LIGHT0_DIRECTION);
	float sun_amt = max(dot(dir, sun_dir), 0.0);
	vec3 col;
	if (up >= 0.0) {
		float g = pow(clamp(up, 0.0, 1.0), 0.55);
		col = mix(horizon_color, mid_color, smoothstep(0.0, 0.35, g));
		col = mix(col, zenith_color, smoothstep(0.30, 1.0, g));
		col = mix(col, glow_color, pow(sun_amt, 6.0) * 0.55 * (1.0 - smoothstep(0.0, 0.7, up)));
	} else {
		col = mix(horizon_color, ground_color, clamp(-up * 8.0, 0.0, 1.0));
	}
	if (up > 0.015) {
		vec2 p = dir.xz / (up + 0.18) * cloud_scale;
		float n = fbm(p + vec2(3.0, 1.0));
		float body = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.22, n);
		float shade = smoothstep(0.0, 0.5, fbm(p * 1.15 + vec2(0.35, -0.5)) - n + 0.35);
		vec3 cc = mix(cloud_light, cloud_dark, shade);
		cc = mix(cc, glow_color, pow(sun_amt, 5.0) * 0.45);
		col = mix(col, cc, body * smoothstep(0.015, 0.20, up) * 0.92);
	}
	float disc = smoothstep(sun_size * 1.5, sun_size, acos(clamp(sun_amt, 0.0, 1.0)));
	col = mix(col, vec3(1.0, 0.95, 0.82), disc * float(LIGHT0_ENABLED));
	COLOR = col;
}
