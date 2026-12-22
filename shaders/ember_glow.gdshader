shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Heat haze around the exposed core, softened where the crust passes through it.

uniform vec4 tint : source_color = vec4(1.0, 0.30, 0.06, 1.0);
uniform float energy = 1.0;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 world = MODEL_MATRIX[3].xyz
		+ (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float fade = 1.0 - smoothstep(0.45, 1.0, r);
	ALBEDO = tint.rgb * (exp(-r * 3.4) * 0.55 + exp(-r * r * 26.0) * 0.55) * fade * energy;
}
