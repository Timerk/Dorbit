shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// One shared material; each glow quad sets its own tint, fade and shape.
instance uniform vec4 tint : source_color = vec4(0.25, 0.8, 1.0, 1.0);
instance uniform float opacity = 1.0;
instance uniform float energy = 1.0; // Above 1.0 the white core feeds HDR bloom.
instance uniform bool beam = false;
instance uniform bool ring = false; // Expanding shockwave band instead of a soft disc.
instance uniform bool star = false; // Four-point flare for muzzle flashes and impacts.

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	if (beam) {
		up = normalize(MODEL_MATRIX[1].xyz);
		vec3 sideways = cross(up, INV_VIEW_MATRIX[3].xyz - center);
		right = length(sideways) > 0.001 ? normalize(sideways) : INV_VIEW_MATRIX[0].xyz;
	}
	vec3 world = center + right * VERTEX.x * length(MODEL_MATRIX[0].xyz)
		+ up * VERTEX.y * length(MODEL_MATRIX[1].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = beam ? abs(p.x) : length(p);
	float halo = pow(max(0.0, 1.0 - radius), 3.0);
	float core = exp(-radius * radius * 110.0);
	if (star) {
		// Thin cross rays plus a tighter diagonal pair, like a lens catching a hot point.
		float rays = exp(-abs(p.y) * 60.0) * pow(max(0.0, 1.0 - abs(p.x)), 2.0)
			+ exp(-abs(p.x) * 60.0) * pow(max(0.0, 1.0 - abs(p.y)), 2.0);
		vec2 d = vec2(p.x + p.y, p.x - p.y) * 0.7071;
		rays += 0.35 * (exp(-abs(d.y) * 80.0) * pow(max(0.0, 1.0 - abs(d.x) * 1.6), 2.0)
			+ exp(-abs(d.x) * 80.0) * pow(max(0.0, 1.0 - abs(d.y) * 1.6), 2.0));
		halo = halo * 0.8 + rays * 0.6;
		core = exp(-radius * radius * 60.0);
	}
	if (ring) {
		float band = (radius - 0.85) * 14.0;
		float edge = (radius - 0.88) * 40.0;
		halo = exp(-band * band) * 0.6 + exp(-edge * edge) * 0.4;
		core = 0.0;
	}
	float ends = beam ? smoothstep(0.0, 0.07, UV.y) * smoothstep(0.0, 0.07, 1.0 - UV.y) : 1.0;
	float fade = ends * opacity * tint.a;
	vec3 color = tint.rgb * halo * 0.65 + mix(tint.rgb, vec3(1.0), 0.8) * core * 0.35 * energy;
	// Additive output: premultiply so the shared alpha never clips the HDR core.
	ALBEDO = color * fade * max(1.0, energy * 0.5);
	ALPHA = 1.0;
}
