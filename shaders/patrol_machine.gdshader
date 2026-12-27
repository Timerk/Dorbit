shader_type spatial;
render_mode ambient_light_disabled;

// The clamp cutter and the broken hauler. COLOR stores sqrt(linear paint) and
// baked occlusion. UV stores light from their own lamps and the finish:
// 0 paint, 1 bare alloy, 2 lamp, 3 dark interior.
#include "res://shaders/sandstone.gdshaderinc"
#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"

uniform vec2 pitch = vec2(3.4, 2.8);
uniform float age = 0.35;
uniform float lamp_energy = 3.4;

varying vec3 local;
varying flat vec3 face;
varying flat vec3 axis_u;
varying flat vec3 axis_v;

void vertex() {
	PLACE
	local = VERTEX * place_size.x;
	face = NORMAL;
	axis_u = kit_across(NORMAL);
	axis_v = kit_up(NORMAL);
}

void fragment() {
	vec2 p = vec2(dot(local, axis_u), dot(local, axis_v));
	vec4 rust = texture(kit_weather, p / vec2(11.0, 15.0) + 0.17);
	if (crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, rust.r, FRAGCOORD.xy)) {
		discard;
	}
	float footprint = max(length(dFdx(local)), length(dFdy(local)));
	int tag = int(UV.y + 0.5);
	vec3 paint = COLOR.rgb * COLOR.rgb;
	float open = COLOR.a;
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 n = normalize(axes * face);
	vec3 emission = vec3(0.0);
	float metal = 0.0;
	float rough = 0.7;
	if (tag == 2) {
		emission = paint * lamp_energy;
		paint *= 0.05;
	} else {
		if (tag == 3) {
			paint *= 0.6 + 0.8 * rust.r;
		} else {
			bool alloy = tag == 1;
			float bright = max(paint.r, max(paint.g, paint.b));
			KitSurface s = kit_plate(p + 40.0, pitch, 0.34, alloy ? KIT_HULL : KIT_ARMOUR, alloy ? KIT_ALLOY : (bright > 0.4 ? KIT_CERAMIC : KIT_PAINT),
				paint, footprint, p, abs(face.y) < 0.8);
			paint = s.albedo;
			metal = s.metal;
			rough = s.rough;
			open *= mix(1.0, s.cavity, 0.8);
			n = normalize(n + normalize(axes * axis_u) * s.slope.x + normalize(axes * axis_v) * s.slope.y);
		}
		// Rust creeps out of the corners, and sand settles on what faces up.
		float creep = smoothstep(0.62 - age * 0.5, 0.92 - age * 0.3, rust.r * 0.55 + rust.g * 0.25 + (1.0 - COLOR.a) * 0.55);
		paint = mix(paint, vec3(0.120, 0.047, 0.020) * (0.5 + rust.b * 1.2), creep * (0.45 + age * 0.5));
		metal *= 1.0 - creep * 0.9;
		rough = mix(rough, 0.90, creep);
		float sand = smoothstep(0.5, 0.95, n.y) * (0.25 + 0.55 * rust.r);
		paint = mix(paint, vec3(0.210, 0.132, 0.076), sand);
		metal *= 1.0 - sand;
		rough = mix(rough, 0.95, sand);
		// Light from its own lamps, baked with the occlusion.
		emission = (paint + 0.01) * vec3(1.0, 0.66, 0.36) * UV.x * lamp_energy * 0.75;
	}
	NORMAL = normalize(mat3(VIEW_MATRIX) * n);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	emission += (paint + 0.004) * bounce(n, view, open);
	paint *= mix(0.35, 1.0, COLOR.a);
	ALBEDO = encoded(paint);
	EMISSION = encoded(emission);
	METALLIC = metal * 0.85;
	ROUGHNESS = clamp(rough, 0.25, 0.97);
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.35;
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
