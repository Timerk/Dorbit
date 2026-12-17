shader_type spatial;
// Soft contact shadow (ambient occlusion) under the hero hull in the docked
// menus: a dense elliptical core under the hull with a wide, soft falloff, so
// the ship stays grounded even on the dark painted deck.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform float strength = 0.92;
// Local XZ of the forward and aft shoes. Overview has no lift.
uniform vec4 saddles = vec4(0.0);
varying vec2 deck;

void vertex() {
	deck = VERTEX.xz;
}

float shoe_distance(vec2 point) {
	// Half extents of the service berth's 46 x 72 cm foot.
	return length(max(abs(point) - vec2(.23, .36), vec2(0.0)));
}

void fragment() {
	float radius = length((UV - 0.5) * 2.0);
	float core = 1.0 - smoothstep(0.05, 0.6, radius);
	float spread = 1.0 - smoothstep(0.25, 1.0, radius);
	ALBEDO = vec3(0.0);
	ALPHA = strength * max(core, 0.5 * spread * spread);
	if (saddles.x > 0.0) {
		vec2 p = vec2(abs(deck.x), deck.y);
		float gap = min(shoe_distance(p - saddles.xy), shoe_distance(p - saddles.zw));
		ALPHA = max(ALPHA, 0.84 * exp(-gap * 10.0));
	}
}
