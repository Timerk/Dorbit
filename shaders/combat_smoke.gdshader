shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Particle draw pass: billboard smoke puff with rolling noise. Colour ramp alpha fades it.
// A faint warm underglow keeps fresh smoke from looking like a flat cutout.

uniform vec4 smoke_color : source_color = vec4(0.13, 0.12, 0.12, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.42, 0.12, 1.0);
// Renderer tuning set on the shared material: Compatibility's per-material tonemap
// crushes thin dark smoke, so it gets more opacity and a lighter albedo there.
uniform float opacity_gain = 1.0;
uniform float albedo_gain = 1.0;

varying float puff_seed;
varying float life;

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
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float n = fbm(p * 2.2 + vec2(puff_seed * 17.0, puff_seed * 9.0));
	float radius = length(p) + (n - 0.5) * 0.7;
	float body = 1.0 - smoothstep(0.35, 0.95, radius);
	float shade = 0.55 + n * 0.9;
	float heat = clamp(life, 0.0, 1.0);
	vec3 color = smoke_color.rgb * shade * albedo_gain;
	color = mix(color, glow_color.rgb * (1.4 + n * 1.6), heat * (1.0 - smoothstep(0.1, 0.75, radius)));
	ALBEDO = color;
	ALPHA = clamp(body * COLOR.a * (0.55 + n * 0.6) * opacity_gain, 0.0, 1.0);
}
