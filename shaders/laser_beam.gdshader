shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Layered laser bolt on a camera-facing ribbon: +Y points from the muzzle to the target.
// A white-hot core sits inside a coloured falloff; energy noise scrolls toward the
// target and a bright bolt head races ahead before the beam thins and fades.

instance uniform vec4 tint : source_color = vec4(0.5, 0.9, 1.0, 1.0);
instance uniform float progress = 0.0; // 0 when fired, 1 when the beam has faded.
instance uniform float beam_length = 10.0; // World metres, keeps noise scale constant.
instance uniform float seed = 0.0;
uniform float energy = 3.2; // Core brightness above 1.0 feeds HDR bloom.
// Renderer tuning, set once on the shared material: Forward+ tonemaps the whole HDR
// frame (ACES), so it needs a hotter core and a wider soft halo for bloom to catch.
uniform float hdr_gain = 1.0;
uniform float halo_scale = 1.0; // Ribbon width multiplier; the core keeps its width.
// Compatibility tonemaps each additive material on its own, which bleaches a hot core to
// white and sinks a dim halo into black: it resaturates the tint and lifts the halo.
uniform float tint_saturation = 1.0;
uniform float halo_gain = 1.0;
uniform float core_white = 1.0; // How white the core runs; Compatibility keeps some hue.

instance uniform vec4 plasma : source_color = vec4(1.0);
instance uniform float fork = 0.0;
instance uniform bool crossfire = false;
varying float spread;
varying float lateral;
varying float separation;
varying float along;
varying float view_depth;
varying float start_depth;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(MODEL_MATRIX[1].xyz);
	vec3 sideways = cross(axis, INV_VIEW_MATRIX[3].xyz - center);
	vec3 right = length(sideways) > 0.001 ? normalize(sideways) : INV_VIEW_MATRIX[0].xyz;
	// As the ships align, let the fork close before its arcs overlap the hit.
	vec4 a = PROJECTION_MATRIX * VIEW_MATRIX * vec4(center - MODEL_MATRIX[1].xyz * 0.5, 1.0);
	vec4 b = PROJECTION_MATRIX * VIEW_MATRIX * vec4(center + MODEL_MATRIX[1].xyz * 0.5, 1.0);
	vec2 span = (a.xy / max(a.w, 0.01) - b.xy / max(b.w, 0.01)) * VIEWPORT_SIZE;
	separation = smoothstep(0.10, 0.46, length(span) / VIEWPORT_SIZE.y);
	vec3 spine = center + MODEL_MATRIX[1].xyz * VERTEX.y;
	// Reserve space in pixels for the opening hooks even on foreshortened shots.
	float depth = max(0.0, -(VIEW_MATRIX * vec4(spine, 1.0)).z);
	float radius = length(MODEL_MATRIX[0].xyz) * 0.5;
	spread = max(1.0, fork * (0.53 + depth * 0.031) / radius);
	// Interpolate the signed offset itself. Multiplying two interpolants
	// bends the core at the triangle seam when the far end is wider.
	lateral = VERTEX.x * 2.0 * spread;
	vec3 world = spine + right * lateral * radius;
	vec4 view = VIEW_MATRIX * vec4(world, 1.0);
	view_depth = -view.z;
	start_depth = -(VIEW_MATRIX * vec4(center - MODEL_MATRIX[1].xyz * 0.5, 1.0)).z;
	POSITION = PROJECTION_MATRIX * view;
	along = VERTEX.y + 0.5;
}

