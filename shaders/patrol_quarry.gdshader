shader_type spatial;
render_mode shadows_disabled;

// The export carries linear paint in COLOR and a per-face finish in UV.x.
// Rock, steel and lamps share a surface so small fittings stay in one draw.
#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"

uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
// Plates of this giant are drawn twenty times the size of a ship's.
const float PLATE = 0.17;

varying vec3 local;
varying flat vec3 face;

void vertex() {
	local = VERTEX;
	face = NORMAL;
}

void fragment() {
	vec3 paint = COLOR.rgb;
	vec3 lit = vec3(0.0);
	METALLIC = 0.0;
	ROUGHNESS = 0.88;
	SPECULAR = 0.4;
	if (UV.x > 0.75) {
		// The sector sun and sky light the paint. Only lamps shine.
		lit = paint * 3.8;
		paint = vec3(0.0);
		SPECULAR = 0.0;
	} else {
		// Work out the axes here. A longer vertex stage rounds the position
		// differently from the depth pass, and at this range faces then flicker.
		vec3 axis_u = kit_across(face);
		vec3 axis_v = kit_up(face);
		vec2 p = vec2(dot(local, axis_u), dot(local, axis_v));
		if (UV.x < 0.25) {
			vec3 grain = texture(stone, p * 0.003).rgb;
			if (OUTPUT_IS_SRGB) {
				grain *= grain;
			}
			paint *= 0.4 + grain * 4.9;
		} else {
			float footprint = max(length(dFdx(local)), length(dFdy(local))) * PLATE;
			float bright = max(paint.r, max(paint.g, paint.b));
			float chroma = (bright - min(paint.r, min(paint.g, paint.b))) / max(bright, 0.001);
			bool painted = chroma > 0.6;
			KitSurface s = kit_plate(p * PLATE, vec2(6.4, 5.2), 0.34, painted ? KIT_ARMOUR : KIT_HULL,
				painted || bright > 0.4 ? KIT_PAINT : KIT_ALLOY, paint, footprint, p * PLATE, abs(face.y) < 0.8);
			// Decades of ore dust: rust runs down the walls, sand lies on top.
			vec4 stain = texture(kit_weather, p / vec2(330.0, 470.0));
			float rust = smoothstep(0.50, 0.82, stain.r * 0.55 + stain.g * 0.50);
			float sand = smoothstep(0.55, 0.95, face.y) * (0.35 + 0.5 * stain.r);
			paint = mix(s.albedo * 1.15, vec3(0.135, 0.055, 0.024), rust * 0.62);
			paint = mix(paint, vec3(0.250, 0.158, 0.090), sand);
			METALLIC = s.metal * 0.6 * (1.0 - rust) * (1.0 - sand);
			ROUGHNESS = mix(max(s.rough, 0.42), 0.92, max(rust * 0.8, sand));
			vec3 lean = axis_u * s.slope.x + axis_v * s.slope.y;
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(lean, 0.0)).xyz / length(MODEL_MATRIX[0].xyz));
		}
	}
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(paint) : paint;
	EMISSION = lit;
}
