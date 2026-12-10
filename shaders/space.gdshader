shader_type sky;
#include "res://shaders/celestial_noise.gdshaderinc"

uniform float reflection_energy : hint_range(1.0, 4.0) = 3.0;
uniform vec4 nebula_cool : source_color = vec4(0.08, 0.24, 0.46, 1.0);
uniform vec4 nebula_warm : source_color = vec4(0.12, 0.38, 0.54, 1.0);
uniform vec4 nebula_light : source_color = vec4(0.22, 0.55, 0.68, 1.0);
uniform vec3 cloud_offset = vec3(5.0, 1.0, 9.0);
uniform sampler2D nebula_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float panorama_rotation = 0.0;
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
uniform vec4 sun_color : source_color = vec4(1.0, 0.87, 0.74, 1.0);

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

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 sun_axis = normalize(sun_direction);
	float sun_angle = max(dot(d, sun_axis), 0.0);
	vec2 uv = vec2(fract(atan(d.x, -d.z) / TAU + 0.5 + panorama_rotation),
		acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec3 painted = texture(nebula_panorama, uv).rgb;
	float seam = 0.5 * (1.0 - smoothstep(0.0, 0.025, min(uv.x, 1.0 - uv.x)));
	painted = mix(painted, texture(nebula_panorama, vec2(1.0 - uv.x, uv.y)).rgb, seam);
	float value = max(painted.r, max(painted.g, painted.b));
	vec3 gas = mix(nebula_cool.rgb, nebula_warm.rgb, smoothstep(0.02, 0.42, value));
	gas /= max(gas.r, max(gas.g, gas.b));
	float poles = smoothstep(0.0, 0.06, min(uv.y, 1.0 - uv.y));
	float corridor = mix(0.24, 1.0, smoothstep(0.12, 0.65, length(d.xy - vec2(0.0, 0.08))));
	vec3 background = vec3(0.002, 0.004, 0.009);
	if (AT_CUBEMAP_PASS) {
		// Filter only broad illumination into the existing radiance cubemap.
		vec3 nebula = gas * pow(value, 1.15) * 0.58 + nebula_light.rgb * pow(value, 2.5) * 0.45;
		COLOR = (background + nebula * poles * corridor) * reflection_energy
			+ sun_color.rgb * pow(sun_angle, 12.0) * 0.15;
	} else {
		float swell = celestial_noise(d * 10.0 + cloud_offset);
		float strands = celestial_noise(d * 47.0 + cloud_offset + vec3(swell * 4.0));
		float dust = smoothstep(0.20, 0.59, abs(strands - 0.4) + swell * 0.37);
		float filaments = celestial_noise(d * 128.0 + cloud_offset);
		vec3 nebula = gas * pow(value, 1.07) * (0.24 + 0.52 * dust)
			+ nebula_light.rgb * pow(value, 1.9) * (0.35 + 0.31 * filaments);
		background += nebula * poles * corridor;
		float disc = smoothstep(0.99961, 0.99974, sun_angle);
		float corona = pow(sun_angle, 1250.0) * (0.55 + strands * 1.35)
			+ pow(sun_angle, 112.0) * 0.25 + pow(sun_angle, 13.0) * 0.07;
		float granules = celestial_noise((d - sun_axis) * 920.0 + cloud_offset);
		vec3 sun = sun_color.rgb * (corona + disc * (1.55 + granules * 0.70))
			+ vec3(1.0, 0.58, 0.25) * disc * (1.0 - smoothstep(0.99976, 0.99997, sun_angle)) * 0.34;
		vec3 starlight = stars(d, 370.0, 0.60, 0.20) * (0.20 + 0.32 * dust)
			+ stars(d, 111.0, 0.94, 0.18) * 1.15;
		float cluster_density = smoothstep(0.60, 0.84, swell);
		starlight += stars(d + cloud_offset * 0.012, 235.0, 0.72, 0.22) * cluster_density * 1.05;
		float galaxy_longitude = panorama_rotation * TAU + 1.28;
		vec3 anchor = normalize(vec3(cos(galaxy_longitude), 0.32, -sin(galaxy_longitude)));
		vec3 distant = galaxy(d, anchor, 0.64) + galaxy(d, -anchor, -0.91) * 0.65;
		COLOR = background * (1.0 - min(corona, 0.65)) + sun + starlight + distant;
	}
}
