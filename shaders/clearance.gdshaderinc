// Point under fire. Scenery between it and the camera clears, because none of
// this rock can stop a shot.
uniform vec4 sightline = vec4(0.0);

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
