shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"

// Stencil paint over the kit's surfaces. COLOR is linear paint reflectance.
uniform sampler2D sheet : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 local;
varying flat vec3 axis_u;
varying flat vec3 axis_v;

void vertex() {
	local = VERTEX;
	axis_u = kit_across(NORMAL);
	axis_v = kit_up(NORMAL);
	// Hold the paint in front of its plate at any depth precision.
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 0.9985;
	NORMAL = MODELVIEW_NORMAL_MATRIX * NORMAL;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec2 at = vec2(dot(local, axis_u), dot(local, axis_v)) * 0.4;
	vec4 near = texture(kit_weather, at / vec2(5.3, 7.1));
	vec4 fine = texture(kit_weather, at / vec2(1.7, 2.3));
	float worn = 0.55 * near.a + 0.45 * smoothstep(0.60, 0.80, fine.r * 0.5 + near.g * 0.5) + 0.25 * fine.a;
	vec3 paint = COLOR.rgb * (0.82 + 0.36 * near.r);
	ALPHA = texture(sheet, UV).r * clamp(0.90 - worn, 0.0, 1.0);
	vec3 lit = paint * 0.12;
	if (OUTPUT_IS_SRGB) {
		paint = pow(paint, vec3(1.0 / 2.2));
		lit = pow(lit, vec3(1.0 / 2.2));
	}
	ALBEDO = paint;
	EMISSION = lit;
	ROUGHNESS = 0.46 + 0.25 * near.r;
	SPECULAR = 0.35;
}
