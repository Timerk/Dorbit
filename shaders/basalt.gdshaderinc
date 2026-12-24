// Fractured basalt for the M1 hunting lane. Each rock carries its own baked
// relief and finish masks; the grain is projected in flight metres, so a chip
// and a cliff share one scale of stone.
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_mask : filter_linear_mipmap, repeat_enable;
// Broad cloud noise. It moves the stone between bare and stained over tens of
// metres and keeps mineral veins to a few places.
uniform sampler2D patches : filter_linear_mipmap, repeat_enable;
uniform vec3 mineral : source_color = vec3(0.62, 0.63, 0.66);
uniform vec3 sun_direction = vec3(-0.61, 0.5, 0.61);
uniform vec3 haze_color : source_color = vec3(0.10, 0.25, 0.42);
// Distance in metres where dust starts to show, and its e-folding length.
uniform vec2 haze_range = vec2(190.0, 1150.0);
uniform float grain_size = 31.0;
uniform bool close_grain = true;
// Point under fire. Scenery between it and the camera clears, because none of
// this rock can stop a shot.
uniform vec4 sightline = vec4(0.0);

varying vec3 grain_point;
varying vec3 grain_facing;
varying vec3 world_point;

// Varyings can only be written from vertex() itself.
#define PLACE \
	vec3 place_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)); \
	grain_point = VERTEX * place_size + MODEL_MATRIX[3].xyz * 0.013; \
	grain_facing = normalize(NORMAL / place_size); \
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

vec3 projection(vec3 facing) {
	vec3 w = abs(normalize(facing));
	w = pow(w, vec3(5.0));
	return w / (w.x + w.y + w.z);
}

// Light scattered into the view by dust between the camera and the rock.
vec4 dust(vec3 sight) {
	float range_m = length(sight);
	float depth = 1.0 - exp(-max(range_m - haze_range.x, 0.0) / haze_range.y);
	vec3 along = sight / max(range_m, 0.01);
	float glow = 0.55 + 0.75 * smoothstep(-0.5, 0.0, -abs(along.y + 0.03));
	vec3 tint = haze_color * glow;
	tint += vec3(0.030, 0.022, 0.016) * pow(max(dot(along, sun_direction), 0.0), 6.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Colours are display-encoded here, but the renderer expects linear FOG.
	// It also lacks the Cinematic grade that deepens the darkest blues.
	tint = 0.42 * mix(tint / 12.92, pow((tint + 0.055) / 1.055, vec3(2.4)), step(0.04045, tint));
#endif
	return vec4(tint, depth * 0.86);
}

// Unlit side: the blue nebula fills the shadow and catches grazing planes.
vec3 bounce(vec3 n, vec3 view, float open) {
	float away = 0.5 - 0.5 * dot(n, sun_direction);
	float graze = 1.0 - clamp(dot(n, view), 0.0, 1.0);
	// Planetshine and the open nebula both come from outbound and above.
	float open_sky = 0.62 + 0.38 * dot(n, vec3(0.25, 0.35, -0.90));
	// Sun-facing stone in another rock's shadow keeps a little of that fill.
	return vec3(0.40, 0.76, 1.32) * (0.46 + 1.0 * away * away) * open_sky * (0.62 + 2.1 * graze * graze) * open;
}

// Each projection turns the tile by its own angle, so joints never line up
// into a grid across a large face.
const mat2 TURN_X = mat2(vec2(0.875, 0.485), vec2(-0.485, 0.875));
const mat2 TURN_Y = mat2(vec2(0.267, 0.964), vec2(-0.964, 0.267));
const mat2 TURN_Z = mat2(vec2(0.766, -0.643), vec2(0.643, 0.766));

float screen_grain(vec2 pixel) {
	return fract(52.982919 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

// Rock the server knows nothing about must never look like an obstacle at the
// moment a ship reaches it. It crumbles ahead of the hull and along the line
// of fire, breaking up by lumps of stone instead of fading evenly.
bool crumbled(vec3 delta, vec3 eye, float lump, vec2 pixel) {
	float room = length(delta);
	float cover = smoothstep(26.0, 46.0, room);
	if (sightline.w > 0.0) {
		vec3 ray = sightline.xyz - eye;
		float t = clamp(dot(delta, ray) / max(dot(ray, ray), 0.01), 0.0, 1.0);
		if (t > 0.0 && t < 1.0) {
			cover = min(cover, smoothstep(7.0, 15.0, length(delta - ray * t)));
		}
	}
	return cover < 1.0 && cover <= clamp(mix(screen_grain(pixel), lump, 0.72), 0.01, 0.99);
}
