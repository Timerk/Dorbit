shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
// Plasma held at the siphon's focus: a white core, ragged filaments and a halo.

uniform vec4 charge : source_color = vec4(0.62, 0.20, 1.0, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.72, 0.92, 1.0);
global uniform float sky_clock;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 world = MODEL_MATRIX[3].xyz
		+ (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec2 spoke = p / max(r, 0.001);
	float rays = celestial_noise(vec3(spoke * 3.4, sky_clock * 0.35 - r * 2.0));
	float arcs = celestial_noise(vec3(spoke * 7.0 + 5.0, sky_clock * 0.8 - r * 5.0));
	float core = exp(-r * r * 260.0);
	float corona = exp(-r * 8.5) * (0.35 + 1.1 * rays * rays);
	float threads = exp(-r * 4.2) * smoothstep(0.60, 0.92, arcs) * 0.55;
	float fade = 1.0 - smoothstep(0.62, 1.0, r);
	ALBEDO = (hot.rgb * core * 7.0 + mix(charge.rgb, hot.rgb, corona) * corona * 1.5 + charge.rgb * threads) * fade;
}
