shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// Charred hull fragment. Broad faces are dark, rough scorched metal with a few glowing
// cracks. The exposed fracture (COLOR.r) cools to dull red. Surviving
// armour (COLOR.g) keeps its paint beside the bare machined bevels (COLOR.b).

instance uniform float heat = 1.0;
instance uniform float seed = 0.0;
instance uniform vec4 plating : source_color = vec4(0.52, 0.65, 0.8, 1.0);
instance uniform vec4 rim_paint : source_color = vec4(0.0);
instance uniform bool engine_bank = false;
varying vec3 local_position;
varying float edge;

float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float noise3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	local_position = VERTEX;
	edge = COLOR.r;
}

void fragment() {
	float h = clamp(heat, 0.0, 1.0);
	vec3 p = local_position * 7.0 + seed * 37.0;
	float grain = noise3(p);
	float soot = noise3(p * 2.7 + 5.0);
	// Charred metal: near-black with a faint gunmetal sheen where the paint burnt off.
	ALBEDO = mix(vec3(0.018, 0.016, 0.016), vec3(0.075, 0.07, 0.068), smoothstep(0.45, 0.85, soot));
	float lip = COLOR.g + COLOR.b;
	ALBEDO += vec3(0.24, 0.3, 0.36) * COLOR.b + plating.rgb * COLOR.g * 0.36;
	METALLIC = 0.22 + lip * 0.36;
	ROUGHNESS = 0.8 + grain * 0.2 - lip * 0.46;
	SPECULAR = 0.45;
	// Hairline cracks die out a short distance from the broken root.
	float crack = 1.0 - smoothstep(0.0, 0.035, abs(grain - 0.5));
	crack *= 1.0 - smoothstep(-0.38, 0.02, local_position.x);
	// At combat range the bevel alone can be subpixel. Carry heat a short
	// way onto the face, receding towards the fracture as the plate cools.
	float burn = 1.0 - smoothstep(-0.45, -0.32 + 0.16 * h, local_position.x + (grain - 0.5) * 0.12);
	// Catch light on ragged seams even when the hot cut turns away.
	float seam = (1.0 - smoothstep(0.02, 0.09, abs(grain - 0.48))) * smoothstep(0.4, 0.72, soot);
	float glow = max(edge * (0.45 + 0.55 * soot), max(crack * 0.5, burn * 0.68));
	glow = max(glow, seam * (0.18 + 0.31 * h));
	// Hot ramp: orange torn edges, cooling through dull red to black.
	vec3 hot = mix(vec3(0.55, 0.05, 0.01), vec3(1.0, 0.32, 0.05), smoothstep(0.3, 0.85, h));
	// Separate the cooler outline from the hot fracture even on the unlit side.
	EMISSION = hot * glow * h * 2.8 + vec3(0.21, 0.31, 0.44) * COLOR.b + plating.rgb * COLOR.g * (0.34 + 0.19 * soot);
	if (COLOR.a < 0.5 && rim_paint.a > 0.5) {
		// The spar and shoulder share coordinates. Keep the centre dark
		// between its hot cut and the original coloured rim. Thin panels
		// average together at patrol range, so paint the full outside rail.
		float x = local_position.x + 0.055 * (grain - 0.5);
		float z = local_position.z;
		float rail;
		float vent;
		float cut;
		if (engine_bank) {
			// Twin red fins above a dark engine block. The two hot
			// exhaust slots die away with the fracture between the banks.
			rail = max(1.0 - smoothstep(-0.50, -0.37, z), smoothstep(0.18, 0.30, x));
			float slots = 1.0 - smoothstep(0.06, 0.12, abs(abs(x + 0.6) - 0.29));
			vent = slots * (1.0 - smoothstep(0.12, 0.21, abs(z + 0.10)));
			cut = (1.0 - smoothstep(-1.34, -1.12, x)) * smoothstep(-0.42, -0.26, z);
		} else {
			// The cold underside stays visible inside the Scout's curve.
			float bend = length(vec2(x + 0.47, z - 0.35));
			rail = smoothstep(0.68, 0.83, bend);
			rail *= smoothstep(-1.06, -0.85, x);
			vent = 1.0 - smoothstep(0.06, 0.14, length(vec2(x + 0.85, z + 0.08)));
			cut = 1.0 - smoothstep(-1.46, -1.18, x);
		}
		vec3 steel = vec3(0.045, 0.068, 0.097);
		vec3 paint = mix(rim_paint.rgb, plating.rgb, COLOR.g * 0.22);
		ALBEDO = mix(steel, paint * 0.46, rail);
		EMISSION = mix(steel, paint * (1.24 + 0.4 * soot), rail);
		EMISSION += COLOR.b * vec3(0.17, 0.26, 0.38) * (1.0 - rail);
		EMISSION += (hot * (cut * 2.9 + seam * 0.15) + vec3(2.6, 1.7, 0.94) * vent) * h;
	} else if (COLOR.a < 0.5) {
		// The large wings carry one continuous cut. Keep the far edge
		// cool and the enamel saturated as the burn recedes inboard.
		float x = local_position.x + 0.09 * (grain - 0.5);
		float cut = 1.0 - smoothstep(-0.43, -0.32 + h * 0.14, x);
		float metal = 1.0 - smoothstep(0.03, 0.52, COLOR.g);
		vec3 enamel = plating.rgb * plating.rgb;
		ALBEDO = mix(enamel * 0.46, vec3(0.032, 0.043, 0.057), metal);
		EMISSION = mix(enamel * (0.48 + 0.34 * soot), vec3(0.022, 0.035, 0.052), metal);
		EMISSION += COLOR.b * vec3(0.39, 0.58, 0.84);
		EMISSION += (hot + vec3(0.0, 0.19, 0.08) * h * edge) * (cut + crack * 0.2) * h * 4.3;
	}
}
