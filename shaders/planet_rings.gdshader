shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.72, 0.61, 0.49, 1.0);
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
varying vec3 radial_world;

void vertex() {
	radial_world = mat3(MODEL_MATRIX) * VERTEX;
}

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	if (radius < 0.68 || radius > 0.99) {
		discard;
	}
	float bands = 0.46 + sin(radius * 131.0) * 0.18 + sin(radius * 207.0 + 1.1) * 0.10;
	bands *= 1.0 - 0.90 * (1.0 - smoothstep(0.005, 0.024, abs(radius - 0.81)));
	float edges = smoothstep(0.68, 0.74, radius) * (1.0 - smoothstep(0.94, 0.99, radius));
	vec3 radial = normalize(radial_world) * radius;
	float along_ray = dot(radial, sun_direction);
	float separation = length(radial - sun_direction * along_ray);
	float shade = mix(1.0, smoothstep(0.60, 0.65, separation), step(along_ray, 0.0));
	ALBEDO = tint.rgb * mix(0.48, 1.30, bands) * mix(0.09, 1.0, shade);
	ALPHA = edges * bands * 0.77;
}
