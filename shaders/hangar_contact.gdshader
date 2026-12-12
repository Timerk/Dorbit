shader_type spatial;
// Soft contact shadow (ambient occlusion) under the hero hull in the docked
// menus: a dense elliptical core under the hull with a wide, soft falloff, so
// the ship stays grounded even on the dark painted deck.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform float strength = 0.92;

void fragment() {
	float radius = length((UV - 0.5) * 2.0);
	float core = 1.0 - smoothstep(0.05, 0.6, radius);
	float spread = 1.0 - smoothstep(0.25, 1.0, radius);
	ALBEDO = vec3(0.0);
	ALPHA = strength * max(core, 0.5 * spread * spread);
}
