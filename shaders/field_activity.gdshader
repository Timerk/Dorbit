shader_type spatial;

uniform int sector;
uniform int stage;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D plating : repeat_enable, filter_linear_mipmap_anisotropic;
varying float power;
varying vec2 face;
varying vec2 span;

void vertex() {
	// Project in local metres before applying the stroke. Painted panels
	// travel with the carriage, including its rotated return guides.
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	span = vec2(dot(size, abs(TANGENT)), dot(size, abs(BINORMAL))) * 0.5;
	face = vec2(dot(VERTEX * size, TANGENT), dot(VERTEX * size, BINORMAL));
	vec3 travel = INSTANCE_CUSTOM.xyz;
	float phase = INSTANCE_CUSTOM.w;
	float speed = stage == 1 ? 0.55 : 1.0;
	float t = TIME * speed;
	bool jammed = stage == 3;
	power = jammed ? 0.45 + 0.35 * sin(7.0 * t) : 1.0;
	if (sector == 0 || sector == 3) {
		float p = fract(t * 0.48 + phase);
		if (jammed) {
			p *= 0.23;
			power *= step(0.0, sin(21.0 * t + phase));
		}
		float envelope = smoothstep(0.0, 0.12, p) * (1.0 - smoothstep(0.68, 1.0, p));
		VERTEX *= envelope;
		VERTEX.x *= sector == 0 ? 0.38 + 2.3*p : 1.0 - 0.84*p;
		VERTEX += travel * p;
		power *= envelope;
	} else if (sector == 1) {
		float p = fract((jammed ? 0.0 : t * 0.15) + phase);
		VERTEX += travel * p;
	} else {
		float p = 0.5 - 0.5 * cos(TAU * ((jammed ? 0.0 : t * 0.14) + phase));
		if (phase > 1.5) {
			float seed = floor(phase);
			float age = fract(t * 2.6 + seed * 0.618);
			vec3 jet = vec3(34.0*sin(seed*9.0), 17.0*cos(seed*3.1), 23.0*sin(seed*5.0));
			jet.y -= 36.0*age;
			VERTEX = VERTEX * (1.0-age) + age * jet / vec3(2.5, 6.0, 2.5);
			power = 2.0 - age;
		}
		VERTEX += travel * p;
	}
}

void fragment() {
	vec3 tint = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	ALBEDO = tint * (COLOR.a < 0.9 ? 0.08 : 0.62);
	METALLIC = 0.35;
	ROUGHNESS = 0.5;
	if (COLOR.a >= 0.9 && (sector == 1 || sector == 2)) {
		vec2 edge = max(span - abs(face), vec2(0.0));
		float border = min(edge.x, edge.y);
		float frame = smoothstep(0.3, 0.85, border);
		float wear = texture(weather, face / 22.0).r;
		float plate = texture(plating, face / 10.0).r;
		ALBEDO = tint * clamp(wear + plate - 0.44, 0.16, 1.0) * mix(0.23, 1.0, frame);
		METALLIC = 0.54;
		ROUGHNESS = 0.76 - plate * 0.48;
		vec2 bevel = sign(face) * (1.0 - smoothstep(vec2(0.0), vec2(0.4), edge));
		NORMAL = normalize(NORMAL + (TANGENT * bevel.x + BINORMAL * bevel.y) * 0.7);
	} else if (COLOR.a < 0.9) {
		EMISSION = tint * power * (OUTPUT_IS_SRGB ? 0.85 : 1.7);
	}
}
