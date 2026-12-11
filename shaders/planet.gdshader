shader_type spatial;
render_mode unshaded;
#include "res://shaders/celestial_noise.gdshaderinc"

varying vec3 local_position;
uniform sampler2D surface_map : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 surface_tint : source_color = vec4(1.0);
uniform float surface_desaturation = 0.0;
uniform float surface_rotation = 0.0;
uniform vec4 atmosphere_color : source_color = vec4(0.15, 0.48, 0.85, 1.0);
uniform float settlement_amount = 1.0;
uniform float mining_amount = 0.0;
uniform float terrain_seed = 0.0;
uniform float war_damage = 0.0;
uniform float water_amount = 0.0;
uniform float cloud_amount = 0.0;
uniform float volcanic_amount = 0.0;
uniform float night_exposure = 1.0;
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);

void vertex() {
	local_position = VERTEX;
}

float cloud_cover(vec3 direction, vec3 seed, float detail) {
	vec3 latitudes = direction * vec3(7.5, 14.0, 7.5);
	float shear = celestial_noise(direction * 4.1 + seed) - 0.5;
	vec3 weather = latitudes + seed + vec3(shear * 4.7, shear * 2.4, -shear * 3.9);
	float vapor = celestial_noise(weather) * 0.68
		+ celestial_noise(weather * 2.19 + vec3(2.1, 3.7, 5.0)) * 0.24
		+ celestial_noise(weather * 5.1) * 0.13;
	if (detail > 0.0) {
		vec3 billows = direction * vec3(78.0, 110.0, 78.0) + vec3(shear * 4.0, 0.0, -shear * 3.0);
		float wisps = celestial_noise(billows + seed) + 0.45 * celestial_noise(billows * 2.13);
		vapor += (wisps - 0.725) * 0.24 * detail;
	}
	return smoothstep(0.45 + 0.02 * detail, 0.71 - 0.04 * detail, vapor);
}

vec3 srgb_to_linear(vec3 color) {
	return mix(color / 12.92, pow((color + 0.055) / 1.055, vec3(2.4)),
		step(vec3(0.04045), color));
}

vec3 linear_to_srgb(vec3 color) {
	return mix(color * 12.92, 1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055,
		step(vec3(0.0031308), color));
}

