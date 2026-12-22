shader_type spatial;
render_mode cull_disabled;

#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"

// One finish per batch. COLOR stores sqrt(linear reflectance) and lamp power.
// UV stores metal response (+2 apron, +4 alloy, +6 paint, +8 ceramic,
// +10 arrival covers) and microfacet roughness.
varying vec3 local;
varying flat vec3 axis_u;
varying flat vec3 axis_v;
varying flat vec3 face;

const float METRES = 0.4;
// The towers' centre lines and half widths, fitted to their armour:
// (base height, centre x, lean, half width x, half width z, taper x, taper z).
const float WEST[7] = float[](50.0, -104.7, 0.1064, 57.2, 51.5, -0.1764, -0.1497);
const float EAST[7] = float[](88.0, 134.7, -0.0491, 74.3, 51.5, -0.1606, -0.0842);

uniform sampler2D dust : source_color, filter_linear_mipmap, repeat_enable;
// Two orthographic exposures of the lit station, stored as sqrt(radiance / 8):
// the workshop front in the lower half, towers and guide in the upper half.
uniform sampler2D mirror : hint_default_black, filter_linear_mipmap, repeat_disable;
// Set on structural batches: gives untagged walls and columns plate joints.
uniform bool structural = false;
uniform vec3 sun_axis;
uniform vec3 planet_axis;

void vertex() {
	local = VERTEX;
	face = NORMAL;
	axis_u = kit_across(NORMAL);
	axis_v = kit_up(NORMAL);
}

// The default sky filters the dust lane into broad ambient illumination.
// Resolve a narrower, still prefiltered reflection for the station finish.
vec3 surroundings(vec3 ray, float rough) {
	vec2 uv = vec2(atan(ray.x, -ray.z) / TAU + 0.5,
		acos(clamp(ray.y, -1.0, 1.0)) / PI);
	vec3 gas = textureLod(dust, uv, 3.8 + 7.0 * rough).rgb;
	if (OUTPUT_IS_SRGB) {
		gas = pow(gas, vec3(2.2));
	}
	float spread = rough * rough;
	float disc = smoothstep(0.94 - spread, 0.96 + spread, dot(ray, planet_axis));
	float sun = pow(max(dot(ray, sun_axis), 0.0), 9.0);
	// Preserve the broad blue band on shaded vertical metal without
	// resolving individual stars or amplifying bright knots.
	vec3 sky = vec3(0.009, 0.015, 0.027)
		+ gas * vec3(27.0, 16.0, 11.0) / (1.0 + gas.b * 1.8);
	sky += vec3(0.56, 0.72, 0.92) * disc;
	return sky + vec3(1.0, 0.83, 0.65) * sun * 1.65;
}

// Where the workshop front stands along the apron (source units).
float frontage(float z) {
	return mix(mix(mix(-112.0, -84.0, smoothstep(405.0, 425.0, z)),
		-67.0, smoothstep(535.0, 550.0, z)), -52.0, smoothstep(640.0, 680.0, z));
}

vec4 exposure(vec2 uv, float lod) {
	vec4 c = textureLod(mirror, uv, lod);
	return vec4(c.rgb * c.rgb * 8.0, c.a);
}

