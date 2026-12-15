shader_type spatial;
render_mode unshaded;

uniform bool online = false;
varying float pulse;

void vertex() {
	// A sweep around the reflector synchronizes with the feed and wing tips.
	float phase = atan(MODEL_MATRIX[1].y, MODEL_MATRIX[0].y) / TAU;
	pulse = pow(0.5 + 0.5 * cos(TAU * (TIME * 0.48 - phase)), 12.0);
}

void fragment() {
	ALBEDO = online ? vec3(0.05, 0.96, 0.64) * (1.7 + 5.0 * pulse) : vec3(0.52, 0.13, 0.015);
}
