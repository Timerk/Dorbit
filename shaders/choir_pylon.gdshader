shader_type spatial;
render_mode cull_disabled, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
#include "res://shaders/pulsar.gdshaderinc"
// Sylith pylons: pale ceramic grown rather than built. When a beam sweeps past,
// the fork takes it up and rings of light climb the tines.

uniform vec4 shell : source_color = vec4(0.40, 0.47, 0.50, 1.0);
uniform vec4 voice : source_color = vec4(0.22, 0.95, 0.88, 1.0);
varying vec3 world_place;
varying vec3 local;
varying flat float seed;
varying float collar;

void vertex() {
	seed = INSTANCE_CUSTOM.x;
	local = VERTEX;
	collar = UV2.x;
	if (collar > 0.5) {
		// Collars bob on their own notes.
		VERTEX.y += sin(sky_clock * 0.55 + seed * TAU + VERTEX.y * 9.0) * 0.012;
	}
	world_place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// The fork's own bearing from the star decides when it is struck.
	float struck = pulsar_afterglow(normalize(world_place - star));
	float growth = celestial_noise(vec3(local.xz * 40.0, local.y * 90.0));
	float strata = celestial_noise(vec3(2.0, local.y * 58.0 + growth * 0.8, seed * 9.0));
	float climb = fract(local.y * 3.2 - sky_clock * 0.42 + seed);
	float ring = celestial_bell((climb - 0.5) * 11.0);
	float inlay = smoothstep(0.82, 0.95, celestial_noise(vec3(5.0, local.y * 130.0, 3.0 + seed)));
	vec3 to_star = normalize(star - world_place);
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float back = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	ALBEDO = mix(shell.rgb * (0.52 + 0.62 * strata), vec3(0.05, 0.10, 0.12), collar);
	METALLIC = 0.25;
	ROUGHNESS = 0.34 + 0.25 * growth;
	SPECULAR = 0.6;
	float hum = 0.30 + 1.4 * struck;
	EMISSION = voice.rgb * (ring * 0.65 + inlay * 0.55) * hum * (1.0 - collar)
		+ voice.rgb * collar * (0.35 + 2.4 * struck)
		+ voice.rgb * back * (0.05 + 0.35 * struck) * (0.4 + 0.6 * max(dot(world_normal, to_star), 0.0));
	// Compatibility adds emission after the display transfer, where it looks dimmer.
	EMISSION *= OUTPUT_IS_SRGB ? 2.4 : 1.0;
}
