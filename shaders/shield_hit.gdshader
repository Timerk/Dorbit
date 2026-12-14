shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// One shared material and unit sphere; each ripple sets its own direction and progress.
// A hexagonal energy lattice lights up around the hit and rides the expanding wave.
// With shatter set, the patch around the breaking hit goes dark (its cells fly off as
// shards), the torn edge burns out and a brief crackle runs over the whole bubble.
instance uniform vec3 hit_direction = vec3(0.0, 0.0, 1.0);
instance uniform float progress = 0.0;
instance uniform float shatter = 0.0;
instance uniform float charge = 1.0; // Remaining shield fraction; a weak shield shows a fainter dome.
instance uniform vec4 tint : source_color = vec4(0.15, 0.55, 1.0, 1.0);
// Angle from the hit, in radians, of the patch a breaking shield sheds as shards.
uniform float shatter_radius = 0.95;
// Renderer tuning set on the shared material: Compatibility has no HDR glow to spread
// the faint shell, so the dome needs more presence there to read as a bubble.
uniform float dome_gain = 1.0;
varying vec3 shell_direction;

const vec2 HEX = vec2(1.0, 1.7320508);

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Returns the local position inside the nearest hexagon (xy) and its cell id (zw).
vec4 hex_cell(vec2 p) {
	vec4 centers = floor(vec4(p, p - vec2(0.5, 1.0)) / HEX.xyxy) + 0.5;
	vec4 offsets = vec4(p - centers.xy * HEX, p - (centers.zw + 0.5) * HEX);
	return dot(offsets.xy, offsets.xy) < dot(offsets.zw, offsets.zw) ? vec4(offsets.xy, centers.xy) : vec4(offsets.zw, centers.zw + 0.5);
}

void vertex() {
	shell_direction = normalize(VERTEX);
}

void fragment() {
	vec3 d = normalize(shell_direction);
	vec3 hit = normalize(hit_direction);
	float facing = dot(d, hit);
	float angle = acos(clamp(facing, -1.0, 1.0));
	// Stereographic projection from the far side keeps cells even around the hit.
	vec3 tangent = normalize(abs(hit.y) < 0.95 ? cross(hit, vec3(0.0, 1.0, 0.0)) : cross(hit, vec3(1.0, 0.0, 0.0)));
	vec3 bitangent = cross(hit, tangent);
	vec2 plane = vec2(dot(d, tangent), dot(d, bitangent)) / max(1.0 + facing, 0.05);
	vec4 cell = hex_cell(plane * 7.0);
	vec2 a = abs(cell.xy);
	float edge_distance = 0.5 - max(dot(a, HEX * 0.5), a.x);
	float edges = exp(-edge_distance * 26.0);
	float cell_rand = hash2(cell.zw);
	float t = clamp(progress, 0.0, 1.0);
	float front = (angle - t * 2.6) / 0.16;
	float wave = exp(-front * front);
	float wake = exp(-angle * 3.2) * exp(-t * 4.0);
	float rim = pow(max(0.0, 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)))), 2.5);
	float far_fade = smoothstep(-0.95, -0.6, facing);
	float fade = pow(1.0 - t, 1.4);
	// The lattice shows only around the impact; the rest of the dome stays a faint shell.
	float local = exp(-angle * angle * 7.0);
	float lattice = (edges * (wave * 1.1 + wake * 1.2) + (wave * 0.1 + wake * 0.15) * (0.3 + 0.7 * cell_rand)) * local;
	float flash = exp(-angle * angle * 40.0) * exp(-t * 10.0) * 1.8;
	float dome = (rim * 0.25 + 0.02) * (0.4 + 0.6 * local) * mix(0.2, 1.0, clamp(charge, 0.0, 1.0)) * dome_gain;
	float intensity = (lattice * far_fade + dome + wave * local * 0.08 + flash) * fade;
	if (shatter > 0.5) {
		// The cells around the hit tear off as shards (CombatVfx.shield_break), so the
		// patch they leave is dark. Around it the torn edge glows hot and burns out.
		float torn = (angle - shatter_radius) / 0.12;
		float tear = exp(-torn * torn) * exp(-t * 4.0);
		// For a moment the failing field crackles over the whole bubble in flickering
		// arcs along the lattice, then nothing is left: a 0 shield shows no dome.
		// A brief bright rim outlines the bubble as it fails; the centre stays clear
		// so the ship reads through the break.
		float crackle_frame = floor(TIME * 36.0);
		float arcs = step(0.72, hash2(cell.zw * 1.37 + crackle_frame)) * edges;
		float crackle = arcs * exp(-t * 10.0) + rim * 1.1 * exp(-t * 14.0);
		intensity = (tear * (edges * 1.6 + 0.2) + crackle + flash * 0.7) * far_fade;
	}
	vec3 white = vec3(0.75, 0.95, 1.0);
	float whiten = shatter > 0.5 ? flash * 0.25 + edges * 0.15 : wave * 0.6 + flash * 0.3 + edges * 0.2;
	ALBEDO = mix(tint.rgb, white, clamp(whiten, 0.0, 1.0)) * intensity;
	ALPHA = 1.0;
}
