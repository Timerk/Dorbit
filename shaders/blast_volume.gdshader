shader_type spatial;
// Depth is handled per sample below, so hull sections can fly out of the gas.
render_mode unshaded, blend_premul_alpha, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// A ray-marched ball of burning gas on a camera-facing quad. Billowed noise displaces
// an expanding sphere, fire survives longest in the folds between the billows, and the
// cooled outside becomes sunlit smoke that opens up from the middle and thins away.

instance uniform float progress = 0.0;
instance uniform float seed = 0.0;
instance uniform float heat = 1.0;
instance uniform float fuel = 0.4; // Share of the lifetime that still burns.
instance uniform float smoke = 1.0;
instance uniform vec3 jet = vec3(0.0); // World direction of a vent; its length is the stretch.
instance uniform vec3 sun = vec3(0.4, 0.5, 0.7);
instance uniform int samples = 14;
uniform sampler3D billows : filter_linear, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float fire_gain = 1.0; // Renderer tuning (CombatVfx.tune_material).
uniform float smoke_gain = 1.0;
uniform float white_spill = 0.0;

varying flat vec3 center;
varying flat float radius;

void vertex() {
	center = MODEL_MATRIX[3].xyz;
	radius = length(MODEL_MATRIX[0].xyz);
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 view = center - eye;
	float distance = length(view);
	if (distance < radius * 1.3) {
		// The lens is in or beside the gas: march every pixel.
		POSITION = vec4(VERTEX.xy * 2.0, 0.5, 1.0);
	} else {
		view /= distance;
		vec3 right = normalize(cross(view, INV_VIEW_MATRIX[1].xyz));
		vec3 up = cross(right, view);
		// The outline of a sphere is wider than its radius at the centre plane.
		float reach = radius * distance / sqrt(distance * distance - radius * radius);
		vec3 world = center + (right * VERTEX.x + up * VERTEX.y) * 2.0 * reach;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	}
}

vec3 flame(float t) {
	vec3 color = mix(vec3(0.10, 0.006, 0.001), vec3(1.15, 0.13, 0.012), smoothstep(0.0, 0.32, t));
	color = mix(color, vec3(2.3, 0.50, 0.05), smoothstep(0.25, 0.6, t));
	color = mix(color, vec3(3.6, 1.35, 0.24), smoothstep(0.55, 0.95, t));
	return mix(color, vec3(8.5, 5.4, 2.4), smoothstep(0.95, 1.35, t));
}

void fragment() {
	// Rays from the screen position also work for the full-screen case.
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 scene = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	scene.xyz /= scene.w;
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX) * normalize(scene.xyz));
	vec3 origin = (CAMERA_POSITION_WORLD - center) / radius;
	float t = clamp(progress, 0.0, 1.0);
	float open = 1.0 - pow(1.0 - t, 5.0);
	float front = mix(0.30, 1.0, open);
	float stretch = length(jet);
	// March only what the front has reached. A vent starts off centre.
	float reach = min(1.0, front * 1.02 + stretch * 0.35 * (1.0 - open));
	float along = dot(origin, ray);
	float inside = along * along - dot(origin, origin) + reach * reach;
	if (inside <= 0.0) {
		discard;
	}
	inside = sqrt(inside);
	float start = max(-along - inside, 0.0);
	float end = min(-along + inside, length(scene.xyz) / radius);
	if (end <= start) {
		discard;
	}
	float burn = t / max(fuel, 0.01);
	vec3 axis = stretch > 0.01 ? jet / stretch : vec3(0.0);
	vec3 offset = fract(vec3(seed * 7.13, seed * 3.71, seed * 5.37));
	float thinning = 1.0 - smoothstep(0.45, 1.0, t);
	float span = (end - start) / float(samples);
	// Interleaved gradient noise hides the slices; TAA averages it away.
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))) + float(int(TIME * 60.0) % 8) * 0.618);
	vec3 light = vec3(0.0);
	float clear = 1.0;
	for (int i = 0; i < samples; i++) {
		vec3 p = origin + ray * (start + span * (float(i) + jitter));
		// A vent is a sphere squeezed towards its axis and fed from one end.
		float forward = dot(p, axis);
		vec3 q = p + (p - axis * forward) * stretch * (0.9 - 0.6 * open);
		q += axis * stretch * 0.35 * (1.0 - open);
		float r = length(q);
		if (r > front * 1.02) {
			continue;
		}
		// The pattern rides outward with the gas and keeps rolling as it slows.
		vec3 uvw = q * 0.34 / mix(0.55, 1.0, open) + offset;
		float big = texture(billows, uvw).r;
		float fine = texture(billows, uvw * 2.63 - q * open * 0.14 + offset.zxy).r;
		float lump = big * 0.68 + fine * 0.32;
		float skin = front * (0.38 + 0.78 * lump) - r;
		float dense = smoothstep(0.0, 0.16, skin);
		// Smoke opens from the middle, and wisps erode with age.
		dense *= mix(1.0, smoothstep(0.1, 0.62, r + 0.35 * (lump - 0.5)), smoothstep(0.18, 0.7, t));
		dense *= smoothstep(0.0, 0.3, fine + 0.42 * lump - 0.12 - 0.86 * smoothstep(0.22, 1.0, t));
		if (dense <= 0.002) {
			continue;
		}
		// Deep folds stay hot while the tops of the billows cool first.
		float fold = 1.0 - smoothstep(0.02, 0.42, skin + 0.32 * (lump - 0.5));
		float hot = heat * (1.14 - 0.88 * burn) - fold * (0.30 + 0.44 * smoothstep(0.0, 0.7, burn)) + (fine - 0.5) * 0.75;
		hot *= 1.0 - smoothstep(0.75, 1.25, burn);
		float fire = smoothstep(0.02, 0.3, hot);
		// One extra step towards the sun shades the smoke.
		float shade = texture(billows, uvw + sun * 0.05).r;
		float lit = clamp(0.42 + (big - shade) * 2.6 + 0.4 * dot(q / max(r, 0.001), sun), 0.05, 1.0);
		vec3 ash = mix(vec3(0.008, 0.008, 0.011), vec3(0.150, 0.122, 0.104), lit * lit) * smoke_gain;
		// Fire inside keeps lighting the smoke wrapped around it.
		ash += vec3(1.1, 0.2, 0.028) * exp(-r * 3.0) * (1.0 - smoothstep(0.3, 1.3, burn)) * heat;
		vec3 glow = flame(hot) * fire_gain;
		float thickness = dense * span * mix(2.6 * smoke * thinning, 8.0, fire);
		float hidden = 1.0 - exp(-thickness);
		light += clear * hidden * mix(ash, glow, fire);
		clear *= 1.0 - hidden;
		if (clear < 0.03) {
			break;
		}
	}
	float cover = 1.0 - clear;
	if (cover < 0.003) {
		discard;
	}
	light.g += light.r * 0.07 * white_spill;
	light += vec3(0.5, 0.6, 0.45) * max(max(light.r, light.g) - 1.0, 0.0) * white_spill;
	ALBEDO = light;
	ALPHA = cover;
}
