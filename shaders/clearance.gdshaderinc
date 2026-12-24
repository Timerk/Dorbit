// Point under fire. Scenery between it and the camera clears, because none of
// this rock can stop a shot.
uniform vec4 sightline = vec4(0.0);
// Centre and half size of a closed rock's mesh. Zero for open hulls and pit walls.
uniform vec3 shell_center = vec3(0.0);
uniform vec3 shell_half = vec3(0.0);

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

// A camera inside a large rock would see its far folds as black shards. How much
// of the whole rock to keep: 0 when the eye is inside, 1 once it is clear of the corners.
float shell_cover(mat4 model, vec3 eye) {
	if (shell_half.x <= 0.0) {
		return 1.0;
	}
	vec3 away = eye - model[3].xyz;
	vec3 local = vec3(dot(away, model[0].xyz) / dot(model[0].xyz, model[0].xyz),
		dot(away, model[1].xyz) / dot(model[1].xyz, model[1].xyz),
		dot(away, model[2].xyz) / dot(model[2].xyz, model[2].xyz));
	return smoothstep(0.88, 1.22, length((local - shell_center) / shell_half));
}
