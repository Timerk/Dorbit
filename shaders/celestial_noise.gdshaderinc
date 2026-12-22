float celestial_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.23, 0.37)) * 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

// A soft peak at zero. pow() with a negative base is undefined in GLSL.
float celestial_bell(float x) {
	return exp(-x * x);
}

float celestial_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(celestial_hash(i), celestial_hash(i + vec3(1, 0, 0)), f.x);
	float b = mix(celestial_hash(i + vec3(0, 1, 0)), celestial_hash(i + vec3(1, 1, 0)), f.x);
	float c = mix(celestial_hash(i + vec3(0, 0, 1)), celestial_hash(i + vec3(1, 0, 1)), f.x);
	float d = mix(celestial_hash(i + vec3(0, 1, 1)), celestial_hash(i + vec3(1, 1, 1)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

// Gap between the two nearest cell centres: zero along the borders of a crack network.
float celestial_cells(vec3 p) {
	vec3 base = floor(p);
	vec3 f = fract(p);
	float near = 8.0;
	float next = 8.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 g = vec3(float(x), float(y), float(z));
				vec3 c = base + g;
				vec3 o = vec3(celestial_hash(c), celestial_hash(c + 17.0), celestial_hash(c + 41.0));
				float r = length(g + o - f);
				next = min(next, max(near, r));
				near = min(near, r);
			}
		}
	}
	return next - near;
}
