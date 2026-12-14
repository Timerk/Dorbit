shader_type spatial;
// Opaque painted hardware and luminous inserts share one instanced draw.
varying vec4 finish;
varying vec2 panel;

void vertex() {
	vec3 paint = INSTANCE_CUSTOM.rgb;
	float energy = INSTANCE_CUSTOM.a;
	if (OUTPUT_IS_SRGB) {
		if (energy > 0.0) {
			energy = pow(energy, 1.0 / 2.2);
		}
	} else {
		paint = mix(paint / 12.92, pow((paint + 0.055) / 1.055, vec3(2.4)),
			step(vec3(0.04045), paint));
	}
	finish = vec4(paint, energy);
	panel = VERTEX.xy;
}

// Match the split-lid parcel stencil on the freight shutter below the hoist.
float parcel(vec2 p, float aa) {
	vec2 q = abs(p);
	float outline = max(q.x - 1.0, q.y + 0.5 * q.x - 1.05);
	float joint = abs(p.y - 0.5 * q.x);
	float seam = p.y > 0.5 * q.x ? abs(p.y + 0.5 * p.x - 0.54) : q.x;
	float d = max(outline, 0.075 - min(joint, seam));
	return 1.0 - smoothstep(-aa, aa, d);
}

void fragment() {
	ALBEDO = finish.a > 0.0 ? vec3(0.0) : finish.rgb;
	METALLIC = 0.35;
	ROUGHNESS = 0.47;
	EMISSION = finish.rgb * max(0.0, finish.a);
	if (finish.a < -3.5) {
		// Dark channel and a polished lower way catching the work lights.
		float aa = max(0.001, fwidth(panel.y) * 0.5);
		float groove = 1.0 - smoothstep(0.19 - aa, 0.19 + aa, abs(panel.y));
		float runner = 1.0 - smoothstep(0.085 - aa, 0.085 + aa, abs(panel.y + 0.3));
		ALBEDO *= 1.0 - 0.84 * groove;
		EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.28 : 0.09)
			+ vec3(1.0, 0.77, 0.52) * runner * (OUTPUT_IS_SRGB ? 0.53 : 0.24);
	} else if (finish.a < -2.5) {
		// Inset diffuser and graphite rim share a box. Filter each axis
		// separately so a foreshortened shoe still carries a line of light.
		vec2 pixel = max(fwidth(panel) * 0.5, vec2(0.001));
		vec2 aperture = vec2(0.36, 0.25);
		vec2 lens = 1.0 - smoothstep(aperture - pixel, aperture + pixel, abs(panel));
		float intensity = lens.x * lens.y;
		ALBEDO = (OUTPUT_IS_SRGB ? vec3(0.10, 0.14, 0.22) : vec3(0.01, 0.017, 0.038)) * (1.0 - intensity);
		EMISSION = finish.rgb * (OUTPUT_IS_SRGB ? 1.49 : 2.4) * intensity;
	} else if (finish.a < 0.0) {
		// Ribbed doors, painted end bands and a recessed freight placard.
		// Filter the ribs away before they alias on approach.
		vec2 pixel = fwidth(panel);
		float aa = max(0.001, max(pixel.x, pixel.y * 1.83) * 0.6);
		float ribs = cos(panel.x * TAU * 7.0) * (1.0 - smoothstep(0.035, 0.08, pixel.x));
		float band = smoothstep(0.405 - aa, 0.405 + aa, abs(panel.y));
		vec3 paint = mix(finish.rgb * (0.85 + 0.15 * ribs), vec3(0.85), band);
		if (finish.a < -1.5) {
			// Paired vertical locking rods, cam handles and dark door split.
			// Keep the large parcel stencil on the fixed bay shutter.
			vec2 door = vec2(abs(panel.x), panel.y * 1.83);
			float split = 1.0 - smoothstep(0.04 - aa, 0.04 + aa, door.x);
			float rod = abs(door.x - 0.235);
			float handle = max(abs(door.x - 0.17) - 0.135, abs(door.y + 0.23) - 0.058);
			float fitting = min(rod - 0.034, handle);
			float shade = 1.0 - smoothstep(0.0, 0.045 + aa, fitting);
			float metal = 1.0 - smoothstep(-aa, aa, fitting);
			float catch_light = 1.0 - smoothstep(0.0, 0.032 + aa, abs(door.x - 0.22));
			vec3 steel = vec3(0.10, 0.14, 0.20) + vec3(0.42) * catch_light;
			ALBEDO = mix(paint * (1.0 - 0.84 * max(split, shade)), steel, metal);
			// A small amber identification band high on the right door.
			float tag = max(abs(panel.x - 0.135) - 0.078, abs(door.y - 0.53) - 0.115);
			ALBEDO = mix(ALBEDO, vec3(1.0, 0.49, 0.06), 1.0 - smoothstep(-aa, aa, tag));
			float edge = max(abs(panel.x), abs(panel.y) * 1.83 - 0.415);
			float lip = smoothstep(0.435 - aa, 0.435 + aa, edge);
			float recess = smoothstep(0.35, 0.44, edge);
			float spill = 0.6 + 0.65 * panel.y + 0.12 * ribs;
			ALBEDO = mix(ALBEDO * (1.0 - 0.62 * recess), vec3(0.16, 0.21, 0.29), lip);
			float strip = max(abs(panel.x) - 0.32, abs(panel.y - 0.452) * 1.83 - 0.045);
			float lamp = 1.0 - smoothstep(-aa, aa, strip);
			EMISSION = ALBEDO * spill * (OUTPUT_IS_SRGB ? 0.87 : 0.61)
				+ vec3(1.0, 0.84, 0.57) * lamp * (OUTPUT_IS_SRGB ? 1.6 : 2.8);
		} else {
			vec2 p = vec2(panel.x, (panel.y - 0.08) * 1.83);
			float plate = 1.0 - smoothstep(0.34 - aa, 0.34 + aa, max(abs(p.x), abs(p.y)));
			float mark = parcel(p * 4.0, aa * 4.0);
			ALBEDO = mix(paint, vec3(0.045), plate);
			EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.36 : 0.12) + vec3(1.0, 0.86, 0.62) * mark;
		}
	}
}
