uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
// R occlusion, G worn edges, B dust in crevices.
uniform sampler2D wear : filter_linear_mipmap, repeat_disable;

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
const float FINE_GAIN = 1.6;
#else
const float FINE_GAIN = 2.6;
#endif
const float DECKS[6] = float[](-0.115, -0.325, -0.573, -0.793, -1.0, -1.161);

void vertex() {
	PLACE
}

void fragment() {
	vec3 w = projection(grain_facing);
	// Most facets face one axis. Skip projections too weak to see.
	w = max(w - 0.14, 0.0);
	w /= w.x + w.y + w.z;
	vec3 p = grain_point / grain_size;
	// The scan keeps its beds level on every wall. Its V axis points down.
	vec2 ux = vec2(p.z, -p.y);
	vec2 uy = vec2(p.x + p.z * 0.31, p.z - p.x * 0.31) * 1.7;
	vec2 uz = vec2(p.x, -p.y);
	vec4 dx = vec4(dFdx(ux), dFdy(ux));
	vec4 dy = vec4(dFdx(uy), dFdy(uy));
	vec4 dz = vec4(dFdx(uz), dFdy(uz));
	vec3 mask = w.x > max(w.y, w.z) ? textureGrad(stone_mask, ux, dx.xy, dx.zw).rgb
		: (w.y > w.z ? textureGrad(stone_mask, uy, dy.xy, dy.zw).rgb : textureGrad(stone_mask, uz, dz.xy, dz.zw).rgb);
	vec3 grain = vec3(0.0);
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
	if (crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, mask.b * 0.7 + grain.r * 0.5, FRAGCOORD.xy)
			|| buried(rock_view, rock_point, distance(world_point, CAMERA_POSITION_WORLD), FRAGCOORD.xy)) {
		discard;
	}
#endif
	float range_m = distance(world_point, CAMERA_POSITION_WORLD);
	// A second, finer pass of the same stone resolves as the hull comes near.
	float close = close_grain ? 1.0 - smoothstep(45.0, 130.0, range_m) : 0.0;
	vec3 fine = vec3(0.0);
	vec2 nx = vec2(0.0);
	vec2 ny = vec2(0.0);
	vec2 nz = vec2(0.0);
	// The rock's own relief carries it once the grain is finer than a pixel.
	bool grained = range_m < grain_size * 18.0;
	if (grained && w.x > 0.0) {
		nx = textureGrad(stone_normal, ux, dx.xy, dx.zw).rg * 2.0 - 1.0;
		if (close > 0.0) {
			fine += textureGrad(stone, ux * 4.3 + 0.37, dx.xy * 4.3, dx.zw * 4.3).rgb * w.x;
			nx += (textureGrad(stone_normal, ux * 4.3 + 0.37, dx.xy * 4.3, dx.zw * 4.3).rg * 2.0 - 1.0) * close * 0.7;
		}
	}
	if (grained && w.y > 0.0) {
		ny = textureGrad(stone_normal, uy, dy.xy, dy.zw).rg * 2.0 - 1.0;
		if (close > 0.0) {
			fine += textureGrad(stone, uy * 4.3 + 0.37, dy.xy * 4.3, dy.zw * 4.3).rgb * w.y;
			ny += (textureGrad(stone_normal, uy * 4.3 + 0.37, dy.xy * 4.3, dy.zw * 4.3).rg * 2.0 - 1.0) * close * 0.7;
		}
	}
	if (grained && w.z > 0.0) {
		nz = textureGrad(stone_normal, uz, dz.xy, dz.zw).rg * 2.0 - 1.0;
		if (close > 0.0) {
			fine += textureGrad(stone, uz * 4.3 + 0.37, dz.xy * 4.3, dz.zw * 4.3).rgb * w.z;
			nz += (textureGrad(stone_normal, uz * 4.3 + 0.37, dz.xy * 4.3, dz.zw * 4.3).rg * 2.0 - 1.0) * close * 0.7;
		}
	}
	grain *= mix(vec3(1.0), fine * FINE_GAIN, close * 0.6);
	vec3 finish = texture(wear, UV).rgb;

	// Baked relief first, then the grain slopes along the rock's own axes.
	vec2 bump = texture(relief, UV).rg * 2.0 - 1.0;
	vec3 n = normalize(TANGENT * bump.x + BINORMAL * bump.y + NORMAL * sqrt(max(0.05, 1.0 - dot(bump, bump))));
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 up = normalize(axes[1]);
	// Green points against V, which runs down the wall: slope.y is up the bed.
	vec3 slope = vec3(0.0, nx.y, nx.x) * w.x + vec3(ny.x, 0.0, -ny.y) * w.y + vec3(nz.x, nz.y, 0.0) * w.z;
	vec3 lean = normalize(axes[0]) * slope.x + up * slope.y + normalize(axes[2]) * slope.z;
	vec3 shape = mat3(INV_VIEW_MATRIX) * n;
	// Sand settles on ledges and in the joints, and softens what is under it.
	float shelf = smoothstep(0.52, 0.90, dot(shape, up));
	float sand = clamp(shelf * (0.35 + 0.8 * texture(patches, p.xz * 0.37).r) + smoothstep(0.10, 0.70, finish.b) * 0.75, 0.0, 1.0);
	vec3 world_normal = normalize(shape + lean * mix(0.85, 0.35, sand));
	NORMAL = normalize(mat3(VIEW_MATRIX) * world_normal);

	vec3 paint = beds(grain_point) * (0.14 + mottle(grain) * 2.7);
	// Fresh breaks along the arrises show the paler stone inside.
	paint = mix(paint, paint * 1.7 + vec3(0.070, 0.048, 0.030), finish.g * 0.80);
	paint = mix(paint, vec3(0.235, 0.150, 0.088) * (0.45 + grain.g * 1.5), sand * 0.38);
	paint *= 0.42 + 0.58 * finish.r;
	ALBEDO = encoded(paint);
	AO = finish.r * mix(1.0, mask.r, 0.8);
	AO_LIGHT_AFFECT = 0.3;
	ROUGHNESS = clamp(mix(mask.g, 0.98, sand) - finish.g * 0.10, 0.45, 1.0);
	SPECULAR = 0.42;
	METALLIC = 0.0;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	vec3 lit = (paint + 0.008) * bounce(world_normal, view, AO);
	if (works > 0.0) {
		// Heights of the six decks, in the mesh's own kilometres.
		float y = grain_point.y / length(MODEL_MATRIX[1].xyz);
		float glow = 0.0;
		for (int i = 0; i < 6; i++) {
			float above = y - DECKS[i];
			glow += above > 0.0 ? exp(-above * 14.0) : exp(above * 26.0) * 0.6;
		}
		float pools = 0.35 + 0.95 * texture(patches, vec2(world_point.x + world_point.z, 0.0) / 5200.0 + 0.4).r;
		lit += (paint + 0.012) * vec3(3.6, 1.45, 0.34) * glow * pools * pools * works * smoothstep(-0.55, 0.35, shape.z * 0.7 + shape.y);
	}
	EMISSION = encoded(lit);
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
