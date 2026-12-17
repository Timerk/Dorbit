shader_type sky;

// The reflection rig follows the cool inspection lights and warm rim.
// Narrow cores inside diffuse panels give glass a sharper line than paint.
float panel(float offset, float width) {
	float t = offset / width;
	return exp(-t * t) + 1.5 * exp(-12.0 * t * t);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float ceiling = smoothstep(0.1, 0.7, d.y);
	float strip_a = panel(d.x - .32, .14) * ceiling;
	float strip_b = panel(d.x + .42, .11) * ceiling;
	float rear = panel(d.z - .65, .13) * smoothstep(-.1, .6, d.y);
	float rail = panel(d.y - .04, .055) * abs(d.x);
	COLOR = vec3(.028, .04, .065) + vec3(.85, 1.0, 1.25) * strip_a
		+ vec3(.55, .75, 1.0) * strip_b + vec3(.62, .32, .12) * rear
		+ vec3(.24, .45, .68) * rail;
}
