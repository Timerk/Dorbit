shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// One draw for all drives of an alien (AlienDrive). Each MultiMesh instance is a nozzle:
// its transform holds the position and radius, INSTANCE_CUSTOM (seed, slot width). The
// mesh carries a jet strip (UV2.x = 0, UV along and across) that turns about its axis to
// face the camera, and a throat quad (UV2.x = 1) that covers the view along the axis.

instance uniform vec4 gas : source_color = vec4(1.0, 0.5, 0.2, 1.0);
instance uniform float throttle : hint_range(0.0, 1.0) = 0.2;
instance uniform float reach = 14.0; // Jet length at full thrust, in nozzle radii.
instance uniform vec2 bend = vec2(0.0); // Sideways drift of the tail, in jet lengths.

varying float part;
varying float seed;
varying float broadside;

float hash1(float x) {
	return fract(sin(x * 127.1) * 43758.5453);
}

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash1(i), hash1(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	part = UV2.x;
	seed = INSTANCE_CUSTOM.x;
	float slot = INSTANCE_CUSTOM.y;
	float radius = length(MODEL_MATRIX[0].xyz);
	vec3 aft = normalize(MODEL_MATRIX[2].xyz);
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 to_camera = normalize(CAMERA_POSITION_WORLD - center);
	float end_on = dot(aft, to_camera);
	broadside = smoothstep(0.08, 0.6, sqrt(max(1.0 - end_on * end_on, 0.0)));
	vec3 world;
	if (part < 0.5) {
		float along = UV.x;
		float span = radius * reach * mix(0.22, 1.0, throttle);
		vec3 right = normalize(MODEL_MATRIX[0].xyz);
		vec3 up = normalize(MODEL_MATRIX[1].xyz);
		float flutter = (noise1(along * 3.0 - TIME * 7.0 + seed * 11.0) - 0.5) * 0.06;
		vec3 drift = (right * (bend.x + flutter) + up * bend.y) * along * along * span;
		center += aft * (along * span + radius * 0.1) + drift;
		vec3 across = cross(aft, CAMERA_POSITION_WORLD - center);
		across = length(across) > 0.0001 ? normalize(across) : INV_VIEW_MATRIX[0].xyz;
		// A slot nozzle looks as wide as its long side only when that side faces the camera.
		float wide = mix(1.0, slot, abs(dot(across, up)));
		float taper = mix(1.25, 0.38, pow(along, 0.7)) * (0.8 + 0.3 * throttle);
		world = center + across * (UV.y * radius * taper * wide);
	} else {
		float size = radius * mix(2.1, 3.0, throttle);
		world = center + to_camera * radius * 0.5 + (INV_VIEW_MATRIX[0].xyz * UV.x + INV_VIEW_MATRIX[1].xyz * UV.y) * size;
		// Seen from ahead the throat is behind the cowl.
		broadside = smoothstep(-0.25, 0.35, end_on);
	}
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
}

void fragment() {
	float flicker = 0.9 + 0.1 * noise1(TIME * 26.0 + seed * 17.0);
	vec3 white = mix(gas.rgb, vec3(1.0, 0.97, 0.92), 0.72);
	vec3 color;
	if (part < 0.5) {
		float x = abs(UV.y);
		float along = clamp(UV.x, 0.0, 1.0);
		float sheath = exp(-x * x * 3.6) * (1.0 - smoothstep(0.75, 1.0, x));
		float core = exp(-x * x * mix(26.0, 70.0, along)) * pow(1.0 - along, 2.4);
		// Standing shock cells in the hot stretch, then torn gas.
		float cells = pow(0.5 + 0.5 * cos(along * 34.0 * (1.15 - 0.35 * throttle)), 3.0) * exp(-along * 5.0) * throttle;
		float torn = noise1(along * 8.0 - TIME * 9.0 + seed * 23.0) * 0.7 + noise1(along * 19.0 + UV.y * 2.1 - TIME * 17.0 + seed * 5.0) * 0.5;
		float body = mix(1.0, smoothstep(0.15, 0.95, torn) * 1.25, smoothstep(0.12, 0.7, along));
		float fade = smoothstep(0.0, 0.03, along) * pow(1.0 - along, 1.7);
		color = gas.rgb * sheath * body * 0.95 + white * core * (0.9 + 1.6 * cells);
		color *= fade * mix(0.1, 1.0, broadside) * mix(0.35, 1.35, throttle);
	} else {
		float r = length(UV);
		float halo = exp(-r * r * 6.5) * (1.0 - smoothstep(0.8, 1.0, r));
		float throat = exp(-r * r * 60.0);
		color = (gas.rgb * halo * 0.55 + white * throat * 0.8) * mix(0.4, 1.3, throttle) * broadside;
	}
	color *= flicker * (OUTPUT_IS_SRGB ? 0.8 : 1.7);
	// Coverage follows the light, so transparent viewports (contract preview) show no quads.
	ALPHA = clamp(max(color.r, max(color.g, color.b)), 0.0001, 1.0);
	ALBEDO = color / ALPHA;
}
