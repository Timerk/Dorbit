shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Molten hull spot left by a hit. It is pulled toward the camera so the hull does not
// clip it, then cools from white-hot through orange to a dull red ember.

instance uniform float heat = 1.0;
instance uniform float seed = 0.0;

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
	vec3 to_camera = INV_VIEW_MATRIX[3].xyz - center;
	center += normalize(to_camera) * min(0.6, length(to_camera) * 0.1);
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 world = center + (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float h = clamp(heat, 0.0, 1.0);
	float n = noise2(p * 4.0 + seed * 37.0) * 0.6 + noise2(p * 9.0 - seed * 11.0) * 0.4;
	float radius = length(p) + (n - 0.5) * 0.5;
	float spot = pow(max(0.0, 1.0 - radius), 2.0);
	float crack = smoothstep(0.55, 0.75, n) * spot;
	vec3 ember = vec3(0.55, 0.06, 0.01);
	vec3 orange = vec3(1.0, 0.42, 0.08);
	vec3 white = vec3(1.0, 0.88, 0.62);
	vec3 color = mix(ember, orange, smoothstep(0.15, 0.55, h));
	color = mix(color, white, smoothstep(0.7, 1.0, h));
	float glow = (spot * 0.8 + crack * 1.2) * (0.25 + h * 2.6) * smoothstep(0.0, 0.12, h);
	ALBEDO = color * glow;
	ALPHA = 1.0;
}
