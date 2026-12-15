shader_type spatial;

uniform sampler2D plating : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 point;
varying vec3 paint;
varying flat float visibility;

void vertex() {
	point = VERTEX;
	paint = COLOR.rgb;
	if (!OUTPUT_IS_SRGB) {
		paint = mix(paint / 12.92, pow((paint + 0.055) / 1.055, vec3(2.4)),
			step(vec3(0.04045), paint));
	}
	// This traffic is cosmetic. Clear the chase camera before a pilot
	// crossing the service run can fly through the hull.
	float range_m = length(MODELVIEW_MATRIX[3].xyz);
	visibility = smoothstep(30.0, 49.0, range_m) * (1.0 - smoothstep(510.0, 640.0, range_m));
	if (visibility <= 0.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (visibility < 1.0) {
		float noise = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.005838))));
		if (visibility <= noise) {
			discard;
		}
	}
	// Match the station's worn steel and leave value separation between
	// the pearl frame and the high-intensity work lamps on both renderers.
	vec2 panel = vec2(point.x + 0.46 * point.z, point.y + 0.62 * point.z);
	vec3 grain = texture(plating, panel * 0.092).rgb;
	ALBEDO = paint * (OUTPUT_IS_SRGB ? 0.24 + grain * 0.72 : 0.49 + grain * 1.36);
	METALLIC = 0.39;
	ROUGHNESS = 0.57;
	// The lamp above the visor lights the pier at the top stop. Give the
	// upward-facing roof and spine a matte finish under that same light.
	float roof = smoothstep(4.0, 6.7, point.y);
	ALBEDO *= 1.0 - roof * (OUTPUT_IS_SRGB ? 0.48 : 0.63);
	ROUGHNESS += 0.26 * roof;
	SPECULAR = 0.5 - 0.39 * roof;
	EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.17 : 0.16);
	if (UV.x > 2.5) {
		ALBEDO = vec3(0.0);
		EMISSION = paint * (OUTPUT_IS_SRGB ? 1.65 : 3.2) * (1.0 - roof * 0.44);
	} else if (UV.x > 1.5) {
		// Dark sill below the cold reflection of the sky on the bridge.
		float sky = smoothstep(4.0, 5.94, point.y);
		ALBEDO *= 0.12;
		ROUGHNESS = 0.22;
		EMISSION = paint * (0.09 + sky) * (OUTPUT_IS_SRGB ? 0.62 : 0.86);
	} else if (UV.x > 0.5) {
		// Recessed corrugations resolve to a single enamel panel on approach.
		float rib = cos((point.x + 1.0) * TAU * 1.2) * (1.0 - smoothstep(0.18, 0.48, fwidth(point.x)));
		vec2 q = abs(point.xy + vec2(1.0, 4.58));
		float edge = max(q.x - 7.72, q.y - 2.99);
		float rim = smoothstep(-0.15, 0.15, edge);
		float straps = smoothstep(0.35, 1.0, abs(q.x - 4.0));
		float shade = 0.44 + 0.56 * straps;
		float pool = 1.0 - smoothstep(0.0, 3.1, abs(point.y + 3.4));
		ALBEDO = paint * shade * (0.72 + 0.26 * rib + rim * 0.34) * (OUTPUT_IS_SRGB ? 0.7 : 1.0);
		EMISSION = ALBEDO * (0.24 + 0.48 * pool) * (OUTPUT_IS_SRGB ? 0.52 : 1.0);
	}
}
