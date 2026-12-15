shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

uniform vec4 ion : source_color;
uniform float port_spacing;
uniform float heat;

void fragment() {
	vec2 p = (UV - 0.5) * vec2(8.0, 10.0);
	float across = abs(p.x) - port_spacing;
	// Specular streaks break across the brushing, inside a softer pool.
	// Use station coordinates so the grain stays still as the ship passes.
	float row = floor((MODEL_MATRIX[3].z + p.y) * 46.0);
	float brush = 0.62 + 0.38 * fract(sin(row * 2.71) * 1084.5);
	float pool = exp(-1.3 * across * across - 0.26 * p.y * p.y);
	float line = exp(-18.0 * across * across - 0.44 * p.y * p.y) * brush;
	ALBEDO = ion.rgb * pool * 0.42 + mix(ion.rgb, vec3(1.0), 0.48) * line * 1.65;
	ALPHA = heat * (OUTPUT_IS_SRGB ? 0.58 : 1.0);
}
