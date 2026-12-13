shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// Particle draw pass for kill and hull-hit debris: small charred hull chunks that tumble
// as they fly and whose torn edges glow briefly, cooling through orange and dull red to
// black. The draw mesh holds the three fragment shapes of CombatVfx.hull_fragment
// (COLOR.g = shape / 2, COLOR.r = 1 on torn edges); each particle keeps one shape and
// collapses the other two, so one emitter mixes plates, shards and chunks.

instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform float size_scale = 1.0; // Set by the pool for streak looks; unused here.
uniform float glow_gain = 1.0; // Renderer tuning (CombatVfx.tune_material).
uniform float cooling = 0.45; // Lifetime fraction over which the edges cool to black.

varying vec3 local_position;
varying float edge;
varying float heat;
varying float grain_seed;

float hash1(float x) {
	return fract(sin(x * 127.1) * 43758.5453);
}
float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float noise3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// Rodrigues rotation of `v` about the unit `axis`.
vec3 spin(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}

void vertex() {
	float id = float(INSTANCE_ID);
	float shape = floor(COLOR.g * 2.0 + 0.5);
	float pick = mod(floor(hash1(id * 3.17 + 0.5) * 3.0), 3.0);
	float age = INSTANCE_CUSTOM.y;
	// Each particle tumbles about its own axis at its own rate, slowing a little.
	vec3 axis = normalize(vec3(hash1(id + 1.3), hash1(id + 7.9), hash1(id + 4.1)) - 0.5 + vec3(0.0, 0.001, 0.0));
	float rate = mix(5.0, 16.0, hash1(id + 2.6)) * (hash1(id + 9.4) > 0.5 ? 1.0 : -1.0);
	float angle = rate * (age - age * age * 0.25) * 2.5 + hash1(id + 5.5) * 6.2831;
	vec3 stretch = vec3(mix(0.7, 1.3, hash1(id + 11.0)), mix(0.7, 1.3, hash1(id + 12.0)), mix(0.7, 1.3, hash1(id + 13.0)));
	local_position = VERTEX;
	VERTEX = spin(VERTEX * stretch, axis, angle);
	NORMAL = spin(NORMAL / stretch, axis, angle);
	if (abs(shape - pick) > 0.5) {
		VERTEX = vec3(0.0); // Not this particle's shape.
	}
	edge = COLOR.r;
	heat = 1.0 - smoothstep(0.0, cooling, age);
	grain_seed = hash1(id + 17.0) * 37.0;
}

void fragment() {
	vec3 p = local_position * 7.0 + grain_seed;
	float grain = noise3(p);
	float soot = noise3(p * 2.7 + 5.0);
	// Charred hull: near-black metal with patches of burnt grey paint that catch the sun.
	ALBEDO = mix(vec3(0.03, 0.028, 0.027), vec3(0.16, 0.15, 0.145), smoothstep(0.4, 0.8, soot)) * tint.rgb;
	METALLIC = 0.35;
	ROUGHNESS = 0.55 + grain * 0.35;
	SPECULAR = 0.5;
	// Torn edges and a few cracks glow while hot.
	float crack = 1.0 - smoothstep(0.0, 0.03, abs(grain - 0.5));
	float glow = max(edge * (0.55 + 0.45 * soot), crack * 0.35);
	float h = clamp(heat, 0.0, 1.0);
	vec3 hot = mix(vec3(0.6, 0.06, 0.01), mix(vec3(1.0, 0.36, 0.06), vec3(1.0, 0.75, 0.4), smoothstep(0.75, 1.0, h)), smoothstep(0.25, 0.8, h));
	EMISSION = hot * glow * h * h * 3.0 * glow_gain;
}
