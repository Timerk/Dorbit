// The six charts carry the large shell fractures. Project the smaller chips
// from the mesh normal, so steep ripples cannot drag the grain along a lip.
#include "res://shaders/basalt.gdshaderinc"
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wear : filter_linear_mipmap_anisotropic, repeat_disable;

void vertex() {
	PLACE
}

// Colour, slope and cavity. One tile spans 31 m, its finer pass spans 6.6 m.
vec4 sample_glass(vec2 uv, vec4 grad, bool grained, float detail) {
	float light = textureGrad(stone, uv, grad.xy, grad.zw).g;
	vec2 slope = vec2(0.0);
	float cavity = 1.0;
	if (grained) {
		slope = textureGrad(stone_normal, uv, grad.xy, grad.zw).rg * 2.0 - 1.0;
		if (detail > 0.0) {
			vec2 fine = uv * 4.7 + 0.37;
			vec4 df = grad * 4.7;
			float flakes = textureGrad(stone, fine, df.xy, df.zw).g;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			light *= sqrt(mix(1.0, 0.45 + flakes * flakes * 6.0, detail));
#else
			light *= mix(1.0, 0.45 + flakes * 6.0, detail);
#endif
			slope += (textureGrad(stone_normal, fine, df.xy, df.zw).rg * 2.0 - 1.0) * detail * 0.84;
			cavity = mix(1.0, textureGrad(stone_mask, uv, grad.xy, grad.zw).r, detail);
		}
	}
	return vec4(light, slope.x, -slope.y, cavity);
}

void fragment() {
	vec3 mask = texture(wear, UV).rgb;
	vec3 shape = normalize(texture(relief, UV).xyz * 2.0 - 1.0);
	vec3 w = max(projection(grain_facing) - 0.12, 0.0);
	w /= w.x + w.y + w.z;
	vec3 p = grain_point / grain_size;
	vec2 x = TURN_X * p.zy;
	vec2 y = TURN_Y * p.xz;
	vec2 z = TURN_Z * p.xy;
	vec4 dx = vec4(dFdx(x), dFdy(x));
	vec4 dy = vec4(dFdx(y), dFdy(y));
	vec4 dz = vec4(dFdx(z), dFdy(z));
	float range_m = distance(CAMERA_POSITION_WORLD, world_point);
	float detail = close_grain ? 1.0 - smoothstep(48.0, 135.0, range_m) : 0.0;
	bool grained = range_m < 480.0;
	vec4 a = vec4(0.0);
	vec4 b = vec4(0.0);
	vec4 c = vec4(0.0);
	if (w.x > 0.0) {
		a = sample_glass(x, dx, grained, detail) * w.x;
	}
	if (w.y > 0.0) {
		b = sample_glass(y, dy, grained, detail) * w.y;
	}
	if (w.z > 0.0) {
		c = sample_glass(z, dz, grained, detail) * w.z;
	}
	float grain = a.r + b.r + c.r;
#ifdef PASSABLE
	if (crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, grain + mask.b * 0.26, FRAGCOORD.xy)
			|| buried(rock_view, rock_point, distance(world_point, CAMERA_POSITION_WORLD), FRAGCOORD.xy)) {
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
	float cavity = a.a + b.a + c.a;
	paint *= (0.32 + mask.r * 0.68) * cavity;
	vec2 sx = a.gb * TURN_X;
	vec2 sy = b.gb * TURN_Y;
	vec2 sz = c.gb * TURN_Z;
	vec3 slope = vec3(0.0, sx.y, sx.x) + vec3(sy.x, 0.0, sy.y) + vec3(sz, 0.0);
	vec3 lean = slope * mix(0.38 + detail * 0.16, 0.63, ash) * (1.0 - smoothstep(380.0, 480.0, range_m));
	vec3 n = normalize(mix(shape, normalize(grain_facing), 0.13 + detail * 0.18) + lean);
	NORMAL = normalize(mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX * n);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	paint = sqrt(paint);
#endif
	ALBEDO = paint;
	ROUGHNESS = mix(0.34 + grain * 0.23, 0.93, ash);
	SPECULAR = mix(0.57, 0.32, ash);
	AO = mask.r * cavity;
	AO_LIGHT_AFFECT = 0.42;
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
