shader_type spatial;
// Opaque painted hardware and luminous inserts share one instanced draw.
varying vec4 finish;
varying vec2 panel;
varying float flank;
uniform float gallery_phase = 0.0;
varying vec3 room_view;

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
	panel = VERTEX.xy;
	flank = abs(NORMAL.x);
	room_view = vec3(0.0);
	if (energy == -12.0) {
		// Use the bearing from the forward face to place the back wall
		// separately so a banking pilot can see past the window mullions.
		if (NORMAL.z > 0.5) {
			float width = length(MODEL_MATRIX[0].xyz);
			vec3 eye = CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
			room_view = vec3(eye.xy / max(0.5, eye.z), width > 10.0 ? 10.0 : 3.0);
		} else {
			paint = vec3(0.09);
			energy = 0.0;
		}
	}
	if ((energy == -1.0 || energy == -10.0) && flank > 0.5) {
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
	if (finish.a < -11.5) {
		// A recessed control gallery. The two planes behind the windows
		// give the overhead lamps and consoles different parallax.
		vec2 uv = vec2((panel.x + 0.5) * room_view.z, panel.y);
		vec2 aa = max(fwidth(uv) * 0.55, vec2(0.002));
		vec2 opening = vec2(0.435, 0.37) - abs(vec2(fract(uv.x) - 0.5, uv.y));
		vec2 mask = smoothstep(-aa, aa, opening);
		float glass = mask.x * mask.y;
		// Coordinates in metres relative to the glazing. The shorter
		// letterbox windows above freight look into a full-height room.
		vec2 span = room_view.z > 5.0 ? vec2(2.48, 1.52) : vec2(2.387, 2.64);
		vec2 ray = clamp(room_view.xy, vec2(-3.0), vec2(3.0)) / span;
		vec2 back = uv - ray * 1.65;
		vec2 front = uv - ray * 0.42;
		float detail = 1.0 - smoothstep(0.10, 0.48, max(aa.x, aa.y));
		// Ceiling strips, structural ribs and a darker wall behind the desks.
		float cell = fract(floor(back.x) * 0.618 + room_view.z * 0.37);
		float edge = abs(fract(back.x) - 0.5);
		float lamp = 1.0 - smoothstep(0.026, 0.05 + aa.y, abs(back.y - 0.23));
		float strip = 1.0 - smoothstep(0.29, 0.36 + aa.x, edge);
		float bulkhead = 1.0 - smoothstep(0.43, 0.48 + aa.x, edge);
		float pool = smoothstep(-0.3, 0.14, back.y) * (1.0 - smoothstep(0.2, 0.38, back.y));
		float wall = 0.055 + bulkhead * (0.06 + cell * 0.14 + pool * (0.09 + 0.25 * strip));
		wall += lamp * strip * (0.72 + 0.95 * cell);
		// The figure leaves the visible deck before the phase wraps.
		float crossing = fract(gallery_phase + 0.37 * room_view.z + (finish.b > 0.75 ? 0.5 : 0.0));
		float offset = (room_view.z + 4.0) * crossing - 2.0;
		vec2 q = (uv - ray * 0.88 - vec2(offset, 0.04)) * span;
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
	} else if (finish.a < -10.5) {
		float r = length(panel);
		float aa = max(fwidth(r) * 0.5, 0.001);
		float axle = 1.0 - smoothstep(0.27 - aa, 0.27 + aa, r);
		float collar = 1.0 - smoothstep(0.055 - aa, 0.055 + aa, abs(r - 0.4));
		ALBEDO = finish.rgb * (0.12 + 0.65 * collar + 0.48 * axle);
		METALLIC = 0.7;
	} else if (finish.a < -9.5) {
		// Watch floor glazing wraps around the cantilever. Resolve the
		// mullions into a single warm ribbon at approach distance.
		float bay = panel.x * 6.0;
		float detail = 1.0 - smoothstep(0.23, 0.6, fwidth(bay));
		float pane = mix(0.72, smoothstep(0.06, 0.15, abs(fract(bay) - 0.5)), detail);
		float glass = pane * (1.0 - smoothstep(0.24, 0.37, abs(panel.y)));
		ALBEDO = vec3(0.035, 0.055, 0.09);
		EMISSION = finish.rgb * glass * (OUTPUT_IS_SRGB ? 1.25 : 1.9);
	} else if (finish.a < -8.5) {
		// A folded steel face and a narrow painted wear strip. Keep the
		// working parts below the brightness of the landing guides.
		vec2 q = abs(panel);
		float tip = smoothstep(0.39, 0.43, q.x);
		float facet = smoothstep(-0.2, 0.12, sign(panel.x) * panel.y);
		float exposed = smoothstep(0.13, 0.29, q.x);
		ALBEDO = mix(vec3(0.13, 0.17, 0.22), finish.rgb, tip) * (0.35 + 0.65 * exposed) * (0.33 + 0.58 * facet);
		METALLIC = 0.62;
		EMISSION = finish.rgb * (0.04 + 0.16 * tip);
	} else if (finish.a < -7.5) {
		// Concentric machined races around the swept blade tips. The
		// fixed radial stops make the speed of the moving shaft readable.
		float r = length(panel);
		float aa = max(fwidth(r) * 0.5, 0.001);
		float rim = 1.0 - smoothstep(0.041 - aa, 0.041 + aa, abs(r - 0.445));
		float track = 1.0 - smoothstep(0.009 - aa, 0.009 + aa, abs(r - 0.433));
		float slot = min(abs(panel.x), abs(panel.y));
		float stop = 1.0 - smoothstep(0.035 - aa, 0.035 + aa, slot);
		float casing = smoothstep(0.45, 0.49, r);
		float corner = 1.0 - smoothstep(0.025 - aa, 0.025 + aa, length(abs(panel) - 0.424));
		ALBEDO = finish.rgb * (0.06 + casing * 0.42 + rim * (0.64 - 0.52 * track) + corner * 0.52);
		EMISSION = ALBEDO * 0.08 + vec3(0.92, 0.38, 0.06) * stop * rim;
		METALLIC = 0.68;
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
	} else if (finish.a < -4.5) {
		// Expose the guideways and locating stops as the load slides off.
		vec2 q = abs(panel);
		float aa = max(0.001, max(fwidth(panel.x), fwidth(panel.y)));
		float rail = abs(q.x - 0.29);
		float channel = 1.0 - smoothstep(0.09 - aa, 0.09 + aa, rail);
		float runner = 1.0 - smoothstep(0.03 - aa, 0.03 + aa, rail);
		float stop = max(rail - 0.081, abs(q.y - 0.31) - 0.039);
		ALBEDO = finish.rgb * (1.0 - 0.8 * channel) + vec3(0.28, 0.33, 0.39) * runner;
		ALBEDO = mix(ALBEDO, vec3(0.85, 0.36, 0.045), 1.0 - smoothstep(-aa, aa, stop));
		EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.25 : 0.09);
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
			// Reinforced corners and darker short ends separate the load
			// from its carriage as it leaves the loading rack.
			float rim = smoothstep(0.28, 0.42, abs(panel.x));
			float strap = 1.0 - smoothstep(0.045 - aa, 0.045 + aa, abs(abs(panel.y) - 0.29));
			vec3 end = mix(paint * vec3(0.56, 0.51, 0.44), vec3(0.085), rim);
			end = mix(end, vec3(0.74, 0.77, 0.8), strap);
			float corner = max(0.31 - abs(panel.x), 0.365 - abs(panel.y));
			paint = mix(paint, vec3(0.055), 1.0 - smoothstep(-aa, aa, corner));
			ALBEDO = mix(mix(paint, vec3(0.045), plate), end, flank);
			EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.36 : 0.12) * (1.0 - 0.55 * flank)
				+ vec3(1.0, 0.86, 0.62) * mark * (1.0 - flank);
		}
	}
}
