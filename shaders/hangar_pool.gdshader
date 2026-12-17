shader_type spatial;
// The lift top draws before the mirrored hull, occlusion and shadow catcher.
// Let the catcher apply the shadow once, over the illuminated markings too.
render_mode depth_draw_never, shadows_disabled, blend_mix;

varying vec2 deck;

void vertex() {
	deck = VERTEX.xz;
}

float band(float distance_to_line, float radius, float aa) {
	return 1.0 - smoothstep(radius - aa, radius + aa, abs(distance_to_line));
}

void fragment() {
	vec2 p = abs(deck);
	vec2 pixel = max(fwidth(deck) * 0.6, vec2(0.001));
	float aa = max(pixel.x, pixel.y);
	// Staggered replaceable panels with a polished edge, fastener sockets
	// and different grain directions across the two running channels.
	vec2 cell = (deck + vec2(0.475, 0.0)) / vec2(0.95, 1.32);
	cell.y += 0.5 * mod(floor(cell.x), 2.0);
	vec2 edge = (0.5 - abs(fract(cell) - 0.5)) * vec2(0.95, 1.32);
	float joint = min(edge.x, edge.y);
	float cut = band(joint, 0.009, aa);
	float bevel = band(joint - 0.022, 0.009, aa);
	float bolt = band(length(edge - vec2(0.068)), 0.017, aa);
	float tone = fract(dot(floor(cell), vec2(0.41, 0.73)));
	float guide = band(p.x - 1.42, 0.09, pixel.x);
	float track = band(p.x - 1.42, 0.022, pixel.x);
	float glint = band(p.x - 1.53, 0.012, pixel.x);
	float steel = (0.78 + 0.23 * tone + 0.32 * bevel) * (1.0 - 0.68 * max(cut, bolt));
	steel = steel * (1.0 - 0.77 * guide) + 0.47 * track + 0.44 * glint;

	// Clipped corners, interrupted lane paint and diagonal caution hatching.
	float rim = max(max(p.x - 2.38, p.y - 2.91), (p.x + p.y - 4.64) * 0.707);
	float stripe = band(rim, 0.027, aa) * smoothstep(0.32, 0.36, min(p.x, p.y));
	float diagonal = abs(fract((p.x + p.y) * 3.0) - 0.5);
	float hatch = band(p.x - 2.64, 0.12, pixel.x) * band(p.y - 1.54, 0.87, pixel.y)
		* band(diagonal, 0.21, 3.0 * aa);
	float paint = max(stripe, hatch * 0.73);
	float pool = 1.0 - smoothstep(0.8, 3.9, length(deck * vec2(1.0, 0.83)));
	vec3 plate = vec3(0.073, 0.115, 0.164) * steel * (0.36 + 0.64 * pool);
	vec3 color = mix(plate, vec3(0.62, 0.255, 0.04), paint);
	vec3 spill = vec3(0.034, 0.075, 0.12) * exp(-4.3 * abs(p.x - 2.84))
		+ vec3(0.13, 0.043, 0.008) * exp(-4.0 * abs(p.y - 3.32));
	// Recessed strips beside the travelling shoes, with a soft reflection
	// across the neighbouring brushed panel.
	float lamps = band(p.y - 1.94, 0.42, pixel.y);
	spill += vec3(0.24, 0.62, 0.89) * lamps * (track + 0.16 * exp(-9.0 * abs(p.x - 1.42)));
	ALBEDO = OUTPUT_IS_SRGB ? pow(color, vec3(1.0 / 2.2)) : color;
	EMISSION = OUTPUT_IS_SRGB ? pow(spill, vec3(1.0 / 2.2)) : spill;
	METALLIC = mix(0.58, 0.16, paint);
	ROUGHNESS = 0.48 + 0.13 * tone + 0.16 * cut - 0.21 * track;
	ALPHA = 1.0;
}
