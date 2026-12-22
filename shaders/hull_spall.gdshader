shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

instance uniform float progress = 0.0;
varying float heat;

void vertex() {
	vec3 ray = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * NORMAL * UV2.x;
	float t = clamp(progress, 0.0, 1.0);
	// Long hot tips outrun a slower fan of torn metal.
	float travel = t * (2.0 - t) * (0.85 + UV2.x * 0.67);
	float tail = max(0.0, travel - 0.60 * (1.0 - t));
	vec3 center = (VIEW_MATRIX * MODEL_MATRIX[3]).xyz + ray * mix(tail, travel, UV.y);
	// Give the incandescent tip a pixel footprint even on a distant Scout.
	float pixel = min(0.5, -2.0 * center.z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
	vec2 side = vec2(-ray.y, ray.x) / max(length(ray.xy), 0.001);
	center.xy += side * (UV.x - 0.5) * max(0.06, 3.45 * pixel) * mix(0.5, 1.0, UV.y);
	POSITION = PROJECTION_MATRIX * vec4(center, 1.0);
	heat = 1.0 - smoothstep(0.32, 1.0, t);
}

void fragment() {
	float strip = 1.0 - abs(UV.x * 2.0 - 1.0);
	float intensity = strip * heat * smoothstep(0.0, 0.65, UV.y);
	vec3 hot = mix(vec3(1.0, 0.09, 0.004), vec3(2.6, 1.15, 0.21), UV.y * heat);
	float chip = smoothstep(0.81, 0.92, UV.y);
	ALBEDO = mix(hot, vec3(0.12, 0.046, 0.02), chip * progress) * intensity;
	ALPHA = intensity;
}
