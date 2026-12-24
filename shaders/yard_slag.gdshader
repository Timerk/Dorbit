shader_type spatial;

// A fused iron bloom. The same cracked casting, simplified for the orbital belt.
// Red measures recession below the rind, green bands the flow of molten iron.
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;
uniform bool distant = false;
varying vec3 local;
varying vec3 facing;

void vertex() {
	local = VERTEX * (distant ? 48.0 : length(MODEL_MATRIX[0].xyz));
	facing = NORMAL;
}

void fragment() {
	vec3 w = pow(abs(normalize(facing)), vec3(5.0));
	w /= w.x + w.y + w.z;
	vec3 p = local / 24.0;
	vec3 grain = texture(stone, p.yz).rgb * w.x + texture(stone, p.zx).rgb * w.y + texture(stone, p.xy).rgb * w.z;
	float pit = COLOR.r;
	float dirt = texture(weather, (local.xz + local.y * vec2(0.38, 0.79)) / 38.0).r;
	float rust = smoothstep(0.93, 1.24, pit * 0.61 + dirt + 0.54 * (1.0 - UV.x));
	float sheen = smoothstep(0.15, 0.93, UV.y + 0.25 * COLOR.g) * (1.0 - rust);
	vec3 tint = mix(vec3(0.035, 0.043, 0.054), vec3(0.19, 0.23, 0.26), sheen);
	tint = mix(tint, vec3(0.135, 0.039, 0.015), rust);
	if (!distant || length(VERTEX) < 14000.0) {
		vec2 a = texture(relief, p.yz).rg * 2.0 - 1.0;
		vec2 b = texture(relief, p.zx).rg * 2.0 - 1.0;
		vec2 c = texture(relief, p.xy).rg * 2.0 - 1.0;
		vec3 slope = vec3(0.0, a) * w.x + vec3(b.y, 0.0, b.x) * w.y + vec3(c, 0.0) * w.z;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * slope * ((distant ? 1.02 : 0.66) / length(MODEL_MATRIX[0].xyz)));
	}
	if (distant) {
		// Pale fracture faces catch the light above a darker, oxidised rind.
		float split = smoothstep(0.28, 0.89, UV.y + 0.35 * dirt);
		tint = mix(vec3(0.018, 0.022, 0.032), vec3(0.16, 0.26, 0.36), split);
		tint *= (0.32 + COLOR.g * 0.54) * (0.55 + dirt);
		rust *= 0.34;
		sheen *= 0.57;
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	grain *= grain;
#endif
	tint *= (0.45 + grain * 4.1) * (0.20 + UV.x * 0.8);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(tint) : tint;
	METALLIC = mix(0.29, 0.75, sheen) * (1.0 - rust);
	ROUGHNESS = distant ? 0.66 : clamp(0.61 + rust * 0.26 - sheen * 0.33 + 0.19 * (dirt - 0.5), 0.23, 0.96);
	AO = UV.x;
}
