shader_type canvas_item;
render_mode blend_mix, unshaded;
// Flight HUD instrument plate, drawn as one unit quad scaled over a panel rect grown
// by MARGIN UI units for the outer glow and backdrop dim. Geometry is measured in
// UI units, so it matches HudPlates under any canvas_items stretch; only the
// anti-aliasing, scanlines and grain use screen pixels. HudPlates encodes
// the accent hue in COLOR.rgb, its glow strength in the brightest channel
// (x2) and the plate opacity in COLOR.a. Works in the Compatibility renderer.

const float MARGIN = 14.0;
const float CUT = 10.0;
// Corner tick length and accent spine width, in UI units.
const float TICK = 11.0;
const float SPINE = 3.0;

// The plate rect in UI units: the unit quad is scaled by its item transform.
varying vec2 ui_size;

void vertex() {
	ui_size = vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy));
}

float plate_distance(vec2 p, vec2 half_size, float cut) {
	vec2 q = abs(p) - half_size;
	float box = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	float limit = half_size.x + half_size.y - cut;
	// Chamfer the top-left and bottom-right corners, like the menu cards.
	float top_left = (-p.x - p.y - limit) * 0.70710678;
	float bottom_right = (p.x + p.y - limit) * 0.70710678;
	return max(box, max(top_left, bottom_right));
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 pixels = 1.0 / max(fwidth(UV), vec2(0.00001));
	vec2 screen = UV * pixels;
	// UI units per screen pixel, for crisp edges at any stretch.
	float px = max(ui_size.x, 1.0) / pixels.x;
	vec2 pos = UV * ui_size;
	vec2 half_size = max(ui_size * 0.5 - MARGIN, vec2(1.0));
	float cut = min(CUT, min(half_size.x, half_size.y) * 0.6);
	float d = plate_distance(pos - ui_size * 0.5, half_size, cut);
	float line = max(1.0, px);
	float strength = max(max(COLOR.r, COLOR.g), COLOR.b);
	vec3 accent = COLOR.rgb / max(strength, 0.001);
	float glow = strength * 2.0;
	float opacity = COLOR.a;
	vec2 inner = pos - vec2(MARGIN);
	vec2 extent = half_size * 2.0;

	// Instrument bezel: deep graphite glass, a faint top sheen and very fine scanlines.
	vec3 top = vec3(0.058, 0.082, 0.098);
	vec3 bottom = vec3(0.026, 0.038, 0.048);
	vec3 fill = mix(top, bottom, clamp(inner.y / max(extent.y, 1.0), 0.0, 1.0));
	fill += vec3(0.006, 0.009, 0.012) * step(2.0, mod(floor(screen.y), 3.0));
	fill += (hash(floor(screen)) - 0.5) * 0.014;
	// Accent light breathing in from the state spine, stronger while flashing.
	fill += accent * exp(-max(inner.x, 0.0) / 18.0) * 0.05 * glow;
	fill += vec3(0.6, 0.75, 0.85) * exp(-max(inner.y, 0.0) / (1.5 * line)) * 0.06;

	// A quiet hairline rim; bright corner ticks frame the instrument like a bezel.
	vec2 q = abs(pos - ui_size * 0.5) - (half_size - vec2(TICK));
	float near_corner = step(0.0, q.x) * step(0.0, q.y);
	vec3 rim_color = mix(vec3(0.17, 0.215, 0.24), vec3(0.42, 0.50, 0.55), near_corner);
	rim_color = mix(rim_color, accent, clamp(max(glow - 0.5, 0.0) * 0.6, 0.0, 1.0));
	float rim_strength = mix(0.55, 1.0, near_corner);
	float rim = 1.0 - smoothstep(0.0, 1.2 * line, abs(d + 0.6 * line));

	// The state spine: a solid accent bar inside the left edge, below the chamfer.
	float spine = step(0.0, inner.x) * (1.0 - smoothstep(SPINE - 0.5 * px, SPINE + 0.5 * px, inner.x))
		* step(cut + 3.0, inner.y) * step(inner.y, extent.y - 3.0);
	float spine_alpha = clamp(0.55 + 0.45 * glow, 0.0, 1.0);

	float inside = 1.0 - smoothstep(-0.5 * px, 0.5 * px, d);
	vec3 color = mix(fill, rim_color, rim * rim_strength);
	color = mix(color, accent * (0.9 + 0.25 * max(glow - 0.5, 0.0)), spine * spine_alpha);
	float alpha = inside * 0.82 + rim * rim_strength * 0.9 + spine * spine_alpha;
	float corner = exp(-length(inner) / 46.0);

	// Outside: a gentle backdrop dim plus the accent glow.
	float outside = max(d, 0.0);
	float shade = 0.36 * exp(-outside / 7.0) * (1.0 - inside);
	// Quiet at rest; hits, warnings and new notices light the surround.
	float halo = (0.03 + 0.34 * max(glow - 0.5, 0.0)) * glow * exp(-outside / 3.5) * (1.0 - inside) * mix(0.5 + 0.5 * corner, 1.0, clamp(glow - 0.5, 0.0, 1.0));
	float outer = shade + halo;
	vec3 outer_color = accent * (halo / max(outer, 0.0001));
	color = mix(outer_color, color, clamp(alpha, 0.0, 1.0));
	alpha = clamp(alpha, 0.0, 1.0) + outer * (1.0 - clamp(alpha, 0.0, 1.0));
	COLOR = vec4(color, clamp(alpha, 0.0, 1.0) * opacity);
}
