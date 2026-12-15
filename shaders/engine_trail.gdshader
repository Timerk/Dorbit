shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Engine trail ribbon built by ShipExhaust from each nozzle's world-space history, so it
// curves along the path actually flown. Each vertex carries a centreline point:
// VERTEX is the point in world space (the trail node sits at the origin), NORMAL the
// direction towards the nozzle, UV (along 0 at the nozzle .. 1 at the tail, side -1/+1),
// UV2 (half width in metres, heat) and COLOR.r the boost the gas was emitted with.
// The vertex stage turns the strip to face the camera and frays the tail; the fragment
// stage keeps the body faint and patchy so it reads as gas, not a solid beam.

uniform vec4 core_color : source_color = vec4(0.82, 0.97, 1.0, 1.0);
instance uniform vec4 ion_color : source_color = vec4(0.16, 0.48, 1.0, 1.0);
instance uniform float core_spacing = 0.0;
instance uniform float core_decay = 2.6;
uniform vec4 boost_color : source_color = vec4(0.42, 0.76, 1.0, 1.0);
uniform vec4 tail_color : source_color = vec4(0.06, 0.16, 0.55, 1.0);
// Renderer tuning set once on the shared material (CombatVfx.tune_material): Forward+
// tonemaps the HDR frame with ACES and blooms, Compatibility tonemaps each material, so
// it takes less core energy (no white clip) and more body in the cool tail.
uniform float energy = 1.6;
uniform float tail_gain = 1.0;
instance uniform float seed = 0.0;

varying float along;
varying float side;
varying float heat;
varying float boost;
varying float view_fade;

float hash1(float x) {
	return fract(sin(x * 127.1) * 43758.5453);
}
float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash1(i), hash1(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	along = UV.x;
	side = UV.y;
	heat = UV2.y;
	boost = COLOR.r;
	vec3 center = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 toward = normalize(mat3(MODEL_MATRIX) * NORMAL);
	vec3 to_camera = CAMERA_POSITION_WORLD - center;
	vec3 across = cross(toward, to_camera);
	float across_length = length(across);
	float side_view = across_length / max(length(to_camera), 0.0001);
	across = across_length > 0.0001 ? across / across_length : INV_VIEW_MATRIX[0].xyz;
	float half_width = UV2.x;
	// Turbulence frays the older gas sideways; the nozzle end stays collimated.
	float drift = (noise1(along * 3.1 - TIME * 5.0 + seed * 13.0) - 0.5) * 2.0;
	vec3 lift = cross(across, toward);
	float sway = (noise1(along * 2.3 - TIME * 4.1 + seed * 29.0 + 7.0) - 0.5) * 2.0;
	center += (across * drift + lift * sway) * half_width * 1.6 * along * along;
	vec3 world = center + across * side * half_width;
	vec4 view = VIEW_MATRIX * vec4(world, 1.0);
	// A ribbon stacking end-on over the drive throat contributes very little.
	// Sections that curl out to the side stay visible.
	view_fade = smoothstep(1.0, 4.0, -view.z) * mix(0.14, 1.0, smoothstep(0.12, 0.65, side_view));
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	float x = abs(side);
	// Gas, not a beam: a soft, dim sheath with no hard edge, and a hot core only in the
	// first stretch behind the nozzle, where it continues the plume.
	float sheath = exp(-x * x * 2.6) * (1.0 - smoothstep(0.7, 1.0, x));
	// Gas from an annular or divided throat merges into a single stream.
	float split = core_spacing * (1.0 - smoothstep(0.02, 0.37, along));
	float edge = x - split;
	float core = exp(-edge * edge * (10.0 + 92.0 * split)) * pow(max(0.0, 1.0 - along * core_decay), 2.0);
	// Pulses travel down the trail; boost packs them tighter and faster.
	float pulse = 0.8 + 0.2 * sin((along * mix(7.0, 11.0, boost) - TIME * mix(9.0, 15.0, boost)) * 3.14159 + seed * 5.0);
	// Patchy breakup along the length: the ribbon tears into drifting clumps and wisps.
	float clumps = noise1(along * 9.0 - TIME * 6.0 + seed * 17.0);
	float wisps = noise1(along * 21.0 - TIME * 13.0 + side * 2.7 + seed * 31.0);
	float breakup = mix(1.0, smoothstep(0.25, 0.9, clumps * 0.6 + wisps * 0.6) * 1.2, smoothstep(0.05, 0.45, along));
	float flicker = 0.88 + 0.12 * noise1(TIME * 31.0 + seed * 23.0);
	// Fades in just behind the nozzle flare and dies away well before the tail point.
	float fade = smoothstep(0.01, 0.095, along) * pow(1.0 - along, 2.0);
	vec3 body = mix(ion_color.rgb, boost_color.rgb, boost * 0.38);
	vec3 hot = mix(core_color.rgb, body, 0.32 + 0.68 * smoothstep(0.0, 0.35, along));
	vec3 cool = mix(body, tail_color.rgb, smoothstep(0.15, 0.8, along));
	float core_gain = OUTPUT_IS_SRGB ? 0.55 : 0.8;
	vec3 color = hot * core * core_gain + cool * sheath * 0.32 * mix(1.0, tail_gain, along);
	ALBEDO = color * energy * fade * breakup * flicker * pulse * heat * view_fade;
	ALPHA = 1.0;
}
