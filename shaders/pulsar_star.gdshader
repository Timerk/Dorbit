shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
#include "res://shaders/pulsar.gdshaderinc"
// Neutron star: a pinpoint, its corona and gas trapped on the magnetic field.

uniform vec4 ice : source_color = vec4(0.36, 0.95, 0.92, 1.0);
uniform vec4 violet : source_color = vec4(0.42, 0.40, 1.0, 1.0);
varying flat vec2 pole;
varying flat float foreshorten;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 world = MODEL_MATRIX[3].xyz
		+ (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	vec3 beam = pulsar_beam();
	pole = vec2(dot(beam, INV_VIEW_MATRIX[0].xyz), dot(beam, INV_VIEW_MATRIX[1].xyz));
	foreshorten = length(pole);
	pole /= max(foreshorten, 0.001);
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float r = max(length(p), 0.0005);
	vec2 d = p / r;
	float along = dot(d, pole);
	float across = 1.0 - along * along;
	// Dipole field lines satisfy r = L sin^2(theta). Draw a handful of shells,
	// ragged with drifting plasma and thinning out with distance.
	float shell = r / max(across, 0.004);
	float drift = celestial_noise(vec3(d * 3.0, sky_clock * 0.22 - r * 2.0));
	float lines = 0.0;
	for (int i = 0; i < 5; i++) {
		float reach = 0.115 * pow(1.52, float(i)) * (1.0 + 0.05 * sin(sky_clock * 0.7 + float(i) * 2.1));
		float width = 0.030 + 0.012 * float(i);
		float ring = celestial_bell((shell - reach) / (reach * width));
		lines += ring * (0.95 - 0.15 * float(i)) * smoothstep(0.02, 0.28, across);
	}
	lines *= (0.30 + 1.15 * drift * drift) * mix(0.45, 1.0, foreshorten);
	float haze = exp(-shell * 4.4) * smoothstep(0.0, 0.5, across);
	float core = exp(-r * r * 1500.0) * 30.0 + exp(-r * 36.0) * 5.0;
	float corona = exp(-r * 7.0) * (0.50 + 0.55 * drift);
	float fade = 1.0 - smoothstep(0.62, 1.0, r);
	vec3 color = vec3(0.86, 0.98, 1.0) * core + ice.rgb * corona * 0.85;
	color += mix(ice.rgb, violet.rgb, smoothstep(0.12, 0.62, r)) * (lines * 0.85 + haze * 0.34);
	ALBEDO = color * fade;
}
