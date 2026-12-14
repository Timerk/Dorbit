shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// The quad only bounds the work. Test the visible opaque surface against a
// small sphere around the estimated contact, including when the quad is buried.
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
varying vec3 center_view;
varying float radius;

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
	center_view = MODELVIEW_MATRIX[3].xyz;
	radius = length(MODELVIEW_MATRIX[0].xyz) * 0.5;
	POSITION = PROJECTION_MATRIX * vec4(center_view + vec3(VERTEX.xy * (2.0 * radius), 0.0), 1.0);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 surface = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 offset = (surface.xyz / surface.w - center_view) / radius;
	float distance_sq = dot(offset, offset);
	if (depth <= 0.0 || distance_sq >= 1.0) {
		discard;
	}

	// Keep the grain fixed in ship space while the camera orbits.
	vec3 local = (mat3(INV_VIEW_MATRIX) * offset) * mat3(MODEL_MATRIX) / (2.0 * radius);
	vec2 p = local.xy + local.z * vec2(0.6, -0.8);
	float n = noise2(p * 5.0 + seed * 37.0);
	float spot = 1.0 - smoothstep(0.0, 0.85, distance_sq + (n - 0.5) * 0.25);
	float h = clamp(heat, 0.0, 1.0);
	vec3 ember = mix(vec3(0.38, 0.035, 0.008), vec3(1.0, 0.29, 0.045), h * h);
	ALBEDO = ember * spot * (0.25 + 0.65 * smoothstep(0.42, 0.72, n)) * h;
	ALPHA = 1.0;
}
