shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Camera-facing pressure wave: a thin, uneven ring whose bright leading edge fades as it
// expands. It only ever adds light: the refraction is the brightening side of the scene
// bent at the ring, so the wave never darkens or tints the flash inside it. That matters
// on Forward+, where the screen copy is taken before the transparent pass and holds no
// fire or flash; replacing pixels with it would cut a dark disc out of the explosion.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
instance uniform float progress = 0.0;
instance uniform float strength = 1.0;
instance uniform float seed = 0.0;
uniform vec4 rim_color : source_color = vec4(1.0, 0.92, 0.8, 1.0);
uniform float rim_gain = 1.0; // Renderer tuning set on the shared material.

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = center + (right * VERTEX.x + up * VERTEX.y) * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float t = clamp(progress, 0.0, 1.0);
	float front = mix(0.25, 0.95, 1.0 - (1.0 - t) * (1.0 - t));
	// Uneven thickness and brightness around the ring so it never reads as a perfect decal.
	float angle = atan(p.y, p.x);
	float n = sin(angle * 5.0 + seed * 6.28) * sin(angle * 3.0 - seed * 11.0 + t * 2.0) + 0.45 * sin(angle * 13.0 + seed * 23.0);
	float uneven = mix(0.12, 1.0, smoothstep(-0.7, 0.9, n));
	float thickness = 0.018 * (0.6 + 0.8 * uneven);
	float gap = (radius - front) / thickness;
	// Sharp leading edge outside the front, a short fading wake inside it.
	float band = gap > 0.0 ? exp(-gap * gap * 3.0) : exp(-gap * gap * 0.35);
	float fade = (1.0 - t) * (1.0 - t) * strength * step(radius, 1.0);
	vec2 normal = radius > 0.001 ? p / radius : vec2(0.0);
	vec2 bend = normal * band * fade * 0.01 * vec2(1.0, -1.0);
	vec3 straight = texture(screen_texture, SCREEN_UV).rgb;
	vec3 bent = texture(screen_texture, SCREEN_UV - bend).rgb;
	vec3 refraction = max(bent - straight, vec3(0.0)) * 1.5;
	float edge = exp(-gap * gap * 2.5) * uneven * fade;
	ALBEDO = refraction + rim_color.rgb * edge * 0.55 * rim_gain;
}