// Trace the floor's reflected ray against the two stored elevations. This is
// sharper than a reflection probe along the 280 m apron and works everywhere.
vec3 floor_reflection(vec3 from, vec3 ray, float rough) {
	vec3 sky = surroundings(ray, rough);
	if (from.z < 60.0) {
		return sky;
	}
	float ends = (44.0 - from.z) / min(ray.z, -0.0001);
	vec3 hit = from + ray * ends;
	vec2 uv = vec2((hit.x + 190.0) / 420.0, 0.5 - hit.y / 380.0 * 0.5);
	float lod = log2(1.0 + rough * ends * 1.3);
	if (ray.z < 0.0 && uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0) {
		vec4 c = exposure(vec2(uv.x, min(uv.y, 0.499)), min(lod, 5.0));
		sky = mix(sky, c.rgb, clamp(c.a, 0.0, 1.0));
	}
	if (ray.x < 0.0 && from.x > frontage(from.z)) {
		float reach = (frontage(from.z) - from.x) / min(ray.x, -0.0001);
		reach = (frontage(from.z + ray.z * reach) - from.x) / min(ray.x, -0.0001);
		reach = (frontage(from.z + ray.z * reach) - from.x) / min(ray.x, -0.0001);
		hit = from + ray * reach;
		uv = vec2((760.0 - hit.z) / 720.0, 1.0 - hit.y / 60.0 * 0.5);
		if (reach > 0.0 && uv.x > 0.0 && uv.x < 0.955 && uv.y > 0.5) {
			vec4 c = exposure(vec2(uv.x, max(uv.y, 0.501)), min(log2(1.0 + rough * reach * 3.4), 5.0));
			sky = mix(sky, c.rgb * 1.7, clamp(c.a, 0.0, 1.0));
		}
	}
	return sky;
}

vec3 strip_light(vec3 at, vec3 n, vec3 a, vec3 b) {
	vec3 line = b - a;
	vec3 to = a + line * clamp(dot(at - a, line) / dot(line, line), 0.0, 1.0) - at;
	float d = max(length(to), 0.5);
	return vec3(1.0, 0.44, 0.12) * max(dot(n, to / d) * 0.88 + 0.12, 0.0) / (d + d * d / 45.0);
}

// The amber guide is a 28 m emitter. Light its surroundings from its shape.
vec3 guide_light(vec3 at, vec3 n) {
	if (at.z > 190.0 || at.z < -90.0) {
		return vec3(0.0);
	}
	return 25.0 * (strip_light(at, n, vec3(-36.0, 6.0, 48.0), vec3(-36.0, 66.0, 48.0))
		+ strip_light(at, n, vec3(36.0, 6.0, 48.0), vec3(36.0, 66.0, 48.0))
		+ strip_light(at, n, vec3(-30.0, 2.0, 48.0), vec3(30.0, 2.0, 48.0)));
}

// Shielded floods at the foot of the armour and on each service belt. Every
// lamp lights a cone up the plates, spaced with the column joints.
vec3 flood_light(vec3 at, float across, out float lens) {
	vec3 belts = at.x < 0.0 ? vec3(50.5, 109.5, 163.0) : vec3(88.8, 192.5, 288.5);
	vec3 rise = (at.y - belts) * METRES;
	float h = rise.z > 0.0 ? rise.z : (rise.y > 0.0 ? rise.y : rise.x);
	lens = 0.0;
	if (h < 0.0 || h > 32.0) {
		return vec3(0.0);
	}
	float side = (fract(across / 8.4) - 0.5) * 8.4;
	lens = step(h, 0.34) * step(abs(side), 0.55);
	float spread = 0.75 + 0.34 * h;
	float cone = exp(-side * side / (spread * spread)) * 0.8 + 0.2 * exp(-h * 0.2);
	return vec3(1.0, 0.60, 0.27) * cone * smoothstep(0.0, 0.9, h) * 1.25 / (1.0 + h * h / 45.0);
}

// Inspection lights recessed in the underside, each pooling on its own plates.
vec3 keel_light(vec2 at, out float lens) {
	vec2 cell = at / vec2(12.8, 10.4);
	vec2 id = floor(cell);
	vec2 r = (fract(cell) - 0.5) * vec2(12.8, 10.4);
	float on = step(0.42, kit_hash(id + 3.3));
	float d = dot(r, r);
	lens = on * step(d, 0.12);
	vec3 colour = kit_hash(id + 9.7) > 0.3 ? vec3(1.0, 0.74, 0.46) : vec3(0.50, 0.78, 1.0);
	return colour * on * (5.0 * exp(-d / 5.0) + 2.2 * exp(-d / 24.0));
}

