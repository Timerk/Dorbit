shader_type spatial;

uniform int sector;
uniform int stage;
varying float power;

void vertex() {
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
	ALBEDO = tint;
	METALLIC = 0.35;
	ROUGHNESS = 0.5;
	if (COLOR.a < 0.9) {
		EMISSION = tint * power * (OUTPUT_IS_SRGB ? 1.3 : 5.0);
	}
}
