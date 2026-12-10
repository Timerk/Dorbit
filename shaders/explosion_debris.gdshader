shader_type spatial;
render_mode cull_back, shadows_disabled;
// Lit hull fragment: dark scorched metal whose torn edges glow and cool with the instance heat.

instance uniform float heat = 1.0;

void fragment() {
	float rim = pow(max(0.0, 1.0 - abs(dot(NORMAL, VIEW))), 2.0);
	float h = clamp(heat, 0.0, 1.0);
	ALBEDO = vec3(0.07, 0.065, 0.07);
	METALLIC = 0.7;
	ROUGHNESS = 0.5;
	vec3 hot = mix(vec3(1.0, 0.3, 0.05), vec3(1.0, 0.75, 0.4), h * h);
	EMISSION = hot * h * h * (0.25 + rim * 3.5) * 2.0;
}
