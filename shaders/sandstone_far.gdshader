shader_type spatial;
// The bounce term in sandstone.gdshaderinc stands in for sky light.
render_mode ambient_light_disabled;

// Instanced rubble and distant rock. Hard facets do the work, so one grain
// sample is enough.
#include "res://shaders/sandstone.gdshaderinc"

// Range, in sizes of the piece, where it has shrunk to a few pixels.
uniform float vanish = 400.0;

varying flat float shade;

void vertex() {
	PLACE
	shade = COLOR.r;
	float size = length(MODEL_MATRIX[0].xyz);
	float room = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	// Loose stone clears the hull and never smears across the lens. Pieces
	// smaller than a pixel would only shimmer.
	float show = smoothstep(18.0 + size, 34.0 + size * 1.5, room);
	show *= 1.0 - smoothstep(vanish * 0.82, vanish, room / max(size, 0.01));
	VERTEX *= show;
}

void fragment() {
	vec3 w = abs(normalize(grain_facing));
	vec3 p = grain_point / (grain_size * 0.62);
	vec2 uv = w.x > max(w.y, w.z) ? vec2(p.z, -p.y) : (w.y > w.z ? p.xz : vec2(p.x, -p.y));
	vec3 grain = texture(stone, uv).rgb;
	vec3 paint = beds(grain_point) * (0.14 + mottle(grain) * 2.7) * (0.62 + 0.66 * shade);
	ALBEDO = encoded(paint);
	ROUGHNESS = 0.90;
	SPECULAR = 0.35;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	EMISSION = encoded((paint + 0.008) * bounce(mat3(INV_VIEW_MATRIX) * NORMAL, view, 0.8));
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
