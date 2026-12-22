// A black hole seen from far outside. Light paths around it are solved once on
// the CPU (Singularity.orbit_map), so one lookup per disc image replaces a ray march.
// Lengths are in Schwarzschild radii. Follow each path back from the camera by its
// angle phi around the hole: 0 faces the camera and an unbent ray leaves at PI.

uniform vec3 hole_axis = vec3(0.0, 0.0, -1.0);
// Angular size of one Schwarzschild radius, in radians. Zero switches the hole off.
uniform float hole_scale = 0.0;
uniform vec3 disc_normal = vec3(0.0, 1.0, 0.0);
uniform sampler2D orbit_map : filter_linear, repeat_disable;
uniform vec4 disc_core : source_color = vec4(1.0, 0.86, 0.66, 1.0);
uniform vec4 disc_body : source_color = vec4(1.0, 0.36, 0.30, 1.0);
uniform vec4 disc_edge : source_color = vec4(0.55, 0.12, 0.78, 1.0);
uniform float disc_energy = 1.0;

const float HOLE_CRITICAL = 2.598076;
const float HOLE_REACH = 18.0;
const float DISC_INNER = 2.75;
const float DISC_OUTER = 13.5;

// Inverse radius, its slope along phi and the angle at which the path escapes.
vec4 hole_orbit(float impact, float phi) {
	float x = impact < HOLE_CRITICAL
		? 0.25 * (1.0 - sqrt(max(1.0 - impact / HOLE_CRITICAL, 0.0)))
		: 0.25 + 0.75 * sqrt(min((impact - HOLE_CRITICAL) / (HOLE_REACH - HOLE_CRITICAL), 1.0));
	vec2 size = vec2(textureSize(orbit_map, 0));
	return textureLod(orbit_map, (vec2(x, phi / TAU) * (size - 1.0) + 0.5) / size, 0.0);
}

float disc_gas(vec3 p, float radius, float turn, float grain) {
	// Shear winds the gas into arcs. Sample a cylinder so the pattern has no seam.
	float c = cos(turn);
	float s = sin(turn);
	vec2 q = mat2(vec2(c, s), vec2(-s, c)) * p.xy;
	float broad = celestial_noise(vec3(q * 2.3, radius * 0.55));
	float bands = celestial_noise(vec3(q * 5.6 + 7.0, radius * 1.5 + broad * 3.6));
	float threads = celestial_noise(vec3(q * 14.0 + 19.0, radius * 4.0 + bands * 4.6));
	float sparks = celestial_noise(vec3(q * 36.0 + 3.0, radius * 11.0 + threads * 4.0));
	return broad * 0.36 + bands * 0.32 + threads * 0.21 + mix(0.5, sparks, grain) * 0.11;
}

