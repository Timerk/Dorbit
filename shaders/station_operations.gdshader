shader_type spatial;
render_mode cull_disabled;

// One finish per batch. COLOR stores sqrt(linear reflectance) and lamp power.
// UV stores metal response (+2 apron, +4 alloy, +6 paint, +8 ceramic,
// +10 arrival covers) and microfacet roughness.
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

// The default sky filters the dust lane into broad ambient illumination.
// Resolve a narrower, still prefiltered reflection for the station finish.
uniform sampler2D dust : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 sun_axis;
uniform vec3 planet_axis;

vec3 surroundings(vec3 ray, float rough) {
	vec2 uv = vec2(atan(ray.x, -ray.z) / TAU + 0.5,
		acos(clamp(ray.y, -1.0, 1.0)) / PI);
	float lod = 3.8 + 7.0 * rough;
	vec3 gas = textureLod(dust, uv, lod).rgb;
	if (OUTPUT_IS_SRGB) {
		gas = pow(gas, vec3(2.2));
	}
	float spread = rough * rough;
	float rim = dot(ray, planet_axis);
	float disc = smoothstep(0.94 - spread, 0.96 + spread, rim);
	float sun = pow(max(dot(ray, sun_axis), 0.0), 9.0);
	// Preserve the broad blue band on shaded vertical metal without
	// resolving individual stars or amplifying bright knots.
	vec3 sky = vec3(0.009, 0.015, 0.027)
		+ gas * vec3(27.0, 16.0, 11.0) / (1.0 + gas.b * 1.8);
	sky += vec3(0.56, 0.72, 0.92) * disc;
	sky += vec3(1.0, 0.83, 0.65) * sun * 1.65;
	return OUTPUT_IS_SRGB ? pow(sky, vec3(1.0 / 2.2)) * 0.65 : sky;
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
	// The material tag survives contact shading and coloured spill.
	bool ceramic = metal >= 8.0;
	bool alloy = metal < 6.0;
	metal = mod(metal, 2.0);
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
	float streak = mix(0.5, field(p * vec2(1.7, 0.31)), detail);
	float wear = smoothstep(0.51, 0.83, mix(cloud, streak, 0.39));
	float scuff = lip * smoothstep(0.22, 0.72, streak);
	float plate = (panel - 0.5) * detail;
	tint *= (1.02 - 0.18 * wear + plate * 0.23) * (1.0 - 0.67 * groove);
	// Exposed alloy, coated panels and ceramic shields have different
	// specular colour and spread. Worn lips reveal polished metal.
	float polish = alloy ? 0.80 : (ceramic ? 0.32 : 0.59);
	metal = mix(polish + 0.16 * (metal - 0.42), 0.93, scuff);
	tint = mix(tint, sqrt(tint), alloy ? 0.43 : (ceramic ? 0.0 : 0.08));
	tint = mix(tint, vec3(0.35, 0.41, 0.46), scuff * 0.16);
	rough = clamp(rough - (alloy ? 0.15 : (ceramic ? 0.09 : 0.12))
		+ 0.08 * plate + 0.13 * wear + 0.12 * groove - 0.06 * scuff, 0.16, 0.52);
	vec3 bevel = gap.x < gap.y ? u * sign(edge.x) : v * sign(edge.y);
	vec3 slope = bevel * (lip * 0.21 - groove * 0.08)
		+ u * (0.055 * plate + (streak - 0.5) * 0.021 * detail)
		+ v * ((cloud - 0.5) * 0.044 + 0.08 * plate);
	normal = normalize(normal + view * slope);
}

void fragment() {
	vec3 tint = COLOR.rgb * COLOR.rgb;
	float rough = UV.y;
	float metal = UV.x;
	float distance_to_eye = length(VERTEX);
	RADIANCE = vec4(0.0);
	CLEARCOAT = 0.0;
	CLEARCOAT_ROUGHNESS = 0.0;
	float footprint = max(length(dFdx(local)), length(dFdy(local)));
	bool inspection_cover = metal >= 10.0;
	if (metal > 3.0 && !inspection_cover) {
		if (COLOR.a == 0.0) {
			bool coated = metal >= 6.0;
			plating(tint, metal, rough, NORMAL, local, face_normal, mat3(VIEW_MATRIX), footprint);
			// The satin tower floor and foot panels use the broad sky
			// reflection. A second sharp lobe produces bands in shadow.
			if (UV.y >= 0.6) {
				metal = 0.48;
				rough = UV.y;
			} else {
				vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
				RADIANCE = vec4(surroundings(ray, rough), 0.84);
				CLEARCOAT = coated ? 0.69 : 0.29;
				CLEARCOAT_ROUGHNESS = rough;
			}
		} else {
			metal = mod(metal, 2.0);
		}
	} else if (metal > 1.0) {
		metal -= inspection_cover ? 10.0 : 2.0;
		vec2 uv = local.xz;
		float detail = 1.0 - smoothstep(5.0, 32.0, distance_to_eye);
		float cloud = 0.45 * field(uv * 0.9) + 0.32 * field(uv * vec2(6, 3))
			+ 0.23 * mix(0.5, field(uv * vec2(42, 15)), detail);
		float scars = smoothstep(0.62, 0.75, cloud) * detail;
		tint = mix(tint * (1.35 - 0.51 * cloud), vec3(0.064, 0.071, 0.085), scars);
		rough = 0.15 + 0.27 * cloud + 0.18 * scars;
		if (inspection_cover) {
			// Four courses of tread plates per removable cover, aligned
			// with its raised rim. Keep the same worn alloy as the runway.
			vec2 pitch = vec2(23.0, 20.0) / 4.0;
			vec2 cell = (vec2(abs(uv.x), uv.y) - vec2(0.5, 745.0)) / pitch;
			vec2 offset = fract(cell) - 0.5;
			vec2 edge = (0.5 - abs(offset)) * pitch;
			float gap = min(edge.x, edge.y);
			float width = max(0.025, footprint * 0.55);
			float reveal = 1.0 - smoothstep(0.02, 0.06 + width, gap);
			float fade = min(1.0, 0.095 / width);
			float plate = grain(floor(cell)) - 0.5;
			float polish = field(uv * vec2(0.6, 0.08));
			float lip = 1.0 - smoothstep(0.0, 0.08 + width, abs(gap - 0.13));
			tint *= 1.0 + 0.18 * plate - 0.71 * reveal * fade;
			rough = clamp(rough + 0.08 * (0.5 - polish) + 0.06 * plate
				+ (0.23 * reveal - 0.09 * lip) * fade, 0.18, 0.59);
			vec2 slope = edge.x < edge.y ? vec2(sign(offset.x * uv.x), 0.0)
				: vec2(0.0, sign(offset.y));
			slope *= (0.15 * lip - 0.07 * reveal) * fade;
			slope += vec2(plate, polish - 0.5) * 0.04;
			NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, slope.y));
			vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
			RADIANCE = vec4(surroundings(ray, rough), 0.52);
		}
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
