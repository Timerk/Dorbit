shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, diffuse_lambert_wrap, specular_disabled;
// Particle draw pass: a lit, billowing smoke puff on a camera-facing quad. The sun and
// effect lights shade it through a rounded, noise-bumped normal, so each puff reads as
// a soft volume with a lit side and a shadowed side instead of a flat dark disc. A warped,
// noise-eroded mask hides the quad and thins into wisps with age, a depth fade softens it
// against hulls, and fresh smoke glows from the fire inside. The colour ramp carries heat
// in red and opacity in alpha.

uniform vec4 smoke_color : source_color = vec4(0.34, 0.335, 0.345, 1.0);
uniform vec4 shadow_color : source_color = vec4(0.05, 0.055, 0.07, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.42, 0.12, 1.0);
// Renderer tuning set on the shared material (CombatVfx.tune_material).
uniform float opacity_gain = 1.0;
uniform float albedo_gain = 1.0;
uniform float glow_gain = 1.0;
// Light scattered into the smoke from the fire, nebula and sky: without it, smoke seen
// against the sun is a black shape on black space and vanishes.
uniform float scatter = 0.5;
uniform vec4 scatter_color : source_color = vec4(0.62, 0.6, 0.62, 1.0);
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float soft_distance = 2.5;

varying float puff_seed;
varying float heat;
varying float age;
varying float opacity;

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
	heat = COLOR.r; // The colour ramp's red channel carries heat.
	opacity = COLOR.a;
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
	float round_mask = 1.0 - smoothstep(0.55, 0.98, length(p));
	vec2 offset = vec2(puff_seed * 17.0, puff_seed * 9.0);
	// Domain-warped billows: each puff is a lumpy, uneven cloud, not a disc. Kept to six
	// value-noise lookups: smoke quads are large and overlap, so fill rate rules.
	vec2 warp = vec2(noise2(p * 1.5 + offset), noise2(p * 1.5 + vec2(4.1, 7.7) + offset.yx)) - 0.5;
	float n = fbm(p * 2.2 + warp * 1.8 + offset + vec2(0.0, age * 0.8));
	float radius = length(p + warp * 0.6) + (n - 0.5) * 0.8;
	float body = (1.0 - smoothstep(0.0, 0.85, radius)) * round_mask;
	// Fine detail erodes the cloud into wisps that thin out as it ages.
	float detail = noise2(p * 4.6 + warp * 2.4 + offset * 1.7 + vec2(0.0, age * 1.5));
	body *= smoothstep(0.1 + age * 0.3, 0.5 + age * 0.3, detail * 0.75 + body * 0.65);
	// A rounded normal bumped by the billows: the sun lights one side of the puff.
	vec2 bump = p * 0.85 + warp * 1.6 + vec2(n - 0.5) * 0.9;
	NORMAL = normalize(vec3(bump.x, -bump.y, max(0.25, 1.0 - dot(p, p) * 0.6)));
	float density = clamp(body * opacity * (0.55 + n * 0.6) * opacity_gain, 0.0, 1.0);
	// Thick cores self-shadow; thin wisps let light through.
	vec3 albedo = mix(smoke_color.rgb, shadow_color.rgb, smoothstep(0.35, 1.0, n) * 0.45) * (0.75 + n * 0.5) * albedo_gain;
	ALBEDO = albedo;
	float core = clamp(heat, 0.0, 1.0) * (1.0 - smoothstep(0.0, 0.65, radius));
	EMISSION = glow_color.rgb * core * heat * (0.8 + n * 1.8) * glow_gain + albedo * scatter_color.rgb * scatter * (0.6 + 0.4 * (1.0 - n));
	ALPHA = density * soft_fade(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
}
