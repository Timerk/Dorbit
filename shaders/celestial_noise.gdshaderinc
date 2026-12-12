float celestial_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.23, 0.37)) * 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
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
