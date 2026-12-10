shader_type canvas_item;
render_mode blend_mix;
// Docked-console card glass. Applied as the material of a card panel, it
// finishes the panel's own chamfered StyleBox (children keep their default
// material): fine scanlines that drift slowly, a faint animated grain and a
// sheen that crosses the card every few seconds. It borrows the scanline,
// grain and sheen values of the flight HUD's glass plates (hud_panel.gdshader)
// so menus and HUD read as one material. motion = 0 freezes it (Reduce motion).

uniform float motion : hint_range(0.0, 1.0) = 1.0;

varying vec2 local;

void vertex() {
	local = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 color = COLOR;
	float t = TIME * motion;
	vec2 pixel = floor(local);
	// Scanlines every third pixel row, drifting down about six rows a second.
	color.rgb += vec3(0.010, 0.014, 0.018) * step(2.0, mod(pixel.y - floor(t * 6.0), 3.0));
	// Grain that changes a dozen times a second.
	color.rgb += (hash(pixel + floor(t * 12.0) * vec2(7.0, 13.0)) - 0.5) * 0.016;
	// A soft diagonal sheen sweeping across every nine seconds or so.
	float band = fract((local.x + local.y * 0.6) / 1600.0 - t * 0.11);
	color.rgb += vec3(0.55, 0.70, 0.82) * 0.03 * smoothstep(0.0, 0.05, band) * (1.0 - smoothstep(0.05, 0.16, band));
	COLOR = color;
}
