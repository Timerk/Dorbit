shader_type spatial;
// The hero hull's faint floor reflection in the docked menus. A mirrored copy
// of the hull draws with this material: a soft, cool sheen that is strongest
// where the hull meets the floor and fades with depth below it, so the ship
// reads as standing over polished deck plating in the painted backdrop.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform vec3 tint : source_color = vec3(0.34, 0.44, 0.58);
uniform float strength = 0.09;
uniform float floor_height = -1.0;
uniform float fade_depth = 1.1;

varying float height;

void vertex() {
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	float facing = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float depth = clamp((floor_height - height) / fade_depth, 0.0, 1.0);
	ALBEDO = tint * (0.45 + 0.55 * facing);
	ALPHA = strength * (1.0 - depth) * (1.0 - depth);
}
