// Point under fire. Scenery between it and the camera clears, because none of
// this rock can stop a shot.
uniform vec4 sightline = vec4(0.0);
// Where a closed rock is solid, over the bounds of its mesh. See rock_solid.gd.
// Open hulls and pit walls leave the size at zero.
uniform sampler3D rock_volume : filter_linear, repeat_disable, hint_default_black;
uniform vec3 rock_from = vec3(0.0);
uniform vec3 rock_size = vec3(0.0);

float screen_grain(vec2 pixel) {
	return fract(52.982919 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

// Scenery the server knows nothing about must never look like an obstacle at the
// moment a ship reaches it. It crumbles ahead of the hull and along the line
// of fire, breaking up in patches instead of fading evenly.
bool crumbled(vec3 delta, vec3 eye, float lump, vec2 pixel) {
	float cover = smoothstep(26.0, 46.0, length(delta));
	if (sightline.w > 0.0) {
		vec3 ray = sightline.xyz - eye;
		float t = clamp(dot(delta, ray) / max(dot(ray, ray), 0.01), 0.0, 1.0);
		if (t > 0.0 && t < 1.0) {
			cover = min(cover, smoothstep(7.0, 15.0, length(delta - ray * t)));
		}
	}
	return cover < 1.0 && cover <= clamp(mix(screen_grain(pixel), lump, 0.72), 0.01, 0.99);
}

// The eye within the rock's unit volume. W is 0 when the rock is too far away for
// the hull to have opened it, otherwise 1 plus the share of solid rock around the
// eye: about a half at a wall, 1 well inside.
vec4 rock_eye(mat4 model, vec3 eye) {
	if (rock_size.x <= 0.0) {
		return vec4(0.0);
	}
	vec3 away = eye - model[3].xyz;
	vec3 size = vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz));
	vec3 local = vec3(dot(away, model[0].xyz), dot(away, model[1].xyz), dot(away, model[2].xyz)) / (size * size);
	vec3 unit = (local - rock_from) / rock_size;
	vec3 gap = max(abs(unit - 0.5) - 0.5, vec3(0.0)) * rock_size * size;
	if (length(gap) >= 50.0) {
		return vec4(0.0);
	}
	vec3 reach = 12.0 / (rock_size * size);
	float around = 0.0;
	for (int i = 0; i < 14; i++) {
		vec3 way = i < 8 ? vec3(float(i & 1), float((i >> 1) & 1), float((i >> 2) & 1)) * 1.16 - 0.58 : vec3(0.0);
		if (i >= 8) {
			way[(i - 8) / 2] = (i & 1) == 0 ? 1.0 : -1.0;
		}
		vec3 at = unit + way * reach;
		vec3 out_of = abs(at - 0.5);
		if (max(out_of.x, max(out_of.y, out_of.z)) < 0.5) {
			around += smoothstep(0.3, 0.7, textureLod(rock_volume, at, 0.0).r);
		}
	}
	return vec4(unit, 1.0 + around / 14.0);
}

// Once the near face has crumbled, the far folds of the same rock would hang in
// the view as black shards. Drop whatever has solid rock in front of it, and the
// entire rock while the eye is inside: near its far wall little rock is left ahead.
bool buried(vec4 eye, vec3 point, float range_m, vec2 pixel) {
	if (eye.w < 0.5) {
		return false;
	}
	vec3 unit = (point - rock_from) / rock_size;
	float grain = screen_grain(pixel);
	float inside = eye.w - 1.0;
	if (smoothstep(0.27, 0.58, inside) > grain) {
		return true;
	}
	float thick = 0.0;
	for (int i = 0; i < 14; i++) {
		thick += smoothstep(0.55, 0.95, texture(rock_volume, mix(eye.xyz, unit, (float(i) + grain) / 14.0)).r);
	}
	return thick / 14.0 * range_m > mix(9.0, 20.0, grain) * mix(1.0, 0.3, smoothstep(0.1, 0.45, inside));
}
