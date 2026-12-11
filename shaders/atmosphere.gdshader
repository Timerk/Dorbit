shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.15, 0.48, 0.85, 1.0);
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
uniform float night_exposure = 1.0;
varying vec3 direction;

void vertex() {
	direction = normalize(VERTEX);
}

void fragment() {
	float facing = max(dot(normalize(NORMAL), normalize(VIEW)), 0.0);
	// Estimate the scattering column from ray altitude in the 1.032-radius shell.
	const float surface_radius = 1.0 / 1.032;
	float impact = sqrt(max(1.0 - facing * facing, 0.0));
	float altitude = clamp((impact - surface_radius) / (1.0 - surface_radius), 0.0, 1.0);
	float tangent = sqrt(1.0 - surface_radius * surface_radius);
	float thickness = exp(-altitude * 4.5 - max(facing - tangent, 0.0) * 21.0);
	thickness *= 1.0 - smoothstep(0.70, 1.0, altitude);
	float day = dot(normalize(direction), sun_direction);
	float forward = max(dot(-normalize(VIEW), mat3(VIEW_MATRIX) * sun_direction), 0.0);
	float twilight = exp(-abs(day + 0.045) * 10.0);
	vec3 haze = mix(tint.rgb, vec3(0.84, 0.89, 0.98), 0.24);
	ALBEDO = mix(haze, vec3(0.98, 0.40, 0.13), twilight * 0.53);
	ALPHA = thickness * (0.025 + 0.74 * smoothstep(-0.22, 0.41, day) + 0.27 * twilight
		+ pow(forward, 8.0) * 0.18 * smoothstep(-0.18, 0.15, day));
	ALPHA *= mix(night_exposure, 1.0, smoothstep(-0.14, 0.15, day));
}
