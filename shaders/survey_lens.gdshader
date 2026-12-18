shader_type spatial;
render_mode unshaded;

// The light wraps around the visible horizon from every approach direction.
void fragment() {
	float angle = atan(NORMAL.y, NORMAL.x);
	float radius = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float flow = 0.5 + 0.5 * sin(angle * 7.0 - TIME + 2.0 * sin(angle * 3.0 + TIME));
	float arc = abs(radius - 0.35 - flow * 0.045);
	vec3 halo = mix(vec3(0.27, 0.07, 0.95), vec3(0.12, 0.83, 1.0), flow);
	ALBEDO = halo * (0.008 + 0.72 * exp(-arc * 12.0) + 0.5 * exp(-radius * 10.0))
		+ vec3(1.0, 0.93, 0.78) * exp(-arc * 60.0) * (OUTPUT_IS_SRGB ? 1.0 : 4.0);
}
