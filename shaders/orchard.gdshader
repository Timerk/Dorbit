shader_type spatial;
// A single lit shell. The vein centrelines carry a pulse from root to tip,
// with distinct armour, soft tissue and seed membranes on the same branches.
uniform float phase;
uniform sampler2D cuticle : filter_linear_mipmap, repeat_enable;

void vertex() {
	// Each frond opens as the pulse reaches its tip. Its stem stays rooted.
	if (UV2.x == 1.0) {
		vec3 spread = (COLOR.rgb - 0.5) * 36.0;
		VERTEX += spread * UV.y * UV.y * cos(phase + UV2.y - 5.2);
	}
}

void fragment() {
	float t = UV.y;
	float a = UV.x * TAU;
	float kind = UV2.x;
	float bloom = step(1.5, kind);
	float leaf = smoothstep(0.1, 0.9, kind) - bloom;
	float wave = phase - t * 5.2 + UV2.y;
	float pulse = pow(0.5 + 0.5 * cos(wave), 5.0);
	vec2 grain = texture(cuticle, UV * vec2(1.0, 1.5)).rg;
	float x = a * 5.0 + (1.0 - leaf) * (t * 5.0 + 0.48 * sin(t * 11.0));
	float ribs = cos(x + 0.86 * grain.x);
	float cells = sin(a * 24.0 + sin(43.0 * t) + t * 9.0 + 5.0 * grain.y);
	float seam = smoothstep(0.88, 0.98, ribs) * (0.68 + 0.32 * cells);
	float barb = sin(54.0 * t - 7.0 * abs(cos(a)) + 2.3 * grain.x);
	float smooth_edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	vec3 skin = mix(vec3(0.009, 0.037, 0.038), vec3(0.074, 0.33, 0.19), 0.39 + ribs * 0.31 + leaf * 0.20);
	skin *= 0.18 + grain.y * 1.33 + 0.1 * cells;
	vec3 sap = mix(vec3(0.04, 0.81, 0.33), vec3(1.0, 0.26, 0.013), smoothstep(0.42, 0.76, t + bloom));
	vec3 light = sap * (0.22 + pulse * 1.88) * (seam + smooth_edge * 0.24 + 0.016);
	light += sap * leaf * (smooth_edge * 0.72 + 0.08 + 0.07 * barb) * (1.0 + pulse);
	light += vec3(1.0, 0.24, 0.017) * bloom * (0.68 + pulse * 1.6) * (0.75 + grain.x * 0.7 + 0.4 * ribs);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(skin) : skin;
	ROUGHNESS = 0.32 + grain.x * 0.28;
	METALLIC = 0.42 - leaf * 0.24;
	EMISSION = OUTPUT_IS_SRGB ? sqrt(light) : light;
}
