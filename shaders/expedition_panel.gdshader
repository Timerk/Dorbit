shader_type spatial;

// One batch per profile. Instance alpha distinguishes armour from powered strips.
uniform sampler2D panels : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float fault = 0.0;
varying vec2 plate_uv;
varying float phase;

void vertex() {
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 p = VERTEX * scale;
	vec3 n = abs(NORMAL);
	plate_uv = (n.y > max(n.x,n.z) ? p.xz : (n.x > n.z ? p.zy : p.xy)) / 54.0;
	phase = dot(MODEL_MATRIX[3].xyz, vec3(0.018,0.023,0.011));
	// All instances have orthogonal axes but may have very different aspect ratios.
	NORMAL = normalize(NORMAL / (scale * scale));
}

void fragment() {
	vec3 tint = COLOR.rgb;
	if (!OUTPUT_IS_SRGB) {
		tint = pow(tint, vec3(2.2));
	}
	float grain = texture(panels, plate_uv).r;
	if (OUTPUT_IS_SRGB) {
		grain *= grain;
	}
	ALBEDO = tint * (0.50 + grain * 1.65);
	METALLIC = 0.38;
	ROUGHNESS = 0.68 - grain * 0.38;
	if (COLOR.a < 0.9) {
		float beat = 0.86 + 0.14 * sin(phase + TIME * 2.4);
		float outage = smoothstep(-0.2,0.3,sin(TIME * 4.0 + phase) + sin(TIME * 8.3));
		EMISSION = tint * beat * mix(1.0, 0.07 + outage, fault) * (OUTPUT_IS_SRGB ? 1.15 : 4.2);
	}
}
