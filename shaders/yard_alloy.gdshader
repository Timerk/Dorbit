shader_type spatial;

// One surface from the keel out to the loose swarf. Paint is sqrt(linear).
// UV holds accessibility and exposed edges. UV2 packs liner type, ash and heat.
#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"
#include "res://shaders/clearance.gdshaderinc"

uniform bool physical = false;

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
	bool liner = UV2.x > 1.5;
	float angle = 0.0;
	if (liner) {
		angle = atan(local.z, local.y);
		p = vec2(local.x, angle * 20.0);
	}
	vec4 grit = texture(kit_weather, p / vec2(15.0, 22.0));
	vec3 delta = world_point - CAMERA_POSITION_WORLD;
	if (!physical && crumbled(delta, CAMERA_POSITION_WORLD, grit.r, FRAGCOORD.xy)) {
		discard;
	}
	vec3 paint = COLOR.rgb * COLOR.rgb;
	float footprint = max(length(dFdx(local)), length(dFdy(local)));
	float range_m = length(delta);
	float access = UV.x;
	float ash = mod(UV2.x, 2.0);
	float rim = UV.y;
	vec3 light = vec3(1.0, 0.19, 0.028) * UV2.y * (0.28 + 1.6 * paint.r) * (0.3 + grit.r);
	float metal = 0.53;
	float rough = 0.51;
	float grain = grit.r * 0.72 + grit.b * 0.28;
	mat3 axes = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
	if (UV2.y > 0.25) {
		// Broken oxide crust cools first along exposed edges of each cut.
		float heat = smoothstep(0.24, 0.74, grain - 0.28 * rim);
		light = paint * (UV2.y > 0.75 ? 0.13 + 1.62 * heat : 1.35);
		paint *= 0.08;
	} else if (liner) {
		// Channels follow the expansion of the nozzle rather than the plate grid.
		float channel = angle * 168.0;
		float detail = 1.0 - smoothstep(0.9, 3.7, fwidth(channel));
		float groove = pow(0.5 + 0.5 * cos(channel), 4.0) * detail;
		float spread = local.x / max(length(MODEL_MATRIX[0].xyz), 0.1);
		float zone = (spread + 3.0 * grain) * 0.235;
		vec3 oxide = mix(vec3(0.46, 0.32, 0.17), vec3(0.21, 0.14, 0.35), smoothstep(0.2, 1.8, zone));
		oxide = mix(oxide, vec3(0.076, 0.21, 0.43), smoothstep(1.8, 3.6, zone));
		paint = mix(paint, oxide, 0.78 * (1.0 - smoothstep(3.1, 6.3, zone)));
		paint *= (0.71 + 0.53 * grain) * (1.0 - 0.42 * groove);
		vec3 tangent = normalize(axes * vec3(0.0, -sin(angle), cos(angle)));
		NORMAL = normalize(NORMAL + tangent * (0.09 * detail * sin(channel)));
		metal = 0.79;
		rough = 0.20 + 0.21 * grit.g + 0.18 * groove;
	} else if (range_m < 1900.0) {
		float detail = 1.0 - smoothstep(1280.0, 1900.0, range_m);
		vec3 base = paint;
		bool coated = paint.r > 0.56 || paint.r > paint.b * 1.7;
		KitSurface s = kit_plate(p + 71.0, vec2(22.0, 16.0), 0.31,
			coated ? KIT_ARMOUR : KIT_HULL, coated ? KIT_PAINT : KIT_ALLOY, paint, footprint, p, true);
		float rust = smoothstep(0.81, 1.04, grain + ash * 0.23 + (1.0 - s.cavity) * 0.38 + grit.g * 0.12);
		float nick = smoothstep(0.89, 1.14, rim * 0.52 + grit.g * 0.63 + s.bare * 0.55);
		vec3 oxide = vec3(0.14, 0.044, 0.016) * (0.32 + grain);
		paint = mix(s.albedo, oxide, rust * 0.86);
		paint = mix(paint, vec3(0.15, 0.17, 0.20), ash * grit.r * 0.35);
		paint = mix(paint, vec3(0.54, 0.65, 0.76), nick * 0.83);
		metal = mix(s.metal * (1.0 - rust * 0.86), 0.78, nick);
		rough = mix(mix(s.rough * 0.91, 0.78, rust), 0.29, nick);
		paint = mix(base, paint, detail);
		rough = mix(0.51, rough, detail);
		metal = mix(0.53, metal, detail);
		access *= mix(1.0, mix(0.42, 1.0, s.cavity), detail);
		NORMAL = normalize(NORMAL + detail * (normalize(axes * across) * s.slope.x + normalize(axes * up) * s.slope.y));
	}
	paint *= mix(0.24, 1.0, access);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	paint = pow(paint, vec3(0.4545));
	light = pow(light, vec3(0.4545));
#endif
	ALBEDO = paint;
	EMISSION = light;
	ROUGHNESS = clamp(rough, 0.19, 0.96);
	METALLIC = metal;
	AO = access;
	AO_LIGHT_AFFECT = 0.28;
	FOG = vec4(vec3(0.048, 0.022, 0.019), 0.80 * smoothstep(220.0, 2110.0, range_m));
}
