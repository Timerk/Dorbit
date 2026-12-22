shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
// Exposed planetary core: slow convection cells under drifting plates of slag.

uniform vec4 melt : source_color = vec4(1.0, 0.27, 0.035, 1.0);
uniform vec4 white_heat : source_color = vec4(1.0, 0.74, 0.34, 1.0);
global uniform float sky_clock;
varying vec3 local;

void vertex() {
	local = normalize(VERTEX);
}

void fragment() {
	float t = sky_clock * 0.02;
	vec3 flow = vec3(celestial_noise(local * 4.0 + t), celestial_noise(local * 4.0 + 11.0 - t), celestial_noise(local * 4.0 + 23.0 + t)) - 0.5;
	vec3 p = local * 11.0 + flow * 3.4;
	float gap = 1.0 - smoothstep(0.0, 0.50, celestial_cells(p));
	float churn = celestial_noise(p * 1.7 + t * 2.0) * 0.5 + celestial_noise(p * 4.9 - t * 3.0) * 0.3 + celestial_noise(p * 12.0) * 0.2;
	float tides = celestial_noise(local * 2.6 + flow + 5.0);
	float heat = clamp(0.28 + tides * 0.34 + gap * 0.24 + (churn - 0.5) * 0.60, 0.0, 1.0);
	vec3 color = mix(vec3(0.50, 0.035, 0.003), melt.rgb, smoothstep(0.16, 0.50, heat));
	color = mix(color, white_heat.rgb, smoothstep(0.50, 0.95, heat));
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = color * (0.75 + 3.4 * heat * heat) * mix(0.62, 1.15, facing);
}