void fragment() {
	vec3 tint = COLOR.rgb * COLOR.rgb;
	float rough = UV.y;
	float tag = floor(UV.x * 0.5) * 2.0;
	float metal = UV.x - tag;
	float distance_to_eye = length(VERTEX);
	RADIANCE = vec4(0.0);
	CLEARCOAT = 0.0;
	CLEARCOAT_ROUGHNESS = 0.0;
	float footprint = max(length(dFdx(local)), length(dFdy(local))) * METRES;
	vec3 view_ray = mat3(INV_VIEW_MATRIX) * -VIEW;
	mat3 to_view = mat3(VIEW_MATRIX);
	vec3 n = face;
	if (dot(to_view * n, NORMAL) < 0.0) {
		n = -n; // Back faces of open sheets.
	}
	float cavity = 1.0;
	vec3 fill = vec3(0.14);
	vec3 practical = vec3(0.0);
	bool lamp = COLOR.a > 0.0;
	bool floors = face.y > 0.95 && abs(local.y) < 1.4 && tag >= 2.0;
	bool apron = tag == 2.0 || tag == 10.0 || floors;
	// Glazing is the only painted finish authored this smooth.
	bool glass = tag == 6.0 && UV.y < 0.25;
	bool plated = tag >= 4.0 || structural;
	if (!lamp) {
		// Aged pigment: blue never falls to a pure primary in shade, and the
		// ceramic is closer to ivory than to sand.
		tint.rg = max(tint.rg, tint.b * vec2(0.09, 0.34));
		if (tag == 8.0) {
			tint = mix(tint, vec3(dot(tint, vec3(0.3, 0.6, 0.1))) * vec3(1.0, 0.985, 0.955), 0.55);
		}
	}
	if (!lamp && glass) {
		// Panes 1.6 m tall, each seated at a slightly different angle.
		vec2 p = vec2(dot(local, axis_u), dot(local, axis_v)) * METRES;
		vec2 pane = vec2(kit_hash(floor(p / 1.6)), kit_hash(floor(p / 1.6) + 7.1)) - 0.5;
		NORMAL = normalize(NORMAL + to_view * (axis_u * pane.x + axis_v * pane.y) * 0.05);
		tint *= 0.45;
		metal = 0.0;
		rough = 0.08;
		SPECULAR = 0.9;
		vec3 seen = surroundings(reflect(view_ray, normalize(NORMAL * to_view)), rough);
		RADIANCE = vec4(OUTPUT_IS_SRGB ? pow(seen, vec3(1.0 / 2.2)) * 0.65 : seen * 2.0, 1.0);
	} else if (!lamp && (plated || apron)) {
		vec2 seams = vec2(dot(local, axis_u), dot(local, axis_v)) * METRES;
		vec2 p = seams;
		vec2 pitch = vec2(6.4, 5.2);
		float jitter = 0.34;
		int atlas = KIT_HULL;
		int finish = tag >= 8.0 ? KIT_CERAMIC : (tag == 4.0 ? KIT_ALLOY : KIT_PAINT);
		if (tag == 0.0) {
			pitch = vec2(5.2, 4.2);
		} else if (face.y > 0.95 && (local.z > 740.0 || local.z < 65.0)) {
			atlas = KIT_DECK;
			pitch = vec2(4.6, 4.0);
		}
		bool marked = tint.r > 0.3 && tint.b < 0.1;
		if (apron) {
			atlas = KIT_DECK;
			finish = KIT_WORN_DECK;
			pitch = vec2(4.6, 4.0);
			jitter = 0.0;
			if (tag != 2.0) {
				// Line up with the removable arrival covers.
				p = (vec2(abs(local.x) - 0.5, local.z - 745.0)) * METRES;
				tint = mix(vec3(0.072, 0.080, 0.092), tint, 0.22);
			} else if (!marked) {
				tint *= 0.86;
			}
		} else if (local.z < 70.0 && local.y > 2.0 && abs(local.x) > 43.0) {
			// Joints follow each tower's taper, so plates narrow with height.
			float shape[7] = local.x < 0.0 ? WEST : EAST;
			float up = local.y - shape[0];
			vec3 axis = vec3(shape[1] + shape[2] * up, 0.0, -16.0);
			vec2 taper = vec2(shape[5], shape[6]) * up / vec2(shape[3], shape[4]) + 1.0;
			vec3 centred = (local - axis) / vec3(mix(1.0, taper.x, 0.8), 1.0, mix(1.0, taper.y, 0.8));
			p.x = dot(centred, axis_u) * METRES;
			if (finish == KIT_CERAMIC) {
				atlas = KIT_ARMOUR;
				pitch = vec2(8.4, 9.6);
				float lens;
				practical = flood_light(local, p.x, lens);
				lamp = lens > 0.5;
			}
		} else if (finish == KIT_CERAMIC) {
			atlas = KIT_ARMOUR;
			pitch = vec2(5.0, 4.0);
		}
		if (structural && face.y < -0.9 && local.y < -6.0) {
			float lens;
			practical = keel_light(local.xz * METRES, lens);
			lamp = lens > 0.5;
			// Pale primer near the fittings keeps the pools readable on navy.
			tint = mix(tint, vec3(0.09, 0.10, 0.11), 0.35);
		}
		KitSurface s = kit_plate(p, pitch, jitter, atlas, finish, tint, footprint, seams, abs(face.y) < 0.8);
		if (apron && marked) {
			s.metal *= 0.3;
			s.rough = max(s.rough, 0.30);
		}
		tint = lamp && face.y < -0.9 ? practical * 0.14 : s.albedo;
		metal = s.metal;
		rough = s.rough;
		cavity = s.cavity;
		NORMAL = normalize(NORMAL + to_view * (axis_u * s.slope.x + axis_v * s.slope.y));
		vec3 ray = reflect(view_ray, normalize(NORMAL * to_view));
		if (apron) {
			ray.y = abs(ray.y);
			vec3 seen = floor_reflection(local, ray, rough) * cavity;
			RADIANCE = vec4(OUTPUT_IS_SRGB ? pow(seen, vec3(1.0 / 2.2)) * 0.65 : seen, 1.0);
			fill = vec3(0.05);
		} else {
			vec3 seen = surroundings(ray, rough) * cavity;
			RADIANCE = vec4(OUTPUT_IS_SRGB ? pow(seen, vec3(1.0 / 2.2)) * 0.65 : seen, 0.84);
		}
	} else if (!lamp && tag == 0.0) {
		// Interiors and loose fittings keep their authored colour with light wear.
		vec4 wear = texture(kit_weather, vec2(dot(local, axis_u), dot(local, axis_v)) * METRES / vec2(3.1, 4.3));
		float dirt = smoothstep(0.45, 0.85, wear.g * 0.6 + wear.r * 0.4);
		tint *= 1.0 - 0.34 * dirt;
		rough = clamp(rough + 0.22 * dirt + 0.22 * (wear.b - 0.5), 0.12, 0.8);
	}
	// The lamp and paint values are linear. Compatibility lights in sRGB.
	float power = lamp && COLOR.a == 0.0 ? 5.0 : COLOR.a * 12.6;
	// UV2 contains diffuse spill from the warm workshops and cool task
	// lights, baked on the same triangles as the fittings. This also keeps
	// the recesses illuminated on renderers with few per-object lights.
	vec3 spill = UV2.x * vec3(2.6, 1.08, 0.36) + UV2.y * vec3(0.6, 1.1, 1.6);
	practical += guide_light(local, normalize(NORMAL * to_view));
	vec3 lit = tint * (power + fill + practical * cavity) + sqrt(tint) * spill * 0.82 * cavity;
	if (OUTPUT_IS_SRGB) {
		tint = pow(tint, vec3(1.0 / 2.2));
		lit = pow(lit, vec3(1.0 / 2.2));
	}
	ALBEDO = tint;
	EMISSION = lit;
	METALLIC = metal;
	ROUGHNESS = rough;
}
