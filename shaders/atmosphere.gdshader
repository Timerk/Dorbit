shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.15, 0.48, 0.85, 1.0);
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
varying vec3 direction;

void vertex() {
	direction = normalize(VERTEX);
}

void fragment() {
	float facing = max(dot(normalize(NORMAL), normalize(VIEW)), 0.0);
	// Normalize to the tangent at the planet surface inside this 1.026-radius shell.
	float tangent = clamp(facing / 0.224, 0.0, 1.0);
	float thickness = mix(pow(tangent, 1.8), exp(-(facing - 0.224) * 11.0), step(0.224, facing));
	float day = dot(normalize(direction), sun_direction);
	float forward = max(dot(-normalize(VIEW), mat3(VIEW_MATRIX) * sun_direction), 0.0);
	float twilight = exp(-abs(day) * 8.0);
	ALBEDO = mix(tint.rgb, vec3(0.72, 0.30, 0.12), twilight * 0.34);
	ALPHA = thickness * (0.015 + 0.56 * smoothstep(-0.23, 0.68, day) + 0.18 * twilight
		+ pow(forward, 8.0) * 0.19 * smoothstep(-0.18, 0.15, day));
}
