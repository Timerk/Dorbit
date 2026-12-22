shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Camera-facing heat ring around the fireball: a thick, noise-eroded band of hot air
// that bends the scene and fades as it expands. It only adds light (the brightening
// side of the bent scene plus a faint warm haze), so it never darkens or tints the
// flash. On Forward+ the screen copy is taken before the transparent pass and holds
// no fire, so replacing pixels with it would cut a dark disc out of the explosion.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
instance uniform float progress = 0.0;
instance uniform float strength = 1.0;
instance uniform float seed = 0.0;
uniform vec4 rim_color : source_color = vec4(1.0, 0.78, 0.55, 1.0);
uniform float rim_gain = 1.0; // Renderer tuning set on the shared material.

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float noise2(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0)), f.x), f.y);
}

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
	float front = mix(0.22, 0.90, 1.0 - (1.0 - t) * (1.0 - t));
	// Skip both screen reads outside the moving shell.
	if (radius > front + 0.21 || radius < front - 0.36) {
		discard;
	}
	// Polar noise erodes the band into uneven, broken arcs of hot air.
	vec2 normal = radius > 0.001 ? p / radius : vec2(0.0);
	// Sampled around a circle, so the pattern closes without a seam.
	vec2 polar = normal * 1.3 + vec2(seed * 13.0, radius * 3.0 - t * 1.5);
	float n = noise2(polar) * 0.6 + noise2(polar * 2.3 + 7.1) * 0.4;
	float thickness = 0.055 * (0.5 + 1.0 * n);
	float gap = (radius - front + (n - 0.5) * 0.06) / thickness;
	float band = exp(-gap * gap * 1.6) * smoothstep(0.32, 0.72, n);
	// Narrow compressed edge followed by diffuse, cooler vented gas.
	float crest = exp(-gap * gap * 8.0) * smoothstep(0.3, 0.75, n);
	float wake = exp(-pow(abs(gap + 1.05), 2.0) * 1.35) * smoothstep(0.32, 0.78, n);
	float fade = pow(1.0 - t, 1.6) * strength * (1.0 - smoothstep(0.9, 1.0, radius));
	vec2 bend = normal * band * min(fade * 3.0, 1.0) * 0.014 * vec2(1.0, -1.0);
	vec3 straight = texture(screen_texture, SCREEN_UV).rgb;
	vec3 bent = texture(screen_texture, SCREEN_UV - bend).rgb;
	vec3 refraction = max(bent - straight, vec3(0.0)) * 1.5;
	vec3 vapor = mix(rim_color.rgb, vec3(0.55, 0.68, 0.80), smoothstep(0.0, 0.35, t));
	ALBEDO = refraction + vapor * (band * 0.05 + crest * 0.42 + wake * 0.035) * fade * rim_gain;
}
