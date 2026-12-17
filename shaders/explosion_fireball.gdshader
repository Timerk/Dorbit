shader_type spatial;
// Fog adds light even to zero-coverage pixels of a premultiplied billboard.
// Leave the background haze visible through the gaps between burning sections.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Camera-facing turbulent puff: white-hot core, orange flame, then dark smoke as it cools.
// Premultiplied alpha lets burning gas add light like an additive HDR core while cooled
// soot still occludes. A round, noise-eroded mask keeps the quad's edges invisible, and
// a depth fade softens it where it cuts through hulls.

instance uniform float progress = 0.0;
instance uniform float jet = 0.0;
instance uniform float seed = 0.0;
instance uniform float heat = 1.0;
instance uniform vec3 vent_axis = vec3(0.0); // World-space tear. Rocket puffs stay radial.
instance uniform float compression = 0.31;
instance uniform bool wake = false;
instance uniform bool billow = false;
uniform float soot_gain = 1.0; // Renderer tuning: lifts the cooled smoke off black space.
uniform float highlight_rolloff = 0.0; // Renderer tuning: 1 on Compatibility, see fragment().
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float soft_distance = 2.5; // Metres over which the puff fades into geometry behind it.

varying float spin;
varying float downstream;

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float noise2(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.55;
	for (int octave = 0; octave < 4; octave++) {
		total += noise2(p) * amplitude;
		p = p * 2.03 + vec2(17.1, 9.4);
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	// Squeeze the billboard across the tear, keeping the noise mask inside
	// its edges. A vent seen end-on smoothly returns to the round profile.
	vec2 along = vec2(dot(right, vent_axis), dot(up, vent_axis));
	vec2 across = vec2(-along.y, along.x);
	downstream = dot(VERTEX.xy, along) + 0.5;
	vec2 plane = VERTEX.xy - across * dot(across, VERTEX.xy) * compression;
	// A narrow vent punches out first, then spreads as the gas cools.
	plane += jet * along * dot(along, VERTEX.xy) * (billow ? 0.10 : 0.82 - 0.6 * progress);
	plane -= jet * across * dot(across, VERTEX.xy) * (0.05 - 0.31 * progress);
	if (wake) {
		// The hot end is anchored at the separating plate. Project the
		// stream into the camera plane and let it shorten when seen end-on.
		plane = along * (UV.x - 0.94) * (0.3 + 0.55 * progress) + across * (UV.y - 0.5) * 0.36;
	}
	vec3 world = center + (right * plane.x + up * plane.y) * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	spin = seed * 6.2831853;
}

// 0 where the puff meets geometry, 1 once the scene is soft_distance behind it.
float soft_fade(vec2 screen_uv, vec3 vertex, mat4 inv_projection) {
	float depth = texture(depth_texture, screen_uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, depth);
#endif
	vec4 view = inv_projection * vec4(ndc, 1.0);
	float scene = -view.z / view.w;
	return clamp((scene + vertex.z) / soft_distance, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	// Round mask from the unrotated quad position, so no straight edge can ever show.
	float round_mask = 1.0 - smoothstep(0.62, 0.98, length(p));
	p = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * p;
	float t = clamp(progress, 0.0, 1.0);
	// Domain-warped billows roll outward as the puff expands.
	vec2 warp = vec2(fbm(p * 1.7 + seed * 11.0), fbm(p * 1.7 + vec2(5.2, 1.3) + seed * 7.0)) - 0.5;
	float turbulence = fbm(p * 2.4 + warp * 1.6 + vec2(seed * 31.0, seed * 17.0) - p * t * 1.5);
	float radius = length(p) + (turbulence - 0.5) * 0.5;
	// Hold a broader incandescent shell around a breached hull. Free
	// rocket detonations have no vent axis and retain their radial burn.
	float hull = step(0.5, dot(vent_axis, vent_axis));
	float edge = 0.4 + 0.3 * sqrt(t) + hull * 0.12;
	// Fine detail erodes the rim into wisps that thin out instead of ending in a cut line.
	float detail = fbm(p * 6.5 + warp * 2.0 + vec2(seed * 13.0, t * 2.5));
	float body = (1.0 - smoothstep(edge - 0.35, edge + 0.05, radius)) * round_mask;
	body *= smoothstep(0.0, 0.35, body + (detail - 0.5) * 0.5);
	// The outer shear layer cools into broken rolls of soot.
	if (jet > 0.5) {
		float eddy = fbm(p * 4.0 + warp * 1.8 - vec2(t * 3.0, seed));
		body *= smoothstep(0.21, 0.57, eddy + 0.26 * body);
		radius += 0.20 * (0.50 - eddy) + 0.14 * downstream;
	}
	float inner = clamp(1.0 - radius / edge, 0.0, 1.0);
	// The second half of the burn cools into soot, so no flat orange patches outlive the fire.
	float burn = t * (1.5 - hull * 0.39);
	float temperature = clamp(inner * 1.6 * heat * (1.0 - burn) + (turbulence - 0.5) * 0.7 + (detail - 0.5) * 0.9 - t * 0.3 - smoothstep(0.3, 0.75, t) * 0.5 + 0.12, 0.0, 1.0);
	temperature = mix(temperature, temperature * (0.28 + 0.59 * detail) + 0.08 * (1.0 - t), jet);
	vec3 soot = vec3(0.05, 0.045, 0.045) * (0.5 + turbulence + detail * 0.5) * soot_gain;
	vec3 color = mix(vec3(0.3, 0.035, 0.01), vec3(0.95, 0.3, 0.05), smoothstep(0.12, 0.38, temperature));
	color = mix(color, vec3(1.0, 0.68, 0.22), smoothstep(0.38, 0.62, temperature));
	color = mix(color, vec3(1.0, 0.94, 0.8), smoothstep(0.68, 0.92, temperature));
	// HDR: hot regions exceed 1.0 so bloom catches them; filmic keeps them from clipping.
	color *= 0.8 + temperature * temperature * (3.2 - hull * 1.3);
	// Compatibility clips each channel at 1.0 with no glow or filmic curve, which leaves
	// hot gas a saturated red. Spill the overflow into the other channels and keep
	// flame orange, as ACES and bloom do on Forward+, so both renderers burn alike.
	float peak = max(color.r, max(color.g, color.b));
	color.g = max(color.g, color.r * 0.45 * highlight_rolloff);
	color += vec3(0.6, 0.75, 0.5) * max(peak - 1.0, 0.0) * highlight_rolloff;
	float glowing = smoothstep(0.03, 0.3, temperature);
	float smoke_alpha = 0.85 * (1.0 - smoothstep(0.5, 1.0, t)) * (0.55 + detail * 0.5);
	float soft = soft_fade(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
	float coverage = body * soft;
	if (billow) {
		// Pressure rolls the hot boundary around cooler pockets. Open the
		// core first, leaving an eroding copper rim and translucent soot.
		float roll = fbm(p * 4.1 + warp * 1.4 - p * t * 2.3 + seed * 13.0);
		float folds = roll + 0.34 * (detail - 0.5);
		float skin = exp(-abs(folds - 0.53) * 14.0);
		float fire = 0.29 + 0.81 * inner + 0.57 * skin + 0.88 * (detail - 0.5);
		fire -= smoothstep(0.49, 0.68, folds) * 1.04 + t * 1.45;
		fire += (1.0 - jet) * (0.11 + 0.84 * inner);
		float hole = smoothstep(0.32, 0.67, t) * smoothstep(0.14, 0.62, inner);
		vec3 gas = mix(vec3(0.24, 0.017, 0.002), vec3(2.4, 0.29, 0.009), smoothstep(0.0, 0.44, fire));
		gas = mix(gas, vec3(4.0, 2.6, 1.32), smoothstep(0.46, 0.94, fire));
		glowing = smoothstep(-0.09, 0.16, fire);
		color = gas;
		soot *= vec3(0.91, 0.48, 0.31);
		smoke_alpha *= 0.14 + 0.48 * smoothstep(0.24, 0.76, folds);
		coverage *= (1.0 - hole) * smoothstep(0.0, 0.09, t);
	}
	// Burning gas mostly adds light (low alpha); cooled soot mostly blocks it.
	ALBEDO = (soot * smoke_alpha * (1.0 - glowing) + color * glowing) * coverage;
	ALPHA = clamp(coverage * mix(smoke_alpha, 0.55, glowing), 0.0, 1.0);
	if (wake) {
		float age = 1.0 - UV.x;
		float y = abs(2.0 * UV.y - 1.0 + (turbulence - 0.5) * 0.42);
		float plume = 1.0 - smoothstep(0.06, 0.38 + age * 0.48, y);
		float ends = smoothstep(0.0, 0.38, UV.x) * smoothstep(0.0, 0.10, age);
		float density = plume * ends * soft * (1.0 - smoothstep(0.54, 1.0, t));
		float flame = smoothstep(0.32, 0.92, UV.x + (detail - 0.5) * 0.65 - t * 0.34);
		vec3 fire = mix(vec3(0.46, 0.075, 0.018), vec3(1.8, 0.9, 0.26), flame);
		ALBEDO = mix(soot, fire, flame) * density;
		ALPHA = density * (0.83 - flame * 0.55);
	}
}
