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

// Rocks the camera is flying through or has just left: where each one stands, and
// how far it has faded. See RockSolid.Passage.
uniform vec4 passed[4];

// The eye within the rock's unit volume. W is 0 when the rock is too far away for
// the hull to have opened it, otherwise 1 plus how far the whole rock has faded.
vec4 rock_eye(mat4 model, vec3 eye) {
	if (rock_size.x <= 0.0) {
		return vec4(0.0);
	}
	vec3 away = eye - model[3].xyz;
	vec3 size = vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz));
	vec3 local = vec3(dot(away, model[0].xyz), dot(away, model[1].xyz), dot(away, model[2].xyz)) / (size * size);
	vec3 unit = (local - rock_from) / rock_size;
	float faded = 0.0;
	for (int i = 0; i < 4; i++) {
		if (distance(passed[i].xyz, model[3].xyz) < 0.5) {
			faded = max(faded, passed[i].w);
		}
	}
	vec3 gap = max(abs(unit - 0.5) - 0.5, vec3(0.0)) * rock_size * size;
	return vec4(unit, length(gap) < 50.0 || faded > 0.0 ? 1.0 + faded : 0.0);
}

// Once the near face has crumbled, the far folds of the same rock would hang in
// the view as black shards. Drop whatever has solid rock in front of it, and the
// entire rock once the camera has gone inside.
bool buried(vec4 eye, vec3 point, float range_m, vec2 pixel) {
	if (eye.w < 0.5) {
		return false;
	}
	vec3 unit = (point - rock_from) / rock_size;
	float grain = screen_grain(pixel);
	if (eye.w - 1.0 > grain) {
		return true;
	}
	float thick = 0.0;
	for (int i = 0; i < 14; i++) {
		thick += smoothstep(0.55, 0.95, texture(rock_volume, mix(eye.xyz, unit, (float(i) + grain) / 14.0)).r);
	}
	return thick / 14.0 * range_m > mix(9.0, 20.0, grain);
}
