shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Hot gases stripped from a departing plate. Each ribbon spans its actual
// flight path, with an eroding, cold tail and a boiling flame at the head.
instance uniform float progress = 0.0;
instance uniform float seed = 0.0;

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	vec4 n = dot(i, vec2(1.0, 37.0)) + vec4(0.0, 1.0, 37.0, 38.0);
	vec4 r = fract(sin(n + seed) * 4375.5);
	return mix(mix(r.x, r.y, f.x), mix(r.z, r.w, f.x), f.y);
}

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	float u = UV.x;
	float v = UV.y * 2.0 - 1.0;
	vec2 q = vec2(u * (3.0 + 8.0 * t) + t * 1.4, v * 3.7);
	float billow = noise(q) * 0.68 + noise(q * 2.7 + t) * 0.32;
	float curl = (noise(vec2(q.x * 0.72, 0.0)) - 0.5) * 0.66;
	float y = abs(v + curl * (1.0 - u));
	float width = (0.18 + billow * 1.04) * (1.0 - u * 0.30);
	float edge = (1.0 - smoothstep(0.24, 1.0, y / width)) * (1.0 - smoothstep(0.79, 1.0, abs(v)));
	float plume = smoothstep(0.0, 0.26, u) * (1.0 - smoothstep(0.84, 0.99, u));
	float opacity = edge * plume * smoothstep(0.025, 0.14, t) * (1.0 - smoothstep(0.63, 1.0, t));
	float flame = smoothstep(0.25, 1.05, u * 0.86 + billow * 0.83 - y - t * t * 0.69);
	vec3 soot = vec3(0.11, 0.073, 0.064) * (0.35 + billow);
	vec3 fire = vec3(3.2, 0.42, 0.028) + vec3(0.9, 1.5, 0.42) * pow(flame, 6.0);
	float cooling = 1.0 - 0.88 * smoothstep(0.23, 0.51, t);
	ALBEDO = mix(soot, fire, flame * flame * cooling) * opacity;
	ALPHA = opacity;
}
