shader_type spatial;
// A soft pool of light on the deck under the hero hull, for previews that sit
// on a plain graphite card (the Hangar page) rather than the painted hangar.
// The contact shadow draws over it, so the hull reads as standing in light.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform vec3 glow : source_color = vec3(0.66, 0.76, 0.9);
uniform float strength = 0.62;

void fragment() {
	float radius = length((UV - 0.5) * 2.0);
	float falloff = 1.0 - smoothstep(0.0, 1.0, radius);
	ALBEDO = glow;
	ALPHA = strength * falloff * mix(falloff, 1.0, 0.35);
}
