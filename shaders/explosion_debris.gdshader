shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// Charred hull fragment. Broad faces are dark, rough scorched metal with a few glowing
// cracks. The exposed fracture (COLOR.r) cools to dull red. Surviving
// armour (COLOR.g) keeps its paint beside the bare machined bevels (COLOR.b).

instance uniform float heat = 1.0;
instance uniform float joint_heat = 0.0;
instance uniform float charring = 0.0;
instance uniform float seed = 0.0;
instance uniform vec4 plating : source_color = vec4(0.52, 0.65, 0.8, 1.0);
instance uniform vec4 rim_paint : source_color = vec4(0.0);
instance uniform float stow = 0.0;
instance uniform bool engine_bank = false;
instance uniform bool reactor = false;
instance uniform float fracture = 1.0;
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
	// The Scout's overlapping sections telescope out as the wing comes apart.
	vec3 extension = mix(vec3(1.0), vec3(0.17, 0.65, 0.57), stow);
	VERTEX *= extension;
	NORMAL = normalize(NORMAL / extension);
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
	if (COLOR.a < 0.5) {
		// U follows the loft around each hook, fin and shoulder. The
		// exposed inboard lip and the outer enamel stay a few pixels
		// apart at patrol distance, leaving dark metal between them.
		float u = UV.x + (grain - 0.5) * 0.09;
		// The intact Scout has an enamel shell over the fracture face.
		float outer = mix(smoothstep(0.52, 0.72, u), 1.0, stow);
		float cut = step(1.5, UV.y) * (1.0 - smoothstep(0.08, 0.25, u));
		float joint = joint_heat * (1.0 - smoothstep(0.04, 0.16, UV.y));
		float exposed = max(joint, cut * fracture);
		vec3 paint = mix(plating.rgb, rim_paint.rgb, rim_paint.a);
		// Darken the enamel in broken patches as the Scout's drive vents.
		// The cold hook on a live ship and other classes keep their finish.
		float charred = smoothstep(0.0, 0.54, charring * 1.36 - 0.86 * soot);
		paint = mix(paint, vec3(0.012, 0.008, 0.006), charred);
		vec3 steel = vec3(0.046, 0.074, 0.11) * (0.66 + soot);
		float bevel = COLOR.b * (1.0 - outer);
		ALBEDO = mix(steel, paint * 0.34, outer);
		SPECULAR = 0.22;
		METALLIC = 0.32;
		ROUGHNESS = 0.68 - 0.26 * bevel;
		// Tangent light falls across the outer enamel and leaves the
		// recessed, inboard side of the hook cold even during ignition.
		float glint = smoothstep(0.78, 0.98, u);
		EMISSION = mix(steel, paint * (0.75 + 0.38 * soot + glint * 0.84), outer);
		EMISSION += bevel * vec3(0.17, 0.27, 0.39);
		if (stow > 0.0) {
			float seam_u = abs(u - 0.32 - 0.09 * local_position.z);
			EMISSION *= mix(1.0, 0.06 + 0.19 * smoothstep(0.006, 0.027, seam_u), stow);
		}
		EMISSION *= 1.0 - 0.88 * charred;
		ALBEDO *= 1.0 - 0.71 * charred;
		// The spar's red vertex mask spans the entire root. Hot metal
		// recedes to the inboard seam instead of lighting the whole plate.
		exposed = mix(exposed, joint + cut * fracture * (0.18 + 0.5 * grain) + seam * 0.24, charred);
		EMISSION += hot * exposed * (1.72 + 1.5 * soot + seam * 0.34) * h;
		// Thin copper flecks trace the cooling silhouette against dark rocks.
		float scale_edge = smoothstep(0.86, 0.99, u) * smoothstep(0.38, 0.7, grain);
		EMISSION += vec3(0.94, 0.19, 0.032) * scale_edge * charred * h;
		if (reactor) {
			// Both halves share the same local datum and meet at z = 0.
			// The breach travels from the first released mount to the last.
			float x = abs(local_position.x);
			float rail = smoothstep(0.19, 0.34, x);
			float seam_z = abs(local_position.z + 0.028 * sin(local_position.x * 36.0));
			float opening = smoothstep(0.42, 0.60, local_position.x + 1.12 * fracture);
			float split = 1.0 - smoothstep(0.035, 0.13, seam_z);
			float rib = 1.0 - smoothstep(0.02, 0.06, abs(x - 0.16));
			ALBEDO = mix(steel, paint * 0.36, rail);
			EMISSION = mix(steel, paint * 0.82, rail) + plating.rgb * rib * 0.68;
			EMISSION += vec3(3.9, 1.48, 0.32) * split * opening * h * (0.72 + soot);
		}
		if (engine_bank) {
			// A recessed slot survives on either side of the torn fork.
			float slots = 1.0 - smoothstep(0.04, 0.1, abs(abs(local_position.x + 0.6) - 0.29));
			float vent = slots * (1.0 - smoothstep(0.07, 0.14, abs(local_position.z + 0.10)));
			EMISSION += vec3(1.5, 0.67, 0.19) * vent * h * h;
		}
	}
}
