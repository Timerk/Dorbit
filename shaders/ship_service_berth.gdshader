shader_type spatial;
// Opaque painted hardware and luminous inserts share one instanced draw.
varying vec4 finish;
varying vec2 panel;
varying vec2 room_view;

void vertex() {
	// Use the same clip position in the depth and color passes. Otherwise
	// Forward+ can leave dark stripes across the instanced deck and walls.
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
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
	panel = VERTEX.xy;
	room_view = vec2(0.0);
	if (energy == -12.0) {
		if (NORMAL.z > 0.5) {
			// Project the eye into each gallery's local axes, including the rear wall.
			vec3 eye = CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
			float depth = dot(eye, normalize(MODEL_MATRIX[2].xyz));
			room_view = vec2(dot(eye, normalize(MODEL_MATRIX[0].xyz)), eye.y) / max(0.5, depth);
		} else {
			paint = vec3(0.09);
			energy = 0.0;
		}
	}
	if (energy == -10.0 && abs(NORMAL.x) > 0.5) {
		panel.x = VERTEX.z;
	} else if (energy == -6.0) {
		if (NORMAL.y > 0.5) {
			// Match roller pitch across decks of different widths.
			panel = vec2(VERTEX.x * round(length(MODEL_MATRIX[0].xyz) * 1.5), VERTEX.z);
		} else {
			energy = -4.0;
		}
	}
	finish = vec4(paint, energy);
}

void fragment() {
	ALBEDO = finish.a > 0.0 ? vec3(0.0) : finish.rgb;
	METALLIC = 0.35;
	ROUGHNESS = 0.47;
	EMISSION = finish.rgb * max(0.0, finish.a);
	if (finish.a < -11.5) {
		// A recessed control gallery. The two planes behind the windows
		// give the overhead lamps and consoles different parallax.
		vec2 uv = vec2((panel.x + 0.5) * 3.0, panel.y);
		vec2 aa = max(fwidth(uv) * 0.55, vec2(0.002));
		vec2 opening = vec2(0.435, 0.37) - abs(vec2(fract(uv.x) - 0.5, uv.y));
		vec2 mask = smoothstep(-aa, aa, opening);
		float glass = mask.x * mask.y;
		vec2 span = vec2(7.16 / 3.0, 2.64);
		vec2 ray = clamp(room_view, vec2(-3.0), vec2(3.0)) / span;
		vec2 back = uv - ray * 1.65;
		vec2 front = uv - ray * 0.42;
		float detail = 1.0 - smoothstep(0.10, 0.48, max(aa.x, aa.y));
		// Ceiling strips, structural ribs and a darker wall behind the desks.
		float cell = fract(floor(back.x) * 0.618 + 3.0 * 0.37);
		float edge = abs(fract(back.x) - 0.5);
		float lamp = 1.0 - smoothstep(0.026, 0.05 + aa.y, abs(back.y - 0.23));
		float strip = 1.0 - smoothstep(0.29, 0.36 + aa.x, edge);
		float bulkhead = 1.0 - smoothstep(0.43, 0.48 + aa.x, edge);
		float pool = smoothstep(-0.3, 0.14, back.y) * (1.0 - smoothstep(0.2, 0.38, back.y));
		float wall = 0.055 + bulkhead * (0.06 + cell * 0.14 + pool * (0.09 + 0.25 * strip));
		wall += lamp * strip * (0.72 + 0.95 * cell);
		vec2 q = (uv - ray * 0.88 - vec2(1.36, 0.04)) * span;
		float head = length(q * vec2(1.12, 0.96)) - 0.124;
		float torso = length((q + vec2(0.0, 0.57)) * vec2(1.0, 0.51)) - 0.217;
		float collar = max(abs(q.x) - 0.064, abs(q.y + 0.17) - 0.1);
		float penumbra = max(aa.x * span.x, aa.y * span.y);
		float figure = 1.0 - smoothstep(-penumbra, penumbra, min(head, min(torso, collar)));
		// Group console screens into asymmetric pairs with a dark bezel.
		vec2 desk = vec2(fract(front.x + 0.18) - 0.5, front.y + 0.135);
		float monitor = max(abs(desk.x) - 0.155, abs(desk.y) - 0.082);
		float bevel = max(aa.x, aa.y);
		float housing = 1.0 - smoothstep(-bevel, bevel, monitor);
		float screen = 1.0 - smoothstep(0.0, 0.016 + bevel, monitor + 0.03);
		screen *= smoothstep(0.0, 0.015 + aa.x, abs(desk.x - 0.044));
		float sill = smoothstep(-0.24, -0.21 + aa.y, front.y);
		vec3 inside = finish.rgb * wall * (1.0 - figure * 0.95) * sill * (1.0 - housing);
		inside += vec3(0.03, 0.34, 0.61) * screen;
		ALBEDO = vec3(0.035, 0.052, 0.07);
		METALLIC = 0.58;
		ROUGHNESS = 0.28;
		EMISSION = mix(finish.rgb * 0.48, inside, detail) * glass * (OUTPUT_IS_SRGB ? 1.06 : 1.35);
	} else if (finish.a < -9.5) {
		// Watch floor glazing wraps around the cantilever. Resolve the
		// mullions into a single warm ribbon at approach distance.
		float bay = panel.x * 6.0;
		float detail = 1.0 - smoothstep(0.23, 0.6, fwidth(bay));
		float pane = mix(0.72, smoothstep(0.06, 0.15, abs(fract(bay) - 0.5)), detail);
		float glass = pane * (1.0 - smoothstep(0.24, 0.37, abs(panel.y)));
		ALBEDO = vec3(0.035, 0.055, 0.09);
		EMISSION = finish.rgb * glass * (OUTPUT_IS_SRGB ? 1.25 : 1.9);
	} else if (finish.a < -6.5) {
		float row = panel.y * 6.0;
		float detail = 1.0 - smoothstep(0.23, 0.55, fwidth(row));
		float lip = mix(0.38, smoothstep(0.42, 0.9, fract(row)), detail);
		float frame = smoothstep(0.42, 0.46, max(abs(panel.x), abs(panel.y)));
		ALBEDO = finish.rgb * (0.09 + 1.35 * max(lip, frame));
		EMISSION = ALBEDO * 0.15;
	} else if (finish.a < -5.5) {
		float detail = 1.0 - smoothstep(0.18, 0.5, fwidth(panel.x));
		float roller = cos(TAU * panel.x) * detail;
		float inset = 1.0 - smoothstep(0.39, 0.42, abs(panel.y));
		ALBEDO = mix(finish.rgb, vec3(0.31, 0.36, 0.42) * (1.0 + 0.86 * roller), inset);
		METALLIC = 0.72;
		EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.25 : 0.07);
	} else if (finish.a < -3.5) {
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
	}
}
