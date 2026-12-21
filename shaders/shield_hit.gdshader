shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// One shared material and unit sphere; each ripple sets its own direction and progress.
// A hexagonal energy lattice lights up around the hit and rides the expanding wave.
// With shatter set, the patch around the breaking hit goes dark (its cells fly off as
// shards), scattered hexes burn out along the torn edge.
instance uniform vec3 hit_direction = vec3(0.0, 0.0, 1.0);
instance uniform float progress = 0.0;
instance uniform bool alien_hull = false;
instance uniform float shatter = 0.0;
instance uniform float charge = 1.0; // Remaining shield fraction; a weak shield shows a fainter dome.
// Angle from the hit, in radians, of the patch a breaking shield sheds as shards.
uniform float shatter_radius = 0.95;
// Renderer tuning set on the shared material: Compatibility has no HDR glow to spread
// the faint shell, so the dome needs more presence there to read as a bubble.
uniform float dome_gain = 1.0;
instance uniform float lift = 0.0;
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
	// A travelling ridge lifts the curved cells around a depressed contact.
	float a = acos(clamp(dot(shell_direction, hit_direction), -1.0, 1.0));
	float front = (a - 1.38 * (1.0 - pow(1.0 - progress, 3.0))) / 0.29;
	float ridge = exp(-front * front) * smoothstep(0.0, 0.42, a);
	float dent = exp(-a * a * 9.0 - progress * 7.0);
	VERTEX *= 1.0 + lift * (ridge * (1.0 - progress) - dent * 0.55);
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
	// Keep the cell wall sampled when the whole ship spans only 20 pixels.
	float footprint = clamp(fwidth(edge_distance), 0.035, 0.18);
	float edges = 1.0 - smoothstep(0.0, 0.055 + footprint, edge_distance);
	float cell_rand = hash2(cell.zw);
	float t = clamp(progress, 0.0, 1.0);
	float front = (angle - 1.38 * (1.0 - pow(1.0 - t, 3.0))) / 0.23;
	float wave = exp(-front * front);
	float wake = exp(-angle * 3.2) * exp(-t * 4.0);
	float rim = pow(max(0.0, 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)))), 2.5);
	float far_fade = smoothstep(-0.95, -0.6, facing);
	float fade = pow(1.0 - t, 1.4);
	// The lattice shows only around the impact; the rest of the dome stays a faint shell.
	float local = 1.0 - smoothstep(1.0, 1.48, angle);
	// A bright leading crescent, with a transparent centre over the hull.
	float arc = smoothstep(-0.65, 0.55, plane.x * 2.0 + plane.y);
	float crest = wave * mix(0.14, 1.65, arc) * mix(0.68, 1.0, charge);
	float lattice = (edges * (crest * 2.5 + wake * 1.2) + crest * (0.25 + 0.55 * cell_rand)) * local;
	// Shade the bevel and the translucent face separately.
	float facet = smoothstep(-0.49, 0.49, cell.y + 0.36 * cell.x);
	float raised = wave + 0.48 * exp(-abs(front + 1.45));
	lattice += lift * raised * local * (facet * 0.78 + edges * 2.2);
	float flash = exp(-angle * angle * 40.0) * exp(-t * 10.0) * 1.8;
	float dome = (rim * 0.25 + 0.02) * (0.4 + 0.6 * local) * mix(0.2, 1.0, clamp(charge, 0.0, 1.0)) * dome_gain;
	float intensity = (lattice * far_fade + dome + wave * local * 0.08 + flash) * fade;
	if (shatter > 0.5) {
		// Leave gaps from the first frame. The breach widens through scattered
		// cells, with the last remnants gone by 25% of the shard flight.
		float distance_from_tear = angle - shatter_radius;
		float band = 1.0 - smoothstep(0.0, 0.65, abs(distance_from_tear));
		float remaining = step(0.48, cell_rand) * smoothstep(-0.15, 0.0, distance_from_tear);
		float burnout = 0.12 * (1.0 - band) + 0.13 * cell_rand;
		float collapse = 1.0 - smoothstep(burnout - 0.06, burnout, t);
		float fragments = remaining * collapse * (edges * 3.0 + 0.3) * band;
		// A jagged split opens along the same tangent used by the flying plates.
		float tear = plane.y + 0.26 * plane.x + (cell_rand - 0.5) * 0.10;
		float cut = abs(tear + 0.026 * sin(plane.x * 57.0) + 0.011 * sin(plane.x * 138.0));
		float gap = 0.035 + t * 1.1 + max(0.0, -plane.x) * 0.22;
		float crack = 1.0 - smoothstep(0.0, 0.013 + min(0.055, fwidth(cut)), abs(cut - gap));
		float lip = crack * local * (1.0 - smoothstep(0.10, 0.4, t)) * lift * 6.0;
		intensity = (lip + fragments + flash * 0.7 * (1.0 - smoothstep(0.0, 0.15, t))) * far_fade;
	}
	vec3 white = vec3(0.75, 0.95, 1.0);
	float whiten = flash * 0.15 + edges * wave * 0.035;
	ALBEDO = mix(vec3(0.001, 0.54, 1.0), white, clamp(whiten, 0.0, 1.0)) * intensity;
	// A deeper blue return immediately behind the crest keeps the cells
	// legible when the sunlit face of a planet is behind the target.
	// Extend a low-value edge beyond the crest to silhouette the wave over clouds.
	float shadow = exp(-0.27 * front * front) * local * fade;
	float rim_mask = smoothstep(0.8, 1.8, abs(front)) * lift;
	ALBEDO *= 1.0 - rim_mask * 1.3;
	ALPHA = min(0.96, intensity * 1.5 + (1.0 - shatter) * shadow * (1.65 + lift * 3.5));
	if (alien_hull && shatter < 0.5) {
		// Keep the incoming spark and the outline clear of the target silhouette.
		float contour = smoothstep(0.025, 0.34, rim);
		float contact = smoothstep(0.18, 0.85, flash);
		float visibility = max(contour, contact);
		ALBEDO *= mix(0.26, 0.94, visibility);
		ALPHA *= mix(0.15, 0.82, visibility);
	}
}
