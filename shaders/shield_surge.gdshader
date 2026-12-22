shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// A pressure wave beyond the physical lattice. Its crest sweeps around the
// silhouette. Only a breach releases the two banks into free flight.
instance uniform float progress = 0.0;
instance uniform float shatter = 0.0;
instance uniform vec3 hit_direction = vec3(0.0, 0.0, 1.0);
varying vec2 plane;

void vertex() {
	vec4 center = VIEW_MATRIX * MODEL_MATRIX[3];
	// The billboard takes the outline of the stretched shield as the camera sees it:
	// the symmetric square root of its projected 2D covariance. A sphere stays round.
	mat3 shape = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
	vec3 across = vec3(shape[0].x, shape[1].x, shape[2].x);
	vec3 upward = vec3(shape[0].y, shape[1].y, shape[2].y);
	float mixed = dot(across, upward);
	float area = sqrt(max(dot(across, across) * dot(upward, upward) - mixed * mixed, 0.0));
	float radius = sqrt(area);
	mat2 outline = mat2(vec2(dot(across, across) + area, mixed), vec2(mixed, dot(upward, upward) + area))
		/ sqrt(dot(across, across) + dot(upward, upward) + 2.0 * area);
	// Let the wave travel farther when the dome is only a few pixels wide.
	float distance_gain = smoothstep(13.0, 43.0, -center.z / radius);
	float reach = mix(1.48, 2.85, distance_gain) * (1.0 + shatter * 1.55);
	center.xy += outline * VERTEX.xy * 2.0 * reach;
	POSITION = PROJECTION_MATRIX * center;
	vec2 hit = (VIEW_MATRIX * vec4(hit_direction, 0.0)).xy;
	// Bias head-on impacts away from the horizontal HUD bars.
	float tilt = -0.37 + 0.62 * hit.y - 0.42 * hit.x;
	vec2 axis = vec2(cos(tilt), sin(tilt));
	vec2 p = VERTEX.xy * 2.0 * (1.0 + shatter * 1.55);
	plane = vec2(dot(p, axis), dot(p, vec2(-axis.y, axis.x)));
}

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	vec2 p = plane;
	float span;
	float radius;
	float fade;
	float flakes = 1.0;
	if (shatter > 0.5) {
		float tear = 1.0 - pow(1.0 - smoothstep(0.03, 1.0, t), 2.2);
		float side = sign(p.x);
		float z = p.y * 11.0 + side * 4.0;
		float chip = fract(sin(floor(z) * 63.147) * 794.37);
		// Split the front, then shear the sheets into staggered curling strips.
		p.x = abs(p.x) - tear * (1.18 + 0.29 * side + 0.26 * chip);
		p.y -= tear * (0.34 + side * 0.39);
		p.x += p.y * (0.23 + tear * 0.25) + 0.035 * sin(z * 2.6);
		radius = 0.43 + 0.38 * smoothstep(0.0, 0.22, t);
		span = smoothstep(0.02, 0.34, p.x) * (1.0 - smoothstep(0.54, 0.88, abs(p.y)));
		flakes = 1.0 - smoothstep(0.24 + 0.53 * chip, 0.45 + 0.55 * chip, t);
		fade = 1.0 - smoothstep(0.46, 0.98, t);
	} else {
		float angle = 5.3 * t - 0.85;
		p.y *= 1.14;
		radius = 0.16 + 0.62 * (1.0 - pow(1.0 - t, 3.8));
		float leading = dot(p / max(length(p), 0.001), vec2(cos(angle), sin(angle)));
		span = 0.035 + 0.965 * smoothstep(-0.6, 0.82, leading);
		fade = 1.0 - smoothstep(0.48, 1.0, t);
	}
	float d = length(p) - radius;
	float w = 0.064 + shatter * 0.014;
	float lip = 1.0 - smoothstep(0.0, w, abs(d));
	float wake = exp(-abs(d + 0.08) * 12.0);
	// A dark blue outer rim keeps the leading edge distinct on white cloud.
	float veil = 1.0 - smoothstep(w + 0.045, w + 0.18, abs(d));
	vec2 extent = abs(UV * 2.0 - 1.0);
	float power = span * fade * flakes * (1.0 - smoothstep(0.87, 1.0, max(extent.x, extent.y)));
	ALBEDO = (vec3(0.35, 2.2, 3.2) * lip + vec3(0.0, 0.14, 1.1) * wake) * power;
	ALPHA = veil * min(1.0, power * 2.1);
}
