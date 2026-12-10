shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// Camera-facing expanding ring that bends the scene behind it like a pressure wave.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
instance uniform float progress = 0.0;
instance uniform float strength = 1.0;
uniform vec4 rim_color : source_color = vec4(1.0, 0.9, 0.75, 1.0);

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = center + (right * VERTEX.x + up * VERTEX.y) * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float t = clamp(progress, 0.0, 1.0);
	float front = mix(0.15, 0.92, sqrt(t));
	float band = exp(-pow((radius - front) * 11.0, 2.0));
	float fade = (1.0 - t) * strength;
	vec2 bend = (radius > 0.001 ? p / radius : vec2(0.0)) * band * fade * 0.035;
	bend.y = -bend.y;
	vec3 scene = textureLod(screen_texture, SCREEN_UV - bend, 0.0).rgb;
	float rim = exp(-pow((radius - front) * 34.0, 2.0)) * fade;
	ALBEDO = scene + rim_color.rgb * rim * 0.25;
	ALPHA = clamp(band * fade * 1.2, 0.0, 1.0) * step(radius, 1.0);
}
