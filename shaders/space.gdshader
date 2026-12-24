shader_type sky;
#include "res://shaders/celestial_noise.gdshaderinc"
#include "res://shaders/singularity.gdshaderinc"

global uniform float sky_clock;

uniform float reflection_energy : hint_range(1.0, 4.0) = 3.0;
uniform vec3 planet_axis = vec3(0.0, 0.0, -1.0);
uniform float planet_radius = 0.0;
uniform vec4 planet_tint : source_color = vec4(1.0);
uniform vec4 nebula_cool : source_color = vec4(0.08, 0.24, 0.46, 1.0);
uniform vec4 nebula_warm : source_color = vec4(0.12, 0.38, 0.54, 1.0);
uniform vec4 nebula_light : source_color = vec4(0.22, 0.55, 0.68, 1.0);
uniform vec3 cloud_offset = vec3(5.0, 1.0, 9.0);
uniform sampler2D nebula_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform bool yard_glow = false;
uniform bool ash_sky = false;
uniform bool tidal_dust = false;
uniform float panorama_rotation = 0.0;
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
uniform vec4 sun_color : source_color = vec4(1.0, 0.87, 0.74, 1.0);
// Zero where the sector's light comes from something other than a star.
uniform float sun_disc = 1.0;
// Compatibility has no HDR bloom, TAA or volumetric haze to soften the painting's dust
// lanes, so they read as hard cut-outs and the gas reads brighter: it blends in a blurred
// mip for the gas structure and trims the gas brightness (RenderPipeline sets both).
uniform float edge_softness : hint_range(0.0, 1.0) = 0.0;
uniform float nebula_gain = 1.0;
uniform float highlight_reduction : hint_range(0.0, 1.0) = 0.0;

vec3 stars(vec3 d, float scale, float threshold, float size) {
	vec3 p = d * scale;
	vec3 cell = floor(p);
	float seed = celestial_hash(cell);
	vec3 center = 0.20 + 0.60 * vec3(celestial_hash(cell + 13.0),
		celestial_hash(cell + 29.0), celestial_hash(cell + 47.0));
	float radius = length(fract(p) - center);
	float point = 1.0 - smoothstep(size * 0.21, size, radius);
	vec3 temperature = mix(vec3(0.48, 0.68, 1.0), vec3(1.0, 0.81, 0.56),
		celestial_hash(cell + 7.0));
	return temperature * point * smoothstep(threshold, 1.0, seed);
}

vec3 galaxy(vec3 d, vec3 axis, float tilt) {
	if (dot(d, axis) < 0.991) {
		return vec3(0.0);
	}
	vec3 right = normalize(cross(axis, vec3(0, 1, 0)));
	vec2 p = vec2(dot(d, right), dot(d, cross(right, axis)));
	p = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * p * 38.0;
	vec2 disc = p * vec2(0.65, 2.85);
	float r = length(disc);
	float spiral = 0.5 + 0.5 * cos(atan(disc.y, disc.x + 0.00001) * 2.0 - r * 4.4);
	float stars_in_disc = exp(-r * 3.0) * (0.45 + 0.55 * spiral);
	float core = exp(-length(p * vec2(1.6, 2.5)) * 7.0);
	return vec3(0.47, 0.57, 0.86) * stars_in_disc * 0.15 + vec3(1.0, 0.78, 0.53) * core * 0.60;
}

