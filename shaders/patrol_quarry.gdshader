shader_type spatial;
render_mode shadows_disabled;

// The export carries linear paint in COLOR and a per-face finish in UV.x.
// Rock, steel and lamps share a surface so small fittings stay in one draw.
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D plate : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 local;
varying vec3 face;

void vertex() {
	local = VERTEX;
	face = abs(NORMAL);
}

void fragment() {
	vec2 p = face.z > max(face.x, face.y) ? local.xy : (face.x > face.y ? local.zy : local.xz);
	bool rock = UV.x < 0.25;
	vec3 grain = rock ? texture(stone, p * 0.003).rgb : texture(plate, p * 0.009).rgb;
	if (OUTPUT_IS_SRGB) {
		grain *= grain;
	}
	// The sector sun and sky light the base paint. Only lamps and the
	// localized amber spill from the haul roads supply their own light.
	bool lamp = UV.x > 0.75;
	vec3 paint = COLOR.rgb * (0.20 + grain * 2.45);
	vec3 spill = vec3(0.0);
	if (rock) {
		float seam = sin(local.y * 0.14 + local.x * 0.025 + grain.r * 10.0);
		float shelf = smoothstep(0.61, 0.96, cos((local.y + 110.0) * 0.030 + grain.g));
		float dust = smoothstep(140.0, 500.0, local.z) * smoothstep(-1490.0, -980.0, local.y)
			* (1.0 - smoothstep(-185.0, 0.0, local.y));
		paint *= 0.9 + 0.19 * seam;
		spill = paint * vec3(3.2, 1.25, 0.23) * shelf * dust;
		paint *= 2.0;
	}
	ALBEDO = lamp ? vec3(0.0) : (OUTPUT_IS_SRGB ? sqrt(paint) : paint);
	METALLIC = rock ? 0.0 : 0.45;
	// Dust on upward-facing steel breaks up long conveyor glints.
	float dust_coat = smoothstep(0.65, 0.92, face.y);
	ROUGHNESS = rock ? 0.88 : mix(0.46, 0.81, dust_coat);
	SPECULAR = lamp ? 0.0 : (rock ? 0.22 : 0.5);
	EMISSION = lamp ? COLOR.rgb * 3.8 : (OUTPUT_IS_SRGB ? sqrt(spill) : spill);
}
