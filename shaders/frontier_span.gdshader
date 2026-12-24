shader_type spatial;
#include "res://shaders/basalt.gdshaderinc"
#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"

uniform bool solid = false;
varying flat vec3 across;
varying flat vec3 vertical;
void vertex() {
	PLACE
	across = kit_across(NORMAL);
	vertical = kit_up(NORMAL);
}

void fragment() {
	vec2 p = vec2(dot(grain_point, across), dot(grain_point, vertical));
	float stain = texture(kit_weather, p / 18.0).r;
	if (!solid && crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, stain, FRAGCOORD.xy)) {
		discard;
	}
	int tag = int(UV.y + 0.5);
	vec3 paint = COLOR.rgb * COLOR.rgb;
	if (tag == 3) {
		// Let the wet bark turn matte and dark before the shared clearance
		// takes it apart. Bright reflections otherwise outline every surviving pixel.
		float sheen = solid ? 1.0 : smoothstep(36.0, 62.0, distance(world_point, CAMERA_POSITION_WORLD));
		float seam = smoothstep(0.46, 0.88, UV.x);
		float node = smoothstep(0.94, 1.0, UV.x);
		EMISSION = vec3(0.028, 0.94, 0.72) * (seam * 0.44 + node * 1.75) * (0.25 + stain) * sheen;
		paint *= (0.49 + 1.07 * stain) * mix(0.35, 1.0, sheen);
		AO = clamp(0.24 + COLOR.g * 1.95, 0.0, 1.0);
		ROUGHNESS = mix(0.87, 0.37, sheen);
		SPECULAR = 0.5 * sheen;
		METALLIC = 0.27;
	} else if (tag == 2) {
		EMISSION = paint * 1.7;
	} else {
		float pixel = max(length(dFdx(grain_point)), length(dFdy(grain_point)));
		KitSurface plate = kit_plate(p, vec2(12.0, 8.5), 0.63, tag == 0 ? KIT_ARMOUR : KIT_HULL,
			tag == 0 ? KIT_CERAMIC : KIT_ALLOY, paint, pixel, p, true);
		paint = plate.albedo * (0.58 + stain * 0.68);
		ROUGHNESS = plate.rough;
		METALLIC = plate.metal;
		AO = plate.cavity;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX * (across * plate.slope.x + vertical * plate.slope.y));
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	paint = sqrt(paint);
#endif
	ALBEDO = paint;
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
