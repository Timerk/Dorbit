shader_type spatial;
render_mode cull_disabled;

// One finish per batch. COLOR stores sqrt(linear reflectance) and lamp power.
// UV stores metal response (+2 for the worn apron) and microfacet roughness.
uniform bool freight = false;
varying vec3 local;

void vertex() {
	local = VERTEX;
	if (freight) {
		float phase = dot(MODEL_MATRIX[3].xz, vec2(0.61, 0.73));
		VERTEX.y += 0.061 * sin(TIME * 2.31 + phase);
	}
}

float grain(vec2 p) {
	vec3 a = fract(p.xyx * 0.1031);
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

float field(vec2 p) {
	vec2 a = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(a), grain(a + vec2(1, 0)), f.x),
		mix(grain(a + vec2(0, 1)), grain(a + vec2(1)), f.x), f.y);
}

void fragment() {
	vec3 tint = COLOR.rgb * COLOR.rgb;
	float rough = UV.y;
	float metal = UV.x;
	float distance_to_eye = length(VERTEX);
	if (metal > 1.0) {
		metal -= 2.0;
		vec2 uv = local.xz;
		float detail = 1.0 - smoothstep(5.0, 32.0, distance_to_eye);
		float cloud = 0.45 * field(uv * 0.9) + 0.32 * field(uv * vec2(6, 3))
			+ 0.23 * mix(0.5, field(uv * vec2(42, 15)), detail);
		float scars = smoothstep(0.62, 0.75, cloud) * detail;
		tint = mix(tint * (1.35 - 0.51 * cloud), vec3(0.064, 0.071, 0.085), scars);
		rough = 0.15 + 0.27 * cloud + 0.18 * scars;
	}
	// The lamp and paint values are linear. Compatibility lights in sRGB.
	float power = COLOR.a * 12.6;
	// UV2 contains diffuse spill from the warm workshops and cool task
	// lights, baked on the same triangles as the fittings. This also keeps
	// the recesses illuminated on renderers with few per-object lights.
	vec3 spill = UV2.x * vec3(2.6, 1.08, 0.36) + UV2.y * vec3(0.6, 1.1, 1.6);
	vec3 lit = tint * (power + 0.14) + sqrt(tint) * spill * 0.82;
	// Pale ceramics retain their seams in direct sunlight.
	tint *= 1.0 - 0.21 * smoothstep(0.35, 0.8, tint.g);
	if (OUTPUT_IS_SRGB) {
		tint = pow(tint, vec3(1.0 / 2.2));
		lit = pow(lit, vec3(1.0 / 2.2));
	}
	ALBEDO = tint;
	EMISSION = lit;
	METALLIC = metal;
	ROUGHNESS = rough;
}
