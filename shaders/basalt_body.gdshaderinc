uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wear : filter_linear_mipmap, repeat_disable;

void vertex() {
	PLACE
}

void fragment() {
	vec3 w = projection(grain_facing);
	// Most facets face one axis. Skip projections too weak to see.
	w = max(w - 0.14, 0.0);
	w /= w.x + w.y + w.z;
	vec3 p = grain_point / grain_size;
	vec2 ux = TURN_X * p.zy;
	vec2 uy = TURN_Y * p.xz;
	vec2 uz = TURN_Z * p.xy;
	vec4 dx = vec4(dFdx(ux), dFdy(ux));
	vec4 dy = vec4(dFdx(uy), dFdy(uy));
	vec4 dz = vec4(dFdx(uz), dFdy(uz));
	vec3 grain = vec3(0.0);
	// Seams, roughness and veins need no blending: read the strongest side only.
	vec3 mask = w.x > max(w.y, w.z) ? textureGrad(stone_mask, ux, dx.xy, dx.zw).rgb
		: (w.y > w.z ? textureGrad(stone_mask, uy, dy.xy, dy.zw).rgb : textureGrad(stone_mask, uz, dz.xy, dz.zw).rgb);
	vec2 nx = vec2(0.0);
	vec2 ny = vec2(0.0);
	vec2 nz = vec2(0.0);
	if (w.x > 0.0) {
		grain += textureGrad(stone, ux, dx.xy, dx.zw).rgb * w.x;
	}
	if (w.y > 0.0) {
		grain += textureGrad(stone, uy, dy.xy, dy.zw).rgb * w.y;
	}
	if (w.z > 0.0) {
		grain += textureGrad(stone, uz, dz.xy, dz.zw).rgb * w.z;
	}
#ifdef PASSABLE
	if (crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, mask.r * 0.55 + grain.r * 1.3, FRAGCOORD.xy)
			|| buried(rock_view, rock_point, distance(world_point, CAMERA_POSITION_WORLD), FRAGCOORD.xy)) {
		discard;
	}
#endif
	float range_m = distance(world_point, CAMERA_POSITION_WORLD);
	// A second, finer pass of the same stone resolves as the hull comes near.
	float close = close_grain ? 1.0 - smoothstep(45.0, 130.0, range_m) : 0.0;
	vec3 fine = vec3(0.0);
	// The rock's own relief carries it once the grain is finer than a pixel.
	bool grained = range_m < 480.0;
	if (grained && w.x > 0.0) {
		nx = textureGrad(stone_normal, ux, dx.xy, dx.zw).rg * 2.0 - 1.0;
		if (close > 0.0) {
			fine += textureGrad(stone, ux * 4.7 + 0.37, dx.xy * 4.7, dx.zw * 4.7).rgb * w.x;
			nx += (textureGrad(stone_normal, ux * 4.7 + 0.37, dx.xy * 4.7, dx.zw * 4.7).rg * 2.0 - 1.0) * close * 0.8;
		}
	}
	if (grained && w.y > 0.0) {
		ny = textureGrad(stone_normal, uy, dy.xy, dy.zw).rg * 2.0 - 1.0;
		if (close > 0.0) {
			fine += textureGrad(stone, uy * 4.7 + 0.37, dy.xy * 4.7, dy.zw * 4.7).rgb * w.y;
			ny += (textureGrad(stone_normal, uy * 4.7 + 0.37, dy.xy * 4.7, dy.zw * 4.7).rg * 2.0 - 1.0) * close * 0.8;
		}
	}
	if (grained && w.z > 0.0) {
		nz = textureGrad(stone_normal, uz, dz.xy, dz.zw).rg * 2.0 - 1.0;
		if (close > 0.0) {
			fine += textureGrad(stone, uz * 4.7 + 0.37, dz.xy * 4.7, dz.zw * 4.7).rgb * w.z;
			nz += (textureGrad(stone_normal, uz * 4.7 + 0.37, dz.xy * 4.7, dz.zw * 4.7).rg * 2.0 - 1.0) * close * 0.8;
		}
	}
	grain *= mix(vec3(1.0), fine * 3.0, close * 0.7);
	vec3 finish = texture(wear, UV).rgb;
	float dirt = smoothstep(0.12, 0.72, finish.b + (0.5 - mask.r) * 0.3);

	// Baked relief first, then the grain slopes along the rock's own axes.
	vec2 bump = texture(relief, UV).rg * 2.0 - 1.0;
	vec3 n = normalize(TANGENT * bump.x + BINORMAL * bump.y + NORMAL * sqrt(max(0.05, 1.0 - dot(bump, bump))));
	// Texture V runs down the image, against the green channel. Undo each turn.
	vec2 gx = vec2(nx.x, -nx.y) * TURN_X;
	vec2 gy = vec2(ny.x, -ny.y) * TURN_Y;
	vec2 gz = vec2(nz.x, -nz.y) * TURN_Z;
	vec3 slope = vec3(0.0, gx.y, gx.x) * w.x + vec3(gy.x, 0.0, gy.y) * w.y + vec3(gz.x, gz.y, 0.0) * w.z;
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 lean = normalize(axes[0]) * slope.x + normalize(axes[1]) * slope.y + normalize(axes[2]) * slope.z;
	n = normalize(n + (VIEW_MATRIX * vec4(lean, 0.0)).xyz * mix(0.95, 0.35, dirt));
	NORMAL = n;

	vec3 stain = texture(patches, (p.xz + p.y * vec2(0.63, 0.41)) * 0.21).rgb;
	vec3 paint = grain * mineral * mix(vec3(0.62, 0.68, 0.80), vec3(1.12, 1.04, 0.95), smoothstep(0.25, 0.75, stain.r));
	// Fresh breaks along the arrises, dust settled in the seams, thin veins.
	paint = mix(paint, paint * 2.5 + vec3(0.062, 0.052, 0.040), finish.g * 0.85);
	paint = mix(paint, vec3(0.105, 0.104, 0.108) * (0.55 + grain.g * 2.4), dirt * 0.8);
	float seam = mask.b * smoothstep(0.66, 0.80, stain.r) * (1.0 - dirt);
	paint = mix(paint, vec3(0.46, 0.41, 0.33), clamp(seam * 1.3, 0.0, 0.85));
	paint *= 0.5 + 0.5 * finish.r;
	ALBEDO = paint;
	AO = finish.r * mask.r;
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = clamp(mix(mask.g * 0.92, 0.97, dirt) - seam * 0.3 - finish.g * 0.12, 0.3, 1.0);
	SPECULAR = 0.5;
	METALLIC = 0.0;
	vec3 world_normal = mat3(INV_VIEW_MATRIX) * n;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	EMISSION = (paint + 0.02) * bounce(world_normal, view, sqrt(AO));
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
