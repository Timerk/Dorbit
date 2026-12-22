// Bedded sandstone for Outer Patrol. Each rock carries its own baked relief and
// finish masks. The scanned grain is projected in flight metres along the bed,
// so a chip and a pit wall share one scale of stone.
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// R occlusion, G roughness, B height above the local surface.
uniform sampler2D stone_mask : filter_linear_mipmap, repeat_enable;
// Cloud noise. Read along the height of a rock it lays down the coloured beds.
uniform sampler2D patches : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_direction = vec3(-0.5, 0.5, 0.71);
uniform vec3 haze_color : source_color = vec3(0.26, 0.165, 0.085);
// Distance in metres where dust starts to show, and its e-folding length.
uniform vec2 haze_range = vec2(220.0, 1500.0);
uniform float grain_size = 27.0;
// Height in metres of one full swing of the bed colours.
uniform float bed_size = 38.0;
uniform bool close_grain = true;
// Amber light from the haul roads, on the pit wall only.
uniform float works = 0.0;
// Point under fire. Scenery between it and the camera clears, because none of
// this rock can stop a shot.
uniform vec4 sightline = vec4(0.0);

varying vec3 grain_point;
varying vec3 grain_facing;
varying vec3 world_point;

// Varyings can only be written from vertex() itself.
#define PLACE \
	vec3 place_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)); \
	grain_point = VERTEX * place_size; \
	grain_facing = normalize(NORMAL / place_size); \
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

vec3 projection(vec3 facing) {
	vec3 w = abs(normalize(facing));
	w = pow(w, vec3(5.0));
	return w / (w.x + w.y + w.z);
}

// Iron-rich and bleached beds. Thin seams ride on broad courses.
vec3 beds(vec3 p) {
	float drift = texture(patches, p.xz / (bed_size * 6.0)).r;
	float height = p.y / bed_size + drift * 0.55;
	float broad = texture(patches, vec2(0.13, height * 0.23)).r;
	float seam = texture(patches, vec2(0.71 + drift * 0.02, height * 1.3)).r;
	vec3 slate = vec3(0.082, 0.070, 0.066);
	vec3 rust = vec3(0.205, 0.092, 0.044);
	vec3 ochre = vec3(0.270, 0.185, 0.115);
	vec3 pale = vec3(0.440, 0.350, 0.255);
	vec3 tone = mix(slate, rust, smoothstep(0.46, 0.60, broad));
	tone = mix(tone, ochre, smoothstep(0.62, 0.74, broad));
	tone = mix(tone, pale, smoothstep(0.62, 0.74, seam) * 0.62);
	return mix(tone, slate * 0.55, smoothstep(0.42, 0.28, seam) * 0.80);
}

// The scan supplies light and dark. The beds supply the colour.
vec3 mottle(vec3 grain) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	grain *= grain;
#endif
	return mix(vec3(dot(grain, vec3(0.30, 0.59, 0.11))), grain, 0.35);
}

// Paint is linear. Compatibility shades display-encoded colours.
vec3 encoded(vec3 light) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return pow(max(light, vec3(0.0)), vec3(0.4545));
#else
	return light;
#endif
}

// Light scattered into the view by quarry dust between the camera and the rock.
vec4 dust(vec3 sight) {
	float range_m = length(sight);
	float depth = 1.0 - exp(-max(range_m - haze_range.x, 0.0) / haze_range.y);
	vec3 along = sight / max(range_m, 0.01);
	// Thickest below the horizon, where the pit throws it up.
	vec3 tint = haze_color * (0.34 + 0.46 * smoothstep(0.35, -0.35, along.y));
	float glare = pow(max(dot(along, sun_direction), 0.0), 3.0);
	tint += vec3(0.105, 0.058, 0.021) * glare;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Colours are display-encoded here, but the renderer expects linear FOG.
	tint = 0.5 * mix(tint / 12.92, pow((tint + 0.055) / 1.055, vec3(2.4)), step(0.04045, tint));
#endif
	// Backlit rock keeps its dark side: the haze glows but never covers it.
	return vec4(tint, depth * mix(0.72, 0.44, glare));
}

// Unlit side: slate sky above, warm light coming back off the pit from below.
vec3 bounce(vec3 n, vec3 view, float open) {
	float away = 0.5 - 0.5 * dot(n, sun_direction);
	float graze = 1.0 - clamp(dot(n, view), 0.0, 1.0);
	vec3 fill = mix(vec3(0.95, 0.52, 0.26), vec3(0.42, 0.52, 0.72), 0.5 + 0.5 * n.y);
	return fill * (0.22 + 0.62 * away * away) * (0.72 + 1.5 * graze * graze) * open;
}

float screen_grain(vec2 pixel) {
	return fract(52.982919 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

// Rock the server knows nothing about must never look like an obstacle at the
// moment a ship reaches it. It crumbles ahead of the hull and along the line
// of fire, breaking up by lumps of stone instead of fading evenly.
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
