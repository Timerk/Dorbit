shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Engine trail ribbon built by ShipExhaust from each nozzle's world-space history, so it
// curves along the path actually flown. Each vertex carries a centreline point:
// VERTEX is the point in world space (the trail node sits at the origin), NORMAL the
// direction towards the nozzle, UV (along 0 at the nozzle .. 1 at the tail, side -1/+1),
// UV2 (half width in metres, heat) and COLOR.r the boost the gas was emitted with.
// The vertex stage turns the strip to face the camera and frays the tail.

uniform vec4 core_color : source_color = vec4(0.82, 0.97, 1.0, 1.0);
uniform vec4 plume_color : source_color = vec4(0.16, 0.48, 1.0, 1.0);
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
varying float near_fade;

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
	across = length(across) > 0.0001 ? normalize(across) : INV_VIEW_MATRIX[0].xyz;
	float half_width = UV2.x;
	// Turbulence frays the older gas sideways; the nozzle end stays collimated.
	float drift = (noise1(along * 3.1 - TIME * 5.0 + seed * 13.0) - 0.5) * 2.0;
	vec3 lift = cross(across, toward);
	float sway = (noise1(along * 2.3 - TIME * 4.1 + seed * 29.0 + 7.0) - 0.5) * 2.0;
	center += (across * drift + lift * sway) * half_width * 1.6 * along * along;
	vec3 world = center + across * side * half_width;
	vec4 view = VIEW_MATRIX * vec4(world, 1.0);
	// A last guard against gas right at the lens; ShipExhaust.lens_fade() does the main
	// fade for gas heading towards the camera.
	near_fade = smoothstep(1.0, 4.0, -view.z);
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	float x = abs(side);
	// A hot, narrow core inside a soft glowing sheath, round in cross-section.
	float sheath = pow(max(0.0, 1.0 - x), 1.7);
	float core = exp(-x * x * mix(9.0, 4.0, along));
	// Pulses travel down the trail; boost packs them tighter and faster.
	float pulse = 0.82 + 0.18 * sin((along * mix(7.0, 11.0, boost) - TIME * mix(9.0, 15.0, boost)) * 3.14159 + seed * 5.0);
	// The tail breaks into flickering wisps instead of ending in a clean edge.
	float wisp_noise = noise1(along * 16.0 - TIME * 13.0 + side * 2.3 + seed * 17.0);
	float wisps = mix(1.0, smoothstep(0.2, 0.75, wisp_noise) * 1.5, smoothstep(0.3, 0.95, along));
	float flicker = 0.88 + 0.12 * noise1(TIME * 31.0 + seed * 23.0);
	// Fades in just behind the nozzle flare and out along the length.
	float fade = smoothstep(0.0, 0.03, along) * pow(1.0 - along, 1.5);
	vec3 body = mix(plume_color.rgb, boost_color.rgb, boost);
	vec3 hot = mix(core_color.rgb, body, smoothstep(0.0, 0.55, along));
	vec3 cool = mix(body, tail_color.rgb, smoothstep(0.25, 1.0, along));
	vec3 color = hot * core * pow(1.0 - along, 2.0) * 1.2 + cool * sheath * 0.5 * (1.0 - along * 0.4) * mix(1.0, tail_gain, along);
	ALBEDO = color * energy * fade * wisps * flicker * pulse * heat * near_fade;
	ALPHA = 1.0;
}
