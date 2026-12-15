shader_type spatial;
// Hangar card only. The pool, deck seams and bay markings share one plane
// below the contact shadow and turn in perspective with the inspection camera.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

varying vec2 deck;

void vertex() {
	deck = VERTEX.xz;
}

void fragment() {
	float radius = length(deck);
	float pool = 1.0 - smoothstep(0.7, 4.9, radius);
	vec2 pixel = max(fwidth(deck), vec2(0.001));
	vec2 seam_distance = abs(fract(deck + 0.5) - 0.5) / pixel;
	float seam = 1.0 - smoothstep(0.0, 1.0, min(seam_distance.x, seam_distance.y));
	vec3 steel = vec3(0.43, 0.56, 0.71) * (1.0 - 0.42 * seam);

	// Thin amber circle with paired guide lights at the four compass points.
	float width = max(fwidth(radius), 0.001);
	float ring = 1.0 - smoothstep(0.0, width + 0.012, abs(radius - 2.85));
	float axis = min(abs(deck.x), abs(deck.y));
	float lights = (1.0 - smoothstep(0.07, 0.12, abs(axis - 0.27)))
		* (1.0 - smoothstep(0.025, 0.025 + width, abs(radius - 3.04)));
	float paint = max(0.55 * ring, lights);
	ALBEDO = mix(steel, vec3(1.0, 0.48, 0.12), paint);
	ALPHA = max(0.46 * pool * pool, 0.78 * paint);
}