void fragment() {
	vec3 d = normalize(local_position);
	vec2 uv = vec2(fract(atan(d.x, d.z) / TAU + 0.5 + surface_rotation),
		acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec2 mirror = vec2(1.0 - uv.x, uv.y);
	vec3 painted = texture(surface_map, uv).rgb;
	float seam = 0.5 * (1.0 - smoothstep(0.0, 0.018, min(uv.x, 1.0 - uv.x)));
	painted = mix(painted, texture(surface_map, mirror).rgb, seam);
	// A coarser mip hides the compression blocks in land/water classification and preserves coastlines.
	vec3 mask = mix(textureLod(surface_map, uv, 2.8).rgb, textureLod(surface_map, mirror, 2.8).rgb, seam);
	if (water_amount == 1.0) {
		// Recover fine detail in the bright, low-saturation cloud cover baked into the colony map.
		vec3 filtered = mix(textureLod(surface_map, uv, 1.65).rgb, textureLod(surface_map, mirror, 1.65).rgb, seam);
		float minimum = min(mask.r, min(mask.g, mask.b));
		float chroma = max(mask.r, max(mask.g, mask.b)) - minimum;
		float cloud_highlights = smoothstep(0.26, 0.65, minimum) * (1.0 - smoothstep(0.06, 0.27, chroma));
		painted = max(vec3(0.0), painted + (painted - filtered) * cloud_highlights * 0.72);
	}
	vec3 camera_offset = CAMERA_POSITION_WORLD - NODE_POSITION_WORLD;
	float planet_distance = length(camera_offset) / length(local_position);
	float near_view = 1.0 - smoothstep(2.6, 3.9, planet_distance);
	vec3 seed = vec3(terrain_seed, terrain_seed * 0.57, terrain_seed * 1.71);
	float shelves = celestial_noise(d * 25.0 + seed);
	float ridges = 1.0 - abs(celestial_noise(d * 106.0 + seed) * 2.0 - 1.0);
	float water = smoothstep(0.006, 0.072, mask.b - mask.r) *
		smoothstep(-0.045, 0.045, mask.g - mask.r) * water_amount;
	float land = smoothstep(-0.036, 0.069, mask.r - mask.b) * (1.0 - water);
	// Keep the large impact marks while suppressing the high-contrast baked grid on approach.
	float soften = near_view * mix(0.85, 0.23 + 0.64 * (1.0 - water), water_amount);
	painted = mix(painted, mask, soften);
	vec3 surface = mix(painted, vec3(dot(painted, vec3(0.2126, 0.7152, 0.0722))),
		surface_desaturation) * surface_tint.rgb;
	surface *= mix(0.77 + shelves * 0.27 + ridges * 0.23, 1.0, water);
	surface = mix(surface, surface * vec3(0.63, 1.28, 1.21),
		water * smoothstep(0.22, 0.74, shelves) * 0.4);

	// The pit stays aligned with the orbital extraction stream endpoint.
	float pit = length((d.xy - vec2(-0.12, 0.08)) * vec2(1.0, 1.4));
	pit += (ridges - 0.5) * 0.012;
	float excavation = (1.0 - smoothstep(0.11, 0.125, pit)) * step(0.0, d.z) * mining_amount;
	float terraces = smoothstep(0.1, 0.4, fract(pit * 155.0));
	surface = mix(surface, surface * (0.35 + terraces * 0.36), excavation);

	float lit = dot(d, sun_direction);
	float daylight = smoothstep(-0.095, 0.78, lit);
	float night = 1.0 - smoothstep(-0.18, 0.14, lit);
	vec3 view_direction = normalize(camera_offset - local_position);
	float facing = max(dot(d, view_direction), 0.0);
	vec3 half_vector = normalize(sun_direction + view_direction);
	float mirroring = max(dot(d, half_vector), 0.0);
	float glint = (0.32 * pow(mirroring, 22.0) + 1.15 * pow(mirroring, 85.0)) * water * daylight;

	float clouds = 0.0;
	float cloud_shadow = 0.0;
	float cloud_edge = 0.0;
	if (cloud_amount > 0.0) {
		float footprint = max(length(dFdx(d)), length(dFdy(d)));
		float cloud_detail = step(1.0, water_amount) * (1.0 - smoothstep(0.007, 0.018, footprint));
		float overhead = cloud_cover(d, seed, cloud_detail);
		vec3 along_sun = sun_direction - d * lit;
		vec3 shadow_ray = normalize(d + along_sun * (0.037 / max(0.27, lit + 0.19)));
		float shifted = cloud_cover(shadow_ray, seed, 0.0);
		clouds = overhead * cloud_amount;
		cloud_shadow = shifted * cloud_amount * daylight;
		cloud_edge = max(overhead - shifted, 0.0) * cloud_amount;
	}

	float fissure = smoothstep(0.92, 0.995, ridges) * smoothstep(0.56, 0.86, shelves);
	vec3 lava = vec3(1.15, 0.26, 0.034) * fissure * volcanic_amount * (0.15 + 0.85 * night);

	vec3 ground = surface * (0.072 + 1.0 * daylight) * (1.0 - 0.62 * cloud_shadow);
	ground += lava + vec3(0.90, 0.94, 1.0) * glint * (1.0 - 0.82 * cloud_shadow);
	vec3 cloud_light = mix(atmosphere_color.rgb * 0.080, vec3(0.65, 0.76, 0.89), daylight);
	cloud_light += vec3(1.0, 0.78, 0.63) * cloud_edge * daylight * 0.51;
	float rim = pow(1.0 - facing, 4.0);
	float twilight = exp(-abs(lit + 0.035) * 9.0);
	vec3 scattering = mix(atmosphere_color.rgb, vec3(0.91, 0.37, 0.13), twilight * 0.51);
	float cloud_opacity = min(clouds * 1.28, 1.0);
	vec3 day_color = mix(ground, cloud_light, cloud_opacity)
		+ scattering * rim * (0.045 + 0.61 * daylight + 0.28 * twilight);

	// Compute faint reflected light and the limb in linear space on both renderers.
	vec3 linear_surface = OUTPUT_IS_SRGB ? srgb_to_linear(surface) : surface;
	vec3 linear_air = OUTPUT_IS_SRGB ? srgb_to_linear(atmosphere_color.rgb) : atmosphere_color.rgb;
	vec3 indirect_floor = vec3(0.0012, 0.0018, 0.0026);
	vec3 earthshine = indirect_floor + linear_surface * vec3(0.062, 0.072, 0.084);
	vec3 night_cloud = indirect_floor + linear_air * 0.08;
	vec3 night_color = mix(earthshine + lava, night_cloud, cloud_opacity)
		+ linear_air * rim * (0.045 + 0.16 * twilight);
	vec3 planet_color = mix(day_color, OUTPUT_IS_SRGB ? linear_to_srgb(night_color) : night_color, night);

	if (night_exposure < 1.0 || settlement_amount > 0.0) {
		vec3 linear_color = OUTPUT_IS_SRGB ? srgb_to_linear(planet_color) : planet_color;
		linear_color *= mix(night_exposure, 1.0, smoothstep(-0.14, 0.15, lit));
		// Fade the settlements into the darker half of twilight.
		float city_visibility = 1.0 - smoothstep(-0.25, -0.10, lit);
		city_visibility *= 1.0 - smoothstep(0.018, 0.045, dot(linear_color, vec3(0.2126, 0.7152, 0.0722)));
		if (settlement_amount > 0.0 && city_visibility > 0.0) {
			float settlements = celestial_noise(d * 26.0 + seed) * 0.74 + shelves * 0.26;
			float inhabited = smoothstep(0.49, 0.74, settlements);
			float windows = smoothstep(0.54, 0.85, celestial_noise(d * 232.0 + seed));
			float streets = 1.0 - smoothstep(0.011, 0.047, abs(celestial_noise(d * 73.0 + seed) - 0.48));
			float survival = smoothstep(0.034, 0.16, max(painted.r, max(painted.g, painted.b)));
			float cities = inhabited * land * settlement_amount * mix(1.0, survival, war_damage);
			linear_color += vec3(1.0, 0.47, 0.13) * cities * city_visibility * (1.0 - excavation)
				* (windows * 1.48 + streets * 0.37 + 0.051) * (1.0 - cloud_opacity);
		}
		planet_color = OUTPUT_IS_SRGB ? linear_to_srgb(linear_color) : linear_color;
	}
	ALBEDO = planet_color;
}
