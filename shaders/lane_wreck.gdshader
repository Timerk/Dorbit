shader_type spatial;
// The bounce term in basalt.gdshaderinc stands in for sky light.
render_mode ambient_light_disabled;

// Torn frigate beside the M1 lane. Vertex colour holds baked occlusion and the
// wear of each plate. The hull crumbles like the rock if a ship flies into it.
#include "res://shaders/basalt.gdshaderinc"

uniform sampler2D plate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 paint : source_color = vec3(0.6, 0.58, 0.54);
uniform float metal = 0.4;
uniform float roughness = 0.6;
uniform vec3 lamp : source_color = vec3(0.0);
uniform float lamp_energy = 0.0;
uniform float plate_size = 17.0;

void vertex() {
	PLACE
}

void fragment() {
	if (crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, fract(floor(grain_point.x * 0.4) * 0.37 + floor(grain_point.z * 0.4) * 0.61), FRAGCOORD.xy)) {
		discard;
	}
	vec3 w = projection(grain_facing);
	vec3 p = grain_point / plate_size;
	vec3 grain = texture(plate, p.zy).rgb * w.x + texture(plate, p.xz).rgb * w.y + texture(plate, p.xy).rgb * w.z;
	vec3 soot = texture(stone_mask, p.xz * 0.23 + p.y * 0.11).rgb;
	float burn = smoothstep(0.55, 0.95, soot.g + 0.35 * (1.0 - COLOR.r));
	vec3 tone = paint * COLOR.rgb * (0.30 + grain * 1.35) * mix(1.0, 0.52, burn);
	ALBEDO = tone;
	METALLIC = metal;
	ROUGHNESS = clamp(roughness + burn * 0.25, 0.2, 1.0);
	SPECULAR = 0.5;
	AO = 0.35 + 0.65 * COLOR.r;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	EMISSION = lamp * lamp_energy + (tone + 0.02) * bounce(mat3(INV_VIEW_MATRIX) * NORMAL, view, COLOR.r) * 0.55;
	FOG = dust(world_point - CAMERA_POSITION_WORLD) * vec4(1.0, 1.0, 1.0, lamp_energy > 0.0 ? 0.35 : 1.0);
}
