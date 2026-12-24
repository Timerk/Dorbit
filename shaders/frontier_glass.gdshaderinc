// Ash coats the old skin. Fresh conchoidal fractures expose vitreous black rock.
// The six charts store normals in object space, so grain stays in flight metres
// even on long, nonuniformly scaled slivers.
#include "res://shaders/basalt.gdshaderinc"
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wear : filter_linear_mipmap, repeat_disable;

void vertex() {
	PLACE
}

void fragment() {
	vec3 mask = texture(wear, UV).rgb;
	vec3 shape = normalize(texture(relief, UV).xyz * 2.0 - 1.0);
	vec3 w = projection(shape);
	vec3 p = grain_point / grain_size;
	vec2 x = TURN_X * p.zy;
	vec2 y = TURN_Y * p.xz;
	vec2 z = TURN_Z * p.xy;
	float grain = dot(w, vec3(texture(stone, x).g, texture(stone, y).g, texture(stone, z).g));
#ifdef PASSABLE
	if (shell <= screen_grain(FRAGCOORD.xy) || crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, grain + mask.b * 0.26, FRAGCOORD.xy)) {
		discard;
	}
#endif
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	grain *= grain;
#endif
	float ash = smoothstep(0.13, 1.15, mask.b + grain * 0.49);
	vec3 glass = vec3(0.031, 0.034, 0.038) * (0.76 + grain * 2.3);
	vec3 crust = vec3(0.30, 0.29, 0.28) * (0.40 + grain * 1.44);
	vec3 paint = mix(glass, crust, ash);
	paint += vec3(0.145, 0.147, 0.15) * mask.g * (0.50 + grain);
	paint *= 0.32 + mask.r * 0.68;
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 slope = vec3(0.0);
	if (close_grain && distance(CAMERA_POSITION_WORLD, world_point) < 540.0) {
		vec2 sx = (texture(stone_normal, x).rg * 2.0 - 1.0) * TURN_X;
		vec2 sy = (texture(stone_normal, y).rg * 2.0 - 1.0) * TURN_Y;
		vec2 sz = (texture(stone_normal, z).rg * 2.0 - 1.0) * TURN_Z;
		slope = w.x * vec3(0.0, sx.y, sx.x) + w.y * vec3(sy.x, 0.0, sy.y) + w.z * vec3(sz, 0.0);
	}
	vec3 n = normalize(MODEL_NORMAL_MATRIX * shape);
	n = normalize(n + (normalize(axes[0]) * slope.x + normalize(axes[1]) * slope.y
		+ normalize(axes[2]) * slope.z) * mix(0.21, 0.48, ash));
	NORMAL = normalize(mat3(VIEW_MATRIX) * n);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	paint = sqrt(paint);
#endif
	ALBEDO = paint;
	ROUGHNESS = mix(0.235 + grain * 0.28, 0.93, ash);
	SPECULAR = mix(0.75, 0.32, ash);
	AO = mask.r;
	AO_LIGHT_AFFECT = 0.42;
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
