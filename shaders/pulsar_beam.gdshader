shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
#include "res://shaders/pulsar.gdshaderinc"
// One pole's beam. A unit card (x across, y from 0 at the star to 1) turns about
// the beam to face the pilot, so the cone never shows an edge.

uniform float pole = 1.0;
uniform float reach = 5200.0;
uniform float spread = 0.13;
uniform vec4 ice : source_color = vec4(0.36, 0.95, 0.92, 1.0);
varying float aim;
varying float along;

void vertex() {
	vec3 beam = pulsar_beam() * pole;
	float span = UV.y * reach;
	vec3 center = star + beam * span;
	vec3 view = normalize(CAMERA_POSITION_WORLD - center);
	vec3 side = cross(beam, view);
	// Looking down the beam its card would twist; it fades out before that.
	aim = length(side);
	side /= max(aim, 0.001);
	vec3 world = center + side * VERTEX.x * 2.0 * (14.0 + span * spread);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	along = UV.y;
}

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float flow = celestial_noise(vec3(x * 2.6, along * 9.0 - sky_clock * 0.55, pole * 4.0));
	float fibre = celestial_noise(vec3(x * 11.0, along * 3.0 - sky_clock * 0.35, 8.0 + pole));
	float sheath = exp(-x * x * 9.0);
	float spine = exp(-x * x * 70.0);
	float fall = (1.0 - smoothstep(0.35, 1.0, along)) * exp(-along * 2.0);
	float light = sheath * (0.16 + 0.95 * flow * fibre) + spine * (0.05 + 0.38 * fibre) * exp(-along * 3.0) + spine * exp(-along * 26.0) * 1.6;
	light *= fall * smoothstep(0.10, 0.45, aim) * (1.0 - smoothstep(0.82, 1.0, abs(x)));
	ALBEDO = mix(ice.rgb, vec3(0.80, 1.0, 1.0), spine * exp(-along * 4.0)) * light * 1.55;
}
