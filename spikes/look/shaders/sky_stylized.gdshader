// Flat gradient sky with a hard-edged sun disc and a few flat cartoon clouds.
// Static (no TIME) so the sky radiance cubemap is rendered once, which matters on web.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.22, 0.47, 0.82);
uniform vec3 horizon_color : source_color = vec3(0.78, 0.88, 0.95);
uniform vec3 ground_color : source_color = vec3(0.50, 0.66, 0.78);
uniform float horizon_sharp : hint_range(0.1, 4.0) = 1.2;
uniform float gradient_steps : hint_range(0.0, 8.0) = 5.0;
uniform vec3 cloud_color : source_color = vec3(1.0, 0.99, 0.96);
uniform vec3 cloud_shade : source_color = vec3(0.80, 0.86, 0.95);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_scale : hint_range(0.5, 8.0) = 2.4;
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.8);
uniform float sun_size : hint_range(0.001, 0.2) = 0.045;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// One flat puffy blob per grid cell: union of three discs, returns signed coverage.
float cloud_field(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float best = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = vec2(float(i), float(j));
			vec2 id = cell + c;
			float h = hash(id);
			if (h > cloud_coverage) {
				continue;
			}
			vec2 o = vec2(hash(id + 3.1), hash(id + 7.7)) * 0.5 + 0.25;
			for (int k = 0; k < 3; k++) {
				float fk = float(k) - 1.0;
				vec2 q = (f - c) - o - vec2(fk * 0.17, abs(fk) * -0.03);
				q.y *= 2.2;
				float r = 0.17 - 0.05 * abs(fk) + 0.05 * hash(id + float(k));
				best = max(best, r - length(q));
			}
		}
	}
	return best;
}

void sky() {
	vec3 dir = EYEDIR;
	float up = dir.y;
	float g = clamp(up, 0.0, 1.0);
	g = pow(g, horizon_sharp);
	if (gradient_steps > 0.5) {
		g = floor(g * gradient_steps + 0.5) / gradient_steps; // flat painted bands
	}
	vec3 col = mix(horizon_color, zenith_color, g);
	if (up < 0.0) {
		col = mix(horizon_color, ground_color, clamp(-up * 6.0, 0.0, 1.0));
	}
	if (up > 0.02) {
		vec2 p = dir.xz / (up + 0.25) * cloud_scale;
		float c = cloud_field(p);
		float body = step(0.0, c);
		float shade = step(0.0, cloud_field(p + vec2(0.03, -0.05)) - 0.03);
		vec3 cc = mix(cloud_shade, cloud_color, shade);
		col = mix(col, cc, body * smoothstep(0.02, 0.18, up));
	}
	// Sun disc from the first directional light.
	float sd = distance(dir, normalize(LIGHT0_DIRECTION));
	col = mix(col, sun_color, step(sd, sun_size) * float(LIGHT0_ENABLED));
	COLOR = col;
}
