shader_type spatial;
render_mode cull_back, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
// Vashar obsidian: near-black facets that mirror the sky, lit by the plasma at
// the siphon's core and by charge trapped in fractures below the surface.

uniform vec4 body : source_color = vec4(0.115, 0.070, 0.190, 1.0);
uniform vec4 charge : source_color = vec4(0.50, 0.13, 1.0, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.50, 0.82, 1.0);
global uniform float sky_clock;

varying vec3 place;
varying vec3 facet;
varying vec3 eye;

void vertex() {
	place = VERTEX;
	facet = NORMAL;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float fracture(vec3 p) {
	float warp = celestial_noise(p * 4.0);
	float sheet = abs(celestial_noise(p * vec3(9.0, 9.0, 9.0) + warp * 2.4) - 0.5);
	return 1.0 - smoothstep(0.0, 0.085, sheet);
}

void fragment() {
	vec3 normal = normalize(facet);
	vec3 view = normalize(eye - place);
	float reach = length(place);
	vec3 to_core = -place / max(reach, 0.001);

	// The core lights whichever facets turn towards it, so each crystal has a
	// bright inner face and a dark outer one.
	float falloff = 0.115 / (reach * reach + 0.02);
	float lit = max(dot(normal, to_core) * 0.75 + 0.25, 0.0);
	float glint = pow(max(dot(reflect(-view, normal), to_core), 0.0), 18.0);

	// Step the sample point below the surface for parallax inside the crystal.
	vec3 bent = refract(-view, normal, 0.62);
	float veins = fracture(place + bent * 0.035) * 0.65 + fracture(place * 1.7 + bent * 0.11 + 4.0) * 0.35;
	float pulse = 0.5 + 0.5 * sin(reach * 8.0 + sky_clock * 1.5 + COLOR.g * 2.0);
	pulse = 0.25 + 0.75 * pulse * pulse;
	float root = exp(-max(reach - 0.36, 0.0) * 2.1);

	// A few long edges carry the charge outwards; most stay dark.
	float across = min(UV.x, 1.0 - UV.x);
	float edge = 1.0 - smoothstep(0.006, 0.016 + fwidth(UV.x), across);
	edge *= smoothstep(0.52, 0.80, COLOR.r);

	float rim = pow(1.0 - clamp(dot(normal, view), 0.0, 1.0), 4.0);
	vec3 inner = mix(charge.rgb, hot.rgb, root * 0.75);
	ALBEDO = body.rgb * (0.45 + 0.85 * COLOR.r);
	METALLIC = 0.42;
	SPECULAR = 0.75;
	ROUGHNESS = 0.14 + 0.22 * COLOR.g;
	EMISSION = body.rgb * inner * lit * falloff * 7.0
		+ hot.rgb * glint * falloff * 0.55
		+ inner * veins * pulse * (0.05 + 0.85 * root)
		+ inner * edge * pulse * (0.45 + 1.7 * root)
		+ charge.rgb * rim * 0.09;
}
