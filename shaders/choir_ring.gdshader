shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
#include "res://shaders/pulsar.gdshaderinc"
// Powdered ice between the shards of the ring. It glows where a beam has just
// passed and fades until the opposite pole comes round.

uniform float inner = 0.30;
uniform vec4 ice : source_color = vec4(0.30, 0.86, 0.86, 1.0);
uniform vec4 deep : source_color = vec4(0.10, 0.22, 0.46, 1.0);
varying vec3 world_place;

void vertex() {
	world_place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0 || r < inner * 0.8) {
		discard;
	}
	float span = (r - inner) / (1.0 - inner);
	vec2 d = p / r;
	float warp = celestial_noise(vec3(d * 2.5, r * 4.0)) - 0.5;
	float lanes = celestial_noise(vec3(r * 15.0 + warp * 1.7, 1.0, 4.0)) * 0.52
		+ celestial_noise(vec3(d * 1.6, r * 61.0 + warp * 2.6)) * 0.30
		+ celestial_noise(vec3(d * 3.1, r * 190.0 + warp * 4.0)) * 0.18;
	// Orbital shear draws loose clumps out into short arcs.
	float shear = 3.4 / (r * sqrt(r));
	mat2 wind = mat2(vec2(cos(shear), sin(shear)), vec2(-sin(shear), cos(shear)));
	vec2 w = wind * p;
	float clumps = celestial_noise(vec3(w * 7.0, 2.0)) * 0.42 + celestial_noise(vec3(w * 23.0, 5.0)) * 0.33
		+ celestial_noise(vec3(p * 95.0, 8.0)) * 0.25;
	// Two cleared orbits split the ring into bands.
	float gaps = 1.0 - 0.94 * celestial_bell((span - 0.36) / 0.030) - 0.88 * celestial_bell((span - 0.72) / 0.018);
	float body = smoothstep(0.0, 0.05, span) * (1.0 - smoothstep(0.62, 1.0, span + (clumps - 0.5) * 0.30));
	float dust = body * gaps * mix(0.22, 1.0, smoothstep(0.24, 0.70, lanes)) * smoothstep(0.18, 0.72, clumps) * 1.25;
	float glow = pulsar_afterglow(normalize(world_place - star));
	float near = 0.30 / (r * r + 0.10);
	vec3 light = deep.rgb * near * 0.62 + ice.rgb * (0.10 * near + glow * (0.85 + 1.25 * near));
	light += vec3(0.75, 1.0, 1.0) * glow * glow * 0.85 * near;
	// A shallow ray crosses more powder.
	float slant = clamp(0.32 / max(abs(dot(NORMAL, VIEW)), 0.08), 0.6, 1.7);
	ALPHA = clamp(dust * slant * 0.50, 0.0, 0.9);
	ALBEDO = light * dust * slant;
}