// Emission in rgb and coverage in alpha where a path crosses the disc plane.
vec4 disc_light(float impact, float phi, vec3 across, float clock, float grain) {
	if (phi >= TAU) {
		return vec4(0.0);
	}
	vec4 orbit = hole_orbit(impact, phi);
	if (orbit.x < 1.0 / DISC_OUTER || orbit.x > 1.0 / DISC_INNER) {
		return vec4(0.0);
	}
	float radius = 1.0 / orbit.x;
	vec3 outward = -hole_axis * cos(phi) + across * sin(phi);
	vec3 around = hole_axis * sin(phi) + across * cos(phi);
	vec3 side = normalize(cross(disc_normal, hole_axis));
	vec3 depth = cross(side, disc_normal);
	vec3 p = vec3(dot(outward, side), dot(outward, depth), 0.0);

	// Two phases of the same flow cross-fade before either one winds up tightly.
	float rate = 2.4 * pow(radius, -1.5);
	float swirl = 5.2 * log(radius);
	float cycle = clock / 46.0;
	float phase = fract(cycle);
	float gas = mix(disc_gas(p, radius, swirl - rate * phase * 46.0, grain),
		disc_gas(p + 3.7, radius, swirl - rate * fract(cycle + 0.5) * 46.0, grain),
		abs(phase * 2.0 - 1.0));

	float span = (radius - DISC_INNER) / (DISC_OUTER - DISC_INNER);
	float inner_rim = smoothstep(0.0, 0.045, span);
	float outer_rim = 1.0 - smoothstep(0.42, 1.0, span + (gas - 0.5) * 0.55);
	float density = smoothstep(0.33, 0.66, gas + 0.09 * (1.0 - span));
	float coverage = inner_rim * outer_rim * mix(0.10, 1.0, density);

	// Orbiting gas brightens and whitens on the side moving towards the pilot.
	float speed = sqrt(0.5 / (radius - 1.0));
	vec3 flight = normalize(outward * orbit.y / orbit.x - around);
	float shift = sqrt(1.0 - speed * speed) / (1.0 - speed * dot(cross(disc_normal, outward), flight));
	shift *= sqrt(1.0 - 1.0 / radius);
	float heat = pow(DISC_INNER / radius, 1.35) * pow(shift, 1.4);
	vec3 color = mix(disc_edge.rgb, disc_body.rgb, smoothstep(0.04, 0.34, heat));
	color = mix(color, disc_core.rgb, smoothstep(0.26, 0.92, heat));
	float glow = (0.07 + 2.3 * heat * heat + 0.62 * heat) * mix(0.22, 1.35, density * density);
	return vec4(color * glow * pow(shift, 1.5) * disc_energy * coverage, clamp(coverage * 0.94, 0.0, 1.0));
}

// Light from the hole itself, with the share of the sky behind it in alpha.
// `d` returns the direction in which that background light originally travelled.
vec4 singularity(inout vec3 d, float clock) {
	float along = dot(d, hole_axis);
	vec3 across = d - hole_axis * along;
	float width = length(across);
	across /= max(width, 0.00001);
	float theta = atan(width, along);
	float impact = 2.0 * tan(min(theta, 3.0) * 0.5) / hole_scale;
	float edge = max(fwidth(impact), 0.0001);
	float open = smoothstep(HOLE_CRITICAL - edge, HOLE_CRITICAL + edge, impact);

	// Strong field from the solved paths, then the weak-field series. The
	// window returns the far sky to its painted position.
	float bend = 2.0 / impact + 2.945 / (impact * impact);
	if (impact < HOLE_REACH) {
		bend = hole_orbit(max(impact, HOLE_CRITICAL + 0.002), 0.0).z - PI;
	}
	bend *= 1.0 - smoothstep(9.0, 34.0, impact);
	d = hole_axis * cos(theta - bend) + across * sin(theta - bend);

	vec3 light = vec3(0.0);
	float clear = open;
	if (impact < HOLE_REACH) {
		float tilt = dot(disc_normal, hole_axis);
		float phi = atan(tilt, dot(disc_normal, across));
		phi += phi < 0.0 ? PI : 0.0;
		// Drop detail finer than a pixel, which would crawl without antialiasing.
		float grain = 1.0 - smoothstep(0.012, 0.042, edge);
		vec4 front = disc_light(impact, phi, across, clock, grain);
		vec4 back = disc_light(impact, phi + PI, across, clock, grain);
		light = front.rgb + (1.0 - front.a) * back.rgb;
		clear = (1.0 - front.a) * (1.0 - back.a) * open;
		// Higher images pile up into a hairline just outside the shadow.
		float ring = exp(-abs(impact - HOLE_CRITICAL - 0.03) / max(0.022, edge));
		light += disc_core.rgb * ring * 1.6 * disc_energy * (1.0 - front.a);
	}
	// Hot gas scatters a soft halo above and below the disc.
	float halo = exp(-max(impact - HOLE_CRITICAL, 0.0) * 0.42) * open;
	light += (disc_body.rgb * 0.16 * halo + disc_edge.rgb * 0.05 * exp(-impact * 0.13) * open) * disc_energy;
	return vec4(light, clear);
}
