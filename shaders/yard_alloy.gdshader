shader_type spatial;

// One surface from the keel out to the loose swarf. Paint is sqrt(linear).
// UV holds accessibility and edge exposure. UV2 holds deposited ash and heat.
#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"
#include "res://shaders/clearance.gdshaderinc"

varying vec3 local;
varying vec3 world_point;
varying flat vec3 across;
varying flat vec3 up;

void vertex() {
	local = VERTEX * length(MODEL_MATRIX[0].xyz);
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	across = kit_across(NORMAL);
	up = kit_up(NORMAL);
}

void fragment() {
	vec2 p = vec2(dot(local, across), dot(local, up));
	vec4 grit = texture(kit_weather, p / vec2(15.0, 22.0));
	vec3 delta = world_point - CAMERA_POSITION_WORLD;
	if (crumbled(delta, CAMERA_POSITION_WORLD, grit.r, FRAGCOORD.xy)) {
		discard;
	}
	vec3 paint = COLOR.rgb * COLOR.rgb;
	float footprint = max(length(dFdx(local)), length(dFdy(local)));
	float range_m = length(delta);
	float access = UV.x;
	float ash = UV2.x;
	float rim = UV.y;
	// Baked spill from ruptured coolant lines and cutting torches.
	vec3 light = vec3(1.0, 0.19, 0.028) * UV2.y * (0.28 + 1.6 * paint.r) * (0.3 + grit.r);
	float metal = 0.26;
	float rough = 0.75;
	if (UV2.y > 0.25) {
		light = paint * (UV2.y > 0.75 ? 3.25 : 1.35);
		paint *= 0.08;
	} else if (range_m < 1450.0) {
		bool coated = paint.r > paint.b * 1.7;
		KitSurface s = kit_plate(p + 71.0, vec2(5.5, 3.8), 0.25,
			coated ? KIT_ARMOUR : KIT_HULL, coated ? KIT_PAINT : KIT_ALLOY, paint, footprint, p, true);
		float grain = grit.r * 0.72 + grit.b * 0.28;
		float rust = smoothstep(0.57, 0.84, grain + ash * 0.33 + (1.0 - s.cavity) * 0.36);
		float nick = smoothstep(0.79, 1.06, rim * 0.56 + grit.g * 0.72);
		vec3 oxide = vec3(0.106, 0.035, 0.014) * (0.32 + grain);
		paint = mix(s.albedo, oxide, rust * 0.82);
		paint = mix(paint, vec3(0.226, 0.173, 0.132), ash * grit.r * 0.64);
		paint = mix(paint, vec3(0.31, 0.29, 0.26), nick * 0.67);
		metal = mix(s.metal * (1.0 - rust) * (1.0 - ash), 0.76, nick);
		rough = mix(s.rough, 0.91, max(rust, ash));
		access *= mix(0.25, 1.0, s.cavity);
		mat3 axes = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
		NORMAL = normalize(NORMAL + normalize(axes * across) * s.slope.x + normalize(axes * up) * s.slope.y);
	}
	// Fire has taken most of the paint. Leave some oxide and interrupted markings.
	paint = mix(paint, vec3(dot(paint, vec3(0.25, 0.57, 0.18))), 0.23);
	paint *= mix(0.10, 0.78, access) * (0.55 + grit.g * 0.68);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	paint = pow(paint, vec3(0.4545));
	light = pow(light, vec3(0.4545));
#endif
	ALBEDO = paint;
	EMISSION = light;
	ROUGHNESS = clamp(rough, 0.35, 0.96);
	METALLIC = metal;
	AO = access;
	AO_LIGHT_AFFECT = 0.28;
	FOG = vec4(vec3(0.050, 0.015, 0.008), 0.78 * smoothstep(260.0, 2600.0, range_m));
}
