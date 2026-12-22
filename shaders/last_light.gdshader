shader_type spatial;
render_mode unshaded;
#include "res://shaders/celestial_noise.gdshaderinc"

// The first view is from slightly below the equator. Roll the bands up and
// away from the evacuation decks, and wrap the jet around a single cyclone.
uniform sampler2D surface_map : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_direction;
varying vec3 direction;

void vertex() {
	direction = normalize(VERTEX);
}

void fragment() {
	vec3 d = normalize(direction);
	vec3 pole = normalize(vec3(-0.4, 0.9, 0.19));
	vec3 eye = normalize(vec3(0.78, 0.25, 0.6));
	vec3 east = normalize(cross(pole, eye));
	vec2 vortex = vec2(dot(d, east), dot(d, cross(eye, east))) * vec2(0.62, 1.0);
	float r = length(vortex) + 1.0 - smoothstep(0.76, 0.94, dot(d, eye));
	float twist = 5.2 * exp(-38.0 * r * r);
	float shear = sin(twist) * vortex.x + (cos(twist) - 1.0) * vortex.y;
	float latitude = dot(pole, d) + shear;
	vec3 weather = d * 5.0 + latitude * vec3(2.0, 7.0, 1.7);
	float billow = celestial_noise(weather) - 0.5;
	float eddy = celestial_noise(weather * 3.8 + billow * 2.4) - 0.5;
	vec2 current = vec2(dot(d, east), latitude);
	float cirrus = texture(surface_map, current * vec2(1.0, 3.0) + billow * 0.1).r;
	float y = latitude + 0.046 * billow + 0.018 * eddy + 0.024 * cirrus;
	float belt = 0.5 + 0.24 * sin(y * 23.0) + 0.15 * sin(y * 58.0 + 1.0)
		+ 0.07 * sin(y * 145.0) + eddy * 0.2 + (cirrus - 0.5) * 0.39;
	vec3 gas = mix(vec3(0.022, 0.086, 0.12), vec3(0.24, 0.55, 0.43), smoothstep(0.2, 0.73, belt));
	gas = mix(gas, vec3(0.94, 0.8, 0.49), smoothstep(0.65, 0.93, belt));
	float wall = r + eddy * 0.012;
	gas = mix(gas, vec3(0.87, 0.4, 0.12) * (0.44 + belt), 1.0 - smoothstep(0.046, 0.073, wall));
	gas += vec3(0.57, 0.44, 0.21) * celestial_bell((wall - 0.073) * 84.0);

	float incidence = dot(d, sun_direction);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.3);
	float day = smoothstep(-0.15, 0.8, incidence);
	vec3 light = gas * (vec3(0.013, 0.027, 0.055) + vec3(0.79, 0.67, 0.53) * day);
	light += vec3(0.35, 0.82, 0.7) * rim * (0.12 + 0.72 * day);
	light += vec3(0.47, 0.19, 0.05) * celestial_bell(incidence * 5.0) * (0.03 + rim);
	// The cold pole hosts a double auroral oval, brighter on the night limb.
	float arc = (latitude + 0.77) + billow * 0.056 + eddy * 0.015;
	float curtain = celestial_bell(arc * 59.0) + 0.6 * celestial_bell((arc + 0.052) * 94.0);
	light += vec3(0.06, 0.88, 0.53) * curtain * (0.33 + cirrus) * (1.0 - day);
	ALBEDO = OUTPUT_IS_SRGB ? pow(light, vec3(1.0 / 2.2)) : light;
}