float wave(float x) {
	return 0.5 + 0.5 * sin(x);
}

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	float metres = along * beam_length;
	// Heat shimmer: the profile wobbles slightly along the bolt.
	float wobble = (wave(metres * 0.6 - TIME * 30.0 + seed * 9.0) - 0.5) * 0.025;
	float transverse = abs(lateral) / spread;
	float x = abs(lateral + wobble);
	// Narrow either end near the chase camera, including incoming fire.
	// Distant shots need the full profile to survive pixel sampling.
	float distance_fade = smoothstep(15.0, 46.0, view_depth);
	// The narrower hostile fork needs a red edge even when a gold pulse
	// crosses it. Preserve the white filament and trim the surrounding haze.
	bool incoming = fork > 0.0 && fork < 0.5;
	float width = mix(1.0, 0.35, t) * mix(0.65, 1.0, distance_fade);
	// At long range cover at least one sample on the last span.
	width += fork * smoothstep(45.0, 180.0, view_depth) * 0.55 * (1.0 - t);
	if (crossfire) {
		width *= 0.62;
	}
	x /= width;
	// Energy noise scrolls from muzzle to target.
	float flow = wave(metres * 0.9 - TIME * 95.0 + seed * 21.0) * wave(metres * 2.3 - TIME * 61.0 + seed * 5.0);
	float tight = halo_scale * halo_scale;
	float core = exp(-x * x * 160.0 * tight);
	float inner = exp(-x * x * 18.0 * tight) * (0.75 + 0.5 * flow);
	float halo = pow(max(0.0, 1.0 - x), 2.2) * (0.6 + 0.6 * flow);
	// Contact is instantaneous. A pulse races over the connected filament,
	// then the tail burns away from the muzzle. Grade in projected distance
	// so a foreshortened bolt doesn't cross the screen in one frame.
	float projected = 1.0 - (1.0 - along) * max(start_depth, 0.01) / max(view_depth, 0.01);
	float lead = (projected - t * 1.85) / 0.112;
	float flare = exp(-lead * lead);
	float ends = smoothstep(0.0, 0.12, metres) * smoothstep(0.0, 0.12, beam_length - metres);
	float tail = smoothstep(t * 1.9 - 0.95, t * 1.9 - 0.55, projected);
	float fade = (1.0 - smoothstep(0.15, 1.0, t)) * mix(0.12, 1.0, tail);
	vec3 white = vec3(1.0, 0.98, 0.95);
	vec3 pigment = fork > 0.0 ? plasma.rgb : tint.rgb;
	vec3 hue = clamp(mix(vec3(dot(pigment, vec3(0.2126, 0.7152, 0.0722))), pigment, tint_saturation), 0.0, 1.0);
	// Reserve the HDR boost for the filament. Keep the broader layers in
	// cartridge colour, especially where several shots cross near the nose.
	vec3 color = mix(mix(hue, tint.rgb, 0.28 * fork), white, core_white) * core * energy * hdr_gain;
	float body = inner * energy * 0.55 * mix(1.0, hdr_gain, 0.2);
	if (crossfire) {
		halo *= 0.10;
		body *= 0.45;
	}
	if (incoming) {
		color *= vec3(1.0, 0.32, 0.20);
		body *= 0.82;
		halo *= 0.44;
	}
	color += hue * (body + halo * 0.9 * halo_gain) * mix(0.55, 1.0, distance_fade);
	color += mix(hue, white, 0.35) * flare * (1.0 + core * 4.0) * exp(-x * x * 10.0) * 1.6;
	if (fork > 0.0) {
		// Split the discharge into two curved, tapering jaws. Their tips
		// narrow as the pressure pulse leaves the muzzle.
		float u = clamp(projected, 0.0, 1.0);
		float opening = 0.46 + 0.54 * sin(3.14159 * min(1.0, t * 1.55));
		float s = clamp(u / (0.18 + 0.17 * opening), 0.0, 1.0);
		float hook = pow(s, 0.83) * (1.0 - 0.86 * s) * 2.17 * opening;
		float y = transverse / (mix(0.46, 1.0, separation) * (incoming ? 0.64 : 1.0)) + (flow - 0.25) * 0.045;
		// Avoid flattening the outer contour at the edge of the ribbon.
		float aa = max(fwidth(y), 0.008);
		float jaw = abs(y - hook);
		float blade = 1.0 - smoothstep(0.0, 0.073 * (1.0 - s) + aa, jaw);
		float foil = exp(-abs(y - hook * 0.76) * 13.0) * (0.4 + flow);
		float crown = (blade * 2.7 + foil * 0.55 + exp(-jaw * 16.0)) * (1.0 - smoothstep(0.62, 1.0, s));
		// Two hollow, separately travelling lozenges pinch onto the spine.
		float head = t * 1.48 + 0.12;
		float ridge = max(1.0 - abs(u - head) / 0.155, 0.78 - abs(u - head + 0.31) / 0.15);
		float gap = abs(y - ridge * 0.39);
		float sheath = (1.0 - smoothstep(0.0, aa + 0.065, gap)) * 1.9 + exp(-gap * 12.0) * 0.85;
		float window = (1.0 - smoothstep(0.85, 1.0, y)) * smoothstep(0.0, 0.025, u);
		window *= 1.0 - smoothstep(0.9, 1.0, u);
		if (crossfire) {
			// A gold crown at the muzzle, a compact red travelling pulse.
			// Leave the long shared span clear of both sets of hooks.
			window *= incoming ? 0.0 : (1.0 - smoothstep(0.09, 0.28, u));
			color += hue * (1.0 + 1.8 * flare) * (1.0 - smoothstep(0.65, 1.65, abs(lateral) / max(fwidth(lateral), 0.0001)));
		}
		color += (hue + vec3(0.04)) * window * separation * (crown + sheath * smoothstep(0.0, 0.22, ridge));
	}
	// Roll off the HDR peak where the travelling pulse meets the core.
	float peak = max(color.r, max(color.g, color.b));
	color /= 1.0 + max(peak - 2.0, 0.0) * 0.24;
	ALBEDO = color * fade * ends * tint.a;
	// Keep the incoming filament distinct through crossing fire. A narrow
	// absorptive rim follows its fade. All other light remains additive.
	float rim = abs(lateral) / max(fwidth(lateral), 0.0001);
	float mask = 1.0 - smoothstep(2.4, 4.1, rim);
	ALPHA = incoming && crossfire ? mask * ends * smoothstep(0.0, 0.5, fade) : 0.0;
}