// Ray/sphere intersection in units of planet distance. Keep the terminator
// and a soft atmospheric limb, without baking surface detail into rough metal.
vec3 planet_radiance(vec3 d, vec3 sun_axis, vec3 sky_light) {
	float along = dot(d, planet_axis);
	float depth2 = planet_radius * planet_radius - (1.0 - along * along);
	if (along <= 0.0 || depth2 <= 0.0) {
		return sky_light;
	}
	float depth = sqrt(depth2);
	vec3 normal = normalize((along - depth) * d - planet_axis);
	float daylight = smoothstep(-0.15, 0.85, dot(normal, sun_axis));
	float limb = 1.0 - depth / planet_radius;
	vec3 bounce = planet_tint.rgb * (0.12 + daylight * 2.4 + limb * limb * 1.6);
	return mix(sky_light, bounce, smoothstep(0.0, 0.16, depth / planet_radius));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	// Light from the black hole, and in alpha the sky it leaves visible. The
	// rest of the sky is then painted along the bent direction.
	vec4 hole = vec4(0.0, 0.0, 0.0, 1.0);
	if (hole_scale > 0.0) {
		hole = singularity(d, sky_clock);
	}
	vec3 sun_axis = normalize(sun_direction);
	float sun_angle = max(dot(d, sun_axis), 0.0);
	vec2 uv = vec2(fract(atan(d.x, -d.z) / TAU + 0.5 + panorama_rotation),
		acos(clamp(d.y, -1.0, 1.0)) / PI);
	// Longitude wraps at one turn. Use the short derivative across the seam for mip selection.
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	dx.x -= round(dx.x);
	dy.x -= round(dy.x);
	vec3 painted = textureGrad(nebula_panorama, uv, dx, dy).rgb;
	float seam = 0.5 * (1.0 - smoothstep(0.0, 0.025, min(uv.x, 1.0 - uv.x)));
	// Only the narrow seam blends across longitudes. Keep derivatives above
	// the branch so adjacent fragments always agree on the mip footprint.
	vec2 mirror = vec2(1.0 - uv.x, uv.y);
	if (seam > 0.0) {
		painted = mix(painted, textureGrad(nebula_panorama, mirror, dx * vec2(-1, 1), dy * vec2(-1, 1)).rgb, seam);
	}
	float value = max(painted.r, max(painted.g, painted.b));
	vec3 gas = mix(nebula_cool.rgb, nebula_warm.rgb, smoothstep(0.02, 0.42, value));
	gas /= max(gas.r, max(gas.g, gas.b));
	float poles = smoothstep(0.0, 0.06, min(uv.y, 1.0 - uv.y));
	float corridor = mix(0.24, 1.0, smoothstep(0.12, 0.65, length(d.xy - vec2(0.0, 0.08))));
	vec3 background = vec3(0.002, 0.004, 0.009);
	if (AT_CUBEMAP_PASS) {
		// Concentrate energy in cloud banks so polished surfaces pick up
		// moving streaks of light while rough surfaces integrate the whole sky.
		vec3 banks = mix(nebula_light.rgb, vec3(1.0), 0.28);
		float core = pow(value, 2.6);
		vec3 nebula = gas * pow(value, 1.4) * 0.58 + banks * (2.8 * core / (1.0 + core));
		vec3 radiance = (background + nebula * poles * corridor) * reflection_energy
			+ sun_color.rgb * pow(sun_angle, 32.0) * 0.65;
		COLOR = planet_radiance(d, sun_axis, radiance) * hole.a + hole.rgb * 0.30;
	} else {
		if (edge_softness > 0.0) {
			vec3 soft = textureLod(nebula_panorama, uv, 2.6).rgb;
			if (seam > 0.0) {
				soft = mix(soft, textureLod(nebula_panorama, mirror, 2.6).rgb, seam);
			}
			value = mix(value, max(soft.r, max(soft.g, soft.b)), edge_softness);
		}
		vec3 diffusion = textureLod(nebula_panorama, uv, 4.8).rgb;
		if (seam > 0.0) {
			diffusion = mix(diffusion, textureLod(nebula_panorama, mirror, 4.8).rgb, seam);
		}
		float glow = max(diffusion.r, max(diffusion.g, diffusion.b));
		float swell = celestial_noise(d * 3.6 + cloud_offset);
		float cloud_light = smoothstep(0.16, 0.64, glow * 0.80 + swell * 0.26);
		// The painting carries the dust structure. Preserve its steep edges in the bright clouds.
		float lane = smoothstep(0.02, 0.25, glow - value) * smoothstep(0.19, 0.48, glow);
		float boundary = smoothstep(0.17, 0.50, glow) * (1.0 - smoothstep(0.56, 0.95, value));
		float filaments = max(value - glow, 0.0) * boundary;
		vec3 cold_gas = mix(gas, nebula_light.rgb, 0.48);
		vec3 core_color = mix(nebula_light.rgb, vec3(0.73, 0.81, 0.92), 0.23);
		vec3 nebula = cold_gas * (0.27 * glow + 0.21 * glow * cloud_light);
		nebula += gas * pow(value, 1.29) * (0.24 + 0.31 * cloud_light);
		nebula += core_color * (pow(value, 2.85) * cloud_light * 0.67 + filaments * 0.22);
		nebula *= (1.0 - lane * 0.63) * nebula_gain;
		// Use diffuse brightness so narrow filaments keep their contrast against the gas.
		nebula *= 1.0 - highlight_reduction * smoothstep(0.25, 0.85, glow);
		// Hold back bright gas in the chase view, leaving the sun, stars and
		// cubemap lighting independent of the screen-space composition.
		vec2 aim = (SCREEN_UV - vec2(0.5, 0.54)) * vec2(1.35, 1.0);
		float focus = smoothstep(0.06, 0.48, length(aim));
		background += nebula * poles * corridor * mix(0.52, 1.0, focus);
		if (yard_glow) {
			// A single patch of backlit dust behind the split in the keel.
			float behind = pow(max(dot(d, normalize(vec3(-0.94, 0.38, 0.03))), 0.0), 9.0);
			background = vec3(0.003, 0.003, 0.007) + nebula * poles * (0.43 + 1.29 * behind);
			background += vec3(0.070, 0.024, 0.009) * behind * (0.3 + swell + glow);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			// Preserve the oxide veil opposite the bright end of the yard.
			float haze = smoothstep(0.26, 0.84, glow + 0.65 * swell);
			background += vec3(0.105, 0.027, 0.012) * (0.25 + haze) * (1.0 - behind);
#endif
		}
		if (tidal_dust) {
			background = (ash_sky ? vec3(0.002, 0.002, 0.003) : vec3(0.002, 0.006, 0.014)) + painted * 0.70 * nebula_gain;
		}
		float disc = smoothstep(0.99961, 0.99974, sun_angle);
		float corona = pow(sun_angle, 1250.0) * (0.84 + swell * 0.47)
			+ pow(sun_angle, 112.0) * 0.25 + pow(sun_angle, 13.0) * 0.07;
		corona *= sun_disc;
		disc *= sun_disc;
		float granules = disc > 0.0 ? celestial_noise((d - sun_axis) * 920.0 + cloud_offset) : 0.0;
		vec3 sun = sun_color.rgb * (corona + disc * (1.55 + granules * 0.70))
			+ vec3(1.0, 0.58, 0.25) * disc * (1.0 - smoothstep(0.99976, 0.99997, sun_angle)) * 0.34;
		vec3 starlight = stars(d, 370.0, 0.63, 0.20) * (0.34 - 0.18 * cloud_light)
			+ stars(d, 111.0, 0.94, 0.18) * 1.15;
		float cluster_density = smoothstep(0.59, 0.84, swell);
		if (cluster_density > 0.0) {
			starlight += stars(d + cloud_offset * 0.012, 235.0, 0.72, 0.22) * cluster_density * 1.05;
		}
		if (hole_scale > 0.0) {
			// Stars directly behind the hole smear into a ring too thin to draw cleanly.
			starlight *= smoothstep(0.01, 0.09, length(cross(d, hole_axis)));
		}
		float galaxy_longitude = panorama_rotation * TAU + 1.28;
		vec3 anchor = normalize(vec3(cos(galaxy_longitude), 0.32, -sin(galaxy_longitude)));
		vec3 distant = galaxy(d, anchor, 0.64) + galaxy(d, -anchor, -0.91) * 0.65;
		background = background * (1.0 - min(corona, 0.65)) + sun + starlight + distant;
		COLOR = background * hole.a + hole.rgb;
	}
}
