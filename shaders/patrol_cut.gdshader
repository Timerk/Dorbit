shader_type spatial;
render_mode shadows_disabled;

#include "res://shaders/broken_works.gdshaderinc"

uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_orm : filter_linear_mipmap, repeat_enable;

void fragment() {
	// One screen-door mask for all parts of the cutter. Keep surviving
	// pixels opaque so the spokes still depth-test against the rock.
	float threshold = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	if (coverage <= threshold) {
		discard;
	}
	vec3 n = normalize(world_normal);
	bool rock = finish < 2.5;
	bool lamp = finish > 6.5;
	vec3 paint = works_paint(OUTPUT_IS_SRGB);
	// Use the same rock maps as the belt. Project the slopes along the
	// same two local axes as the grain, independent of instance stretch.
	if (rock) {
		vec2 uv = works_uv() * 0.06;
		vec2 slope = texture(stone_normal, uv).rg * 2.0 - 1.0;
		vec3 orm = texture(stone_orm, uv).rgb;
		mat3 axes = mat3(MODEL_MATRIX);
		vec3 u = normalize(axes[facet.x > max(facet.y, facet.z) ? 1 : 0]);
		vec3 v = normalize(axes[facet.z > max(facet.x, facet.y) ? 1 : 2]);
		n = normalize(n + (u * slope.x - v * slope.y) * 0.85);
		paint *= 1.2;
		AO = orm.r;
		METALLIC = orm.b * 0.32;
		ROUGHNESS = max(0.55, orm.g);
		SPECULAR = 0.5;
		RIM = 0.17;
		RIM_TINT = 0.65;
	} else {
		METALLIC = finish < 4.5 ? 0.63 : 0.23;
		ROUGHNESS = finish < 4.5 ? 0.39 : 0.49;
		SPECULAR = lamp ? 0.0 : 0.5;
	}
	NORMAL = normalize(mat3(VIEW_MATRIX) * n);
	ALBEDO = lamp ? vec3(0.0) : (OUTPUT_IS_SRGB ? sqrt(paint) : paint);
	EMISSION = lamp ? running_light.rgb * 2.7 : vec3(0.0);
}
