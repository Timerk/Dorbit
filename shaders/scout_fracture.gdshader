shader_type spatial;
render_mode cull_disabled, shadows_disabled;

// Two instances share the Scout atlas. Cut in the original hull coordinates,
// so both jagged edges agree even after the halves have rolled apart.
uniform sampler2D armor : source_color, filter_linear_mipmap;
instance uniform vec3 cut_axis = vec3(1.0, 0.0, 0.0);
instance uniform float side = 1.0;
instance uniform float progress = 0.0;
varying vec3 hull;

void vertex() {
	hull = VERTEX;
}

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	float seam = dot(hull, cut_axis) + 0.20 * sin(hull.z * 5.2 + hull.y * 3.3)
		+ 0.06 * sin(hull.x * 17.0 + hull.z * 13.0);
	float cut = side * seam - 0.07 - 0.27 * t;
	if (cut < 0.0) {
		discard;
	}
	vec3 paint = texture(armor, UV).rgb;
	float heat = (1.0 - smoothstep(0.0, 0.58, cut)) * (1.0 - t);
	float crack = 1.0 - smoothstep(0.0, 0.07, abs(cut - 0.42 - 0.15 * sin(11.0 * hull.y)));
	ALBEDO = paint * (1.0 - t * 0.85);
	METALLIC = 0.68;
	ROUGHNESS = 0.79;
	SPECULAR = 0.12;
	EMISSION = paint * (0.28 + 0.48 * (1.0 - t)) + vec3(0.12, 0.055, 0.02) * (1.0 - t)
		+ vec3(4.8, 0.36 + 1.6 * heat, 0.055) * (heat + crack * 0.66 * (1.0 - t));
}
