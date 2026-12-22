shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

// Broad sheets of blue dust between the rock banks. They dissolve as the
// camera nears them and where they would cut through stone.
uniform sampler2D vapour : filter_linear_mipmap, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec3 tint : source_color = vec3(0.10, 0.27, 0.44);
uniform float density = 0.27;
uniform bool soften = true;

varying float presence;
varying flat vec2 wander;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	float tall = length(MODEL_MATRIX[1].xyz);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = centre + right * VERTEX.x * size + up * VERTEX.y * tall;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	wander = INSTANCE_CUSTOM.xy;
	presence = INSTANCE_CUSTOM.z * smoothstep(size * 0.25, size * 0.8, distance(CAMERA_POSITION_WORLD, centre));
	if (presence <= 0.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float body = max(0.0, 1.0 - dot(p, p));
	float gas = texture(vapour, UV * 0.55 + wander + TIME * 0.0006).r;
	gas = smoothstep(0.22, 0.86, gas * (0.55 + texture(vapour, UV * 1.7 - wander.yx).r * 0.9));
	float near = 1.0;
	if (soften) {
		vec2 screen = SCREEN_UV;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec4 behind = INV_PROJECTION_MATRIX * vec4(vec3(screen, texture(scene_depth, screen).r) * 2.0 - 1.0, 1.0);
#else
		vec4 behind = INV_PROJECTION_MATRIX * vec4(screen * 2.0 - 1.0, texture(scene_depth, screen).r, 1.0);
#endif
		near = smoothstep(0.0, 120.0, -behind.z / behind.w + VERTEX.z);
	}
	ALBEDO = tint;
	ALPHA = clamp(body * body * (0.35 + 0.9 * gas) * density * presence * near, 0.0, 1.0);
}
