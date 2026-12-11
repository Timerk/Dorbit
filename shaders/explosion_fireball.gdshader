shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Camera-facing turbulent puff: white-hot core, orange flame, then dark smoke as it cools.

instance uniform float progress = 0.0;
instance uniform float seed = 0.0;
instance uniform float heat = 1.0;
uniform float soot_gain = 1.0; // Renderer tuning: Compatibility lifts the cooled smoke off black space.

varying float spin;

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float noise2(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.55;
	for (int octave = 0; octave < 4; octave++) {
		total += noise2(p) * amplitude;
		p = p * 2.03 + vec2(17.1, 9.4);
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = center + (right * VERTEX.x + up * VERTEX.y) * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	spin = seed * 6.2831853;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * p;
	float t = clamp(progress, 0.0, 1.0);
	// Domain-warped billows roll outward as the puff expands.
	vec2 warp = vec2(fbm(p * 1.7 + seed * 11.0), fbm(p * 1.7 + vec2(5.2, 1.3) + seed * 7.0)) - 0.5;
	float turbulence = fbm(p * 2.4 + warp * 1.6 + vec2(seed * 31.0, seed * 17.0) - p * t * 1.5);
	float radius = length(p) + (turbulence - 0.5) * 0.6;
	float edge = 0.45 + 0.4 * sqrt(t);
	float body = 1.0 - smoothstep(edge - 0.25, edge, radius);
	// Heat drains from the outside in; fine detail breaks the flame into licks and soot.
	float detail = fbm(p * 6.5 + warp * 2.0 + vec2(seed * 13.0, t * 2.5));
	float inner = clamp(1.0 - radius / edge, 0.0, 1.0);
	float temperature = clamp(inner * 1.6 * heat * (1.0 - t * 1.5) + (turbulence - 0.5) * 0.7 + (detail - 0.5) * 0.9 - t * 0.3 + 0.12, 0.0, 1.0);
	vec3 soot = vec3(0.05, 0.045, 0.045) * (0.5 + turbulence + detail * 0.5) * soot_gain;
	vec3 color = mix(vec3(0.3, 0.035, 0.01), vec3(0.95, 0.3, 0.05), smoothstep(0.12, 0.38, temperature));
	color = mix(color, vec3(1.0, 0.68, 0.22), smoothstep(0.38, 0.62, temperature));
	color = mix(color, vec3(1.0, 0.94, 0.8), smoothstep(0.68, 0.92, temperature));
	// HDR: hot regions exceed 1.0 so bloom catches them; filmic keeps them from clipping.
	color *= 0.8 + temperature * temperature * 3.2;
	float glowing = smoothstep(0.03, 0.2, temperature);
	ALBEDO = mix(soot, color, glowing);
	float smoke_alpha = 0.9 * (1.0 - smoothstep(0.55, 1.0, t)) * (0.6 + detail * 0.5);
	ALPHA = clamp(body * mix(smoke_alpha, 1.0, glowing), 0.0, 1.0);
}
