shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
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

varying float along;
varying float view_depth;
varying float start_depth;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(MODEL_MATRIX[1].xyz);
	vec3 sideways = cross(axis, INV_VIEW_MATRIX[3].xyz - center);
	vec3 right = length(sideways) > 0.001 ? normalize(sideways) : INV_VIEW_MATRIX[0].xyz;
	vec3 world = center + right * VERTEX.x * length(MODEL_MATRIX[0].xyz) + axis * VERTEX.y * length(MODEL_MATRIX[1].xyz);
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
	float x = abs(UV.x * 2.0 - 1.0 + wobble);
	// Narrow either end near the chase camera, including incoming fire.
	// Distant shots need the full profile to survive pixel sampling.
	float distance_fade = smoothstep(15.0, 46.0, view_depth);
	float width = mix(1.0, 0.35, t) * mix(0.65, 1.0, distance_fade);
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
	vec3 hue = clamp(mix(vec3(dot(tint.rgb, vec3(0.2126, 0.7152, 0.0722))), tint.rgb, tint_saturation), 0.0, 1.0);
	// Reserve the HDR boost for the filament. Keep the broader layers in
	// cartridge colour, especially where several shots cross near the nose.
	vec3 color = mix(hue, white, core_white) * core * energy * hdr_gain;
	float body = inner * energy * 0.55 * mix(1.0, hdr_gain, 0.2);
	color += hue * (body + halo * 0.9 * halo_gain) * mix(0.55, 1.0, distance_fade);
	color += mix(hue, white, 0.35) * flare * (1.0 + core * 4.0) * exp(-x * x * 10.0) * 1.6;
	// Roll off the HDR peak where the travelling pulse meets the core.
	// Preserve hue across the shoulder, especially for incoming red fire.
	float peak = max(color.r, max(color.g, color.b));
	color /= 1.0 + max(peak - 2.0, 0.0) * 0.24;
	ALBEDO = color * fade * ends * tint.a;
	ALPHA = 1.0;
}
