shader_type spatial;
// Opaque painted hardware and luminous inserts share one instanced draw.
varying vec4 finish;

void vertex() {
	vec3 paint = INSTANCE_CUSTOM.rgb;
	float energy = INSTANCE_CUSTOM.a;
	if (OUTPUT_IS_SRGB) {
		energy = pow(energy, 1.0 / 2.2);
	} else {
		paint = mix(paint / 12.92, pow((paint + 0.055) / 1.055, vec3(2.4)),
			step(vec3(0.04045), paint));
	}
	finish = vec4(paint, energy);
}

void fragment() {
	ALBEDO = finish.a > 0.0 ? vec3(0.0) : finish.rgb;
	METALLIC = 0.35;
	ROUGHNESS = 0.47;
	EMISSION = finish.rgb * finish.a;
}
