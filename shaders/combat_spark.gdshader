shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Particle draw pass: a soft, camera-facing streak along each particle's Y axis.
// The particle process aligns Y with velocity; colour comes from its colour ramp.

instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform float size_scale = 1.0; // Velocity alignment drops emitter scale; the burst size returns here.
uniform float energy = 2.5;
uniform float hdr_gain = 1.0; // Renderer tuning set on the shared material.
uniform float streak_width = 0.08;
uniform float streak_length = 1.0;
uniform bool round_shape = false; // Soft glowing dot instead of a streak.
uniform bool spark = false;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = MODEL_MATRIX[1].xyz;
	float scale = length(axis);
	axis = scale > 0.0001 ? axis / scale : vec3(0.0, 1.0, 0.0);
	scale *= size_scale;
	vec3 sideways = cross(axis, INV_VIEW_MATRIX[3].xyz - center);
	vec3 right = length(sideways) > 0.001 ? normalize(sideways) : INV_VIEW_MATRIX[0].xyz;
	// Hot chips trail short tails. Only a few are long, and the tails contract
	// as they slow. Shield shards and floating embers keep their own profiles.
	float trail = streak_length;
	if (spark) {
		float chip = fract((float(INSTANCE_ID) + 0.5) * 0.618034);
		trail *= (0.28 + chip * chip) * (1.0 - 0.8 * clamp(INSTANCE_CUSTOM.y, 0.0, 1.0));
	}
	vec3 world = center + right * VERTEX.x * scale * streak_width + axis * VERTEX.y * scale * trail;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	// Hot leading tip, cooler tail.
	float tail = mix(0.35, 1.0, 1.0 - UV.y);
	float shape = pow(max(0.0, 1.0 - abs(p.x)), 2.0) * (1.0 - smoothstep(0.6, 1.0, abs(p.y)));
	float core = exp(-p.x * p.x * 14.0);
	if (round_shape) {
		float radius = length(p);
		shape = pow(max(0.0, 1.0 - radius), 2.5);
		core = exp(-radius * radius * 12.0);
		tail = 1.0;
	}
	vec3 color = COLOR.rgb * tint.rgb;
	float white = spark ? 0.28 * tail * tail : 0.45;
	ALBEDO = mix(color, vec3(1.0), core * white) * shape * tail * COLOR.a * tint.a * energy * hdr_gain;
	ALPHA = 1.0;
}
