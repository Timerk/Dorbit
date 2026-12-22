shader_type spatial;
// The bounce term in basalt.gdshaderinc stands in for sky light.
render_mode ambient_light_disabled;

// Instanced chips and small rocks beside the banks. Hard facets do the work,
// so one grain sample is enough.
#include "res://shaders/basalt.gdshaderinc"

// Range, in sizes of the piece, where it has shrunk to a few pixels.
uniform float vanish = 400.0;

varying flat float shade;

void vertex() {
	PLACE
	shade = INSTANCE_CUSTOM.x;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 centre = MODEL_MATRIX[3].xyz;
	float room = distance(centre, CAMERA_POSITION_WORLD);
	// Loose stone clears the hull and never smears across the lens. Pieces
	// smaller than a pixel would only shimmer.
	float show = smoothstep(18.0 + size, 34.0 + size * 1.5, room);
	show *= 1.0 - smoothstep(vanish * 0.82, vanish, room / max(size, 0.01));
	VERTEX *= show;
}

void fragment() {
	vec3 w = abs(normalize(grain_facing));
	vec3 p = grain_point / (grain_size * 0.62);
	vec2 uv = w.x > max(w.y, w.z) ? p.zy : (w.y > w.z ? p.xz : p.xy);
	vec3 grain = texture(stone, uv).rgb;
	vec3 paint = grain * mineral * (0.75 + 0.55 * shade);
	ALBEDO = paint;
	ROUGHNESS = 0.84;
	SPECULAR = 0.42;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	EMISSION = (paint + 0.02) * bounce(mat3(INV_VIEW_MATRIX) * NORMAL, view, 0.85);
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
