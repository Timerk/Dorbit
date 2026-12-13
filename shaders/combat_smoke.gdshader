shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;
// Particle draw pass: billboard smoke puff with rolling noise. Colour ramp alpha fades it.
// A warped, noise-eroded mask hides the quad and thins into wisps with age, a depth
// fade softens it against hulls, and fresh smoke carries a faint ember glow in its core.

uniform vec4 smoke_color : source_color = vec4(0.2, 0.19, 0.19, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.42, 0.12, 1.0);
// Renderer tuning set on the shared material: Compatibility's per-material tonemap
// crushes thin dark smoke, so it gets more opacity and a lighter albedo there.
uniform float opacity_gain = 1.0;
uniform float albedo_gain = 1.0;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float soft_distance = 2.0;

varying float puff_seed;
varying float life;
varying float age;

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
float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.55;
	for (int octave = 0; octave < 3; octave++) {
		total += noise2(p) * amplitude;
		p = p * 2.07 + vec2(11.3, 5.9);
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	float angle = INSTANCE_CUSTOM.x;
	mat4 world = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	world = world * mat4(vec4(cos(angle), -sin(angle), 0.0, 0.0), vec4(sin(angle), cos(angle), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	float scale = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * world * mat4(vec4(scale, 0.0, 0.0, 0.0), vec4(0.0, scale, 0.0, 0.0), vec4(0.0, 0.0, scale, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	puff_seed = fract(float(INSTANCE_ID) * 0.6180339);
	life = COLOR.r; // The colour ramp's red channel carries heat.
	age = INSTANCE_CUSTOM.y; // Lifetime fraction from the particle process material.
}

float soft_fade(vec2 screen_uv, vec3 vertex, mat4 inv_projection) {
	float depth = texture(depth_texture, screen_uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, depth);
#endif
	vec4 view = inv_projection * vec4(ndc, 1.0);
	return clamp((-view.z / view.w + vertex.z) / soft_distance, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float round_mask = 1.0 - smoothstep(0.6, 0.98, length(p));
	vec2 offset = vec2(puff_seed * 17.0, puff_seed * 9.0);
	// Domain-warped billows: each puff is a lumpy, uneven cloud, not a disc.
	// Kept to six value-noise lookups: smoke quads are large and overlap, so fill rate rules.
	vec2 warp = vec2(noise2(p * 1.5 + offset), noise2(p * 1.5 + vec2(4.1, 7.7) + offset.yx)) - 0.5;
	float n = fbm(p * 2.2 + warp * 1.8 + offset);
	float radius = length(p + warp * 0.6) + (n - 0.5) * 0.9;
	float body = (1.0 - smoothstep(0.1, 0.85, radius)) * round_mask;
	// Fine detail erodes the cloud into wisps that thin out as it ages.
	float detail = noise2(p * 4.6 + warp * 2.4 + offset * 1.7 + vec2(0.0, age * 1.5));
	body *= smoothstep(0.15 + age * 0.3, 0.6 + age * 0.25, detail * 0.8 + body * 0.6);
	float shade = 0.55 + n * 0.9;
	float heat = clamp(life, 0.0, 1.0);
	float core = heat * (1.0 - smoothstep(0.05, 0.6, radius));
	vec3 smoke = smoke_color.rgb * shade * albedo_gain;
	vec3 ember = glow_color.rgb * (1.4 + n * 1.6);
	float alpha = clamp(body * COLOR.a * (0.35 + n * 0.55) * opacity_gain, 0.0, 1.0) * soft_fade(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
	// Premultiplied: soot occludes, the ember core adds light.
	ALBEDO = smoke * alpha * (1.0 - core) + ember * core * alpha;
	ALPHA = alpha * (1.0 - core * 0.6);
}
