shader_type spatial;
render_mode cull_disabled;

// One finish per batch. COLOR stores sqrt(linear reflectance) and lamp power.
// UV stores metal response (+2 apron, +4 exterior) and microfacet roughness.
varying vec3 face_normal;
varying vec3 local;

void vertex() {
	local = VERTEX;
	face_normal = NORMAL;
}

float grain(vec2 p) {
	vec3 a = fract(p.xyx * 0.1031);
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

float field(vec2 p) {
	vec2 a = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(a), grain(a + vec2(1, 0)), f.x),
		mix(grain(a + vec2(0, 1)), grain(a + vec2(1)), f.x), f.y);
}

// Exterior service skins use source units before the dock scale.
// Project each hard face separately so joints wrap the tapered towers.
void plating(inout vec3 tint, inout float metal, inout float rough,
		inout vec3 normal, vec3 point, vec3 face, mat3 view, float footprint) {
	vec3 axis = abs(face);
	vec3 u = axis.x > axis.z ? vec3(0,0,1) : vec3(1,0,0);
	vec3 v = vec3(0,1,0);
	if (axis.y > max(axis.x, axis.z)) {
		u = vec3(1,0,0);
		v = vec3(0,0,1);
	}
	vec2 p = vec2(dot(point, u), dot(point, v));
	float ceramic = smoothstep(0.17, 0.52, tint.r);
	// Broken courses of overlapping service plates, with a folded return
	// at the joint. Fade the narrow rim before it becomes subpixel.
	float row = floor(p.y / 5.4);
	vec2 span = vec2(mix(7.5, 14.0, grain(vec2(row, 7.0))), 5.4);
	vec2 cell = (p + vec2(5.1 * row, 0.0)) / span;
	vec2 edge = fract(cell) - 0.5;
	vec2 gap = (0.5 - abs(edge)) * span;
	float seam = min(gap.x, gap.y);
	float panel = grain(floor(cell));
	float softness = clamp(footprint * 0.54, 0.035, 1.0);
	float detail = 1.0 - smoothstep(0.45, 2.5, footprint);
	float groove = (1.0 - smoothstep(0.02, 0.13 + softness, seam))
		* min(1.0, 0.16 / softness) * detail;
	float lip = (1.0 - smoothstep(0.0, 0.11 + softness, abs(seam - 0.2)))
		* min(1.0, 0.17 / softness) * detail;
	float cloud = field(p * vec2(0.45, 0.16));
	float streak = field(p * vec2(2.4, 0.31));
	float wear = smoothstep(0.51, 0.83, mix(cloud, streak, 0.39));
	float scuff = lip * smoothstep(0.22, 0.72, streak);
	tint *= (1.02 - 0.21 * wear + (panel - 0.5) * 0.29 * detail)
		* (1.0 - 0.74 * groove + 0.17 * scuff);
	tint = mix(tint, vec3(0.19, 0.24, 0.28), scuff * 0.045);
	metal = mix(min(metal * 1.17, 0.86), 0.18, ceramic);
	rough = clamp(rough - 0.10 + 0.12 * panel + 0.25 * wear
		+ 0.16 * groove - 0.1 * scuff + 0.06 * ceramic, 0.19, 0.75);
	vec3 bevel = gap.x < gap.y ? u * sign(edge.x) : v * sign(edge.y);
	vec3 slope = bevel * (lip * 0.31 - groove * 0.14)
		+ (u * (streak - 0.5) + v * (cloud - 0.5)) * 0.058 * detail;
	normal = normalize(normal + view * slope);
}

void fragment() {
	vec3 tint = COLOR.rgb * COLOR.rgb;
	float rough = UV.y;
	float metal = UV.x;
	float distance_to_eye = length(VERTEX);
	float footprint = max(length(dFdx(local)), length(dFdy(local)));
	if (metal > 3.0) {
		metal -= 4.0;
		if (COLOR.a == 0.0) {
			plating(tint, metal, rough, NORMAL, local, face_normal, mat3(VIEW_MATRIX), footprint);
		}
	} else if (metal > 1.0) {
		metal -= 2.0;
		vec2 uv = local.xz;
		float detail = 1.0 - smoothstep(5.0, 32.0, distance_to_eye);
		float cloud = 0.45 * field(uv * 0.9) + 0.32 * field(uv * vec2(6, 3))
			+ 0.23 * mix(0.5, field(uv * vec2(42, 15)), detail);
		float scars = smoothstep(0.62, 0.75, cloud) * detail;
		tint = mix(tint * (1.35 - 0.51 * cloud), vec3(0.064, 0.071, 0.085), scars);
		rough = 0.15 + 0.27 * cloud + 0.18 * scars;
	}
	// The lamp and paint values are linear. Compatibility lights in sRGB.
	float power = COLOR.a * 12.6;
	// UV2 contains diffuse spill from the warm workshops and cool task
	// lights, baked on the same triangles as the fittings. This also keeps
	// the recesses illuminated on renderers with few per-object lights.
	vec3 spill = UV2.x * vec3(2.6, 1.08, 0.36) + UV2.y * vec3(0.6, 1.1, 1.6);
	vec3 lit = tint * (power + 0.14) + sqrt(tint) * spill * 0.82;
	// Pale ceramics retain their seams in direct sunlight.
	tint *= 1.0 - 0.21 * smoothstep(0.35, 0.8, tint.g);
	if (OUTPUT_IS_SRGB) {
		tint = pow(tint, vec3(1.0 / 2.2));
		lit = pow(lit, vec3(1.0 / 2.2));
	}
	ALBEDO = tint;
	EMISSION = lit;
	METALLIC = metal;
	ROUGHNESS = rough;
}
