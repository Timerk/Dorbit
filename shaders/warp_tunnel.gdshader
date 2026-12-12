shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// Gate transit tunnel on an open cylinder around the camera: +Y points ahead.
// Streaks rush past and decelerate as the ship drops out of the jump.

uniform vec4 inner_color : source_color = vec4(0.55, 0.85, 1.0, 1.0);
uniform vec4 outer_color : source_color = vec4(0.45, 0.3, 1.0, 1.0);
instance uniform float progress = 0.0;

float hash(float x) {
	return fract(sin(x * 127.1) * 43758.5453);
}

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	float lanes = 90.0;
	float lane = floor(UV.x * lanes);
	float local = fract(UV.x * lanes) - 0.5;
	float rand = hash(lane);
	// Streak travel slows from warp speed to a stop.
	float travel = (t - t * t * 0.5) * 9.0 * (0.7 + rand * 0.6) + rand * 7.0;
	float along = fract(UV.y * (1.5 + rand * 2.0) - travel);
	float streak = smoothstep(0.0, 0.08, along) * (1.0 - smoothstep(0.1, 0.45 + rand * 0.4, along));
	float thin = exp(-local * local * 60.0);
	float lit = step(0.45, hash(lane + 31.0));
	float depth_fade = smoothstep(0.0, 0.25, UV.y) * (1.0 - smoothstep(0.55, 1.0, UV.y));
	float intensity = pow(1.0 - t, 1.5);
	vec3 color = mix(inner_color.rgb, outer_color.rgb, rand);
	ALBEDO = color * streak * thin * lit * depth_fade * intensity * 2.4;
	ALPHA = 1.0;
}
